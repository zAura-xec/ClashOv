import Foundation
import Security
import SystemConfiguration

// Preserve unrelated proxy settings. Do not replace subsequent edits by another app on restore.
enum ProxyPlan {
  static func values(port: Int, bypass: String, pac: String) throws -> Object {
    var result: Object = [
      "ProxyAutoDiscoveryEnable": 0, "ProxyAutoConfigEnable": 0,
      "ExceptionsList": bypass.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty },
    ]
    for scheme in ["HTTP", "HTTPS", "SOCKS"] {
      result[scheme + "Enable"] = pac.isEmpty ? 1 : 0
      if pac.isEmpty {
        result[scheme + "Proxy"] = "127.0.0.1"
        result[scheme + "Port"] = port
      }
    }
    if !pac.isEmpty {
      guard let address = URL(string: pac),
        ["https", "http"].contains(address.scheme?.lowercased() ?? ""), address.host != nil
      else { throw Failure("PAC 仅支持 HTTP 或 HTTPS 地址") }
      result["ProxyAutoConfigURLString"] = address.absoluteString
      result["ProxyAutoConfigEnable"] = 1
    }
    return result
  }
  static func restore(_ current: Object, original: Object, applied: Object) -> Object {
    var output = current
    for prefix in [
      "HTTP", "HTTPS", "SOCKS", "ProxyAutoConfig", "ProxyAutoDiscovery", "ExceptionsList",
    ] {
      let keys = applied.keys.filter {
        $0.hasPrefix(prefix) && !(prefix == "HTTP" && $0.hasPrefix("HTTPS"))
      }
      if keys.allSatisfy({ (applied[$0] as? NSObject)?.isEqual(current[$0]) == true }) {
        for key in keys { output[key] = original[key] }
      }
    }
    return output
  }
}

final class SystemProxy {
  #if NETWORK_SERVICE
    private let backup = NetworkService.folder.appendingPathComponent("state/proxy-backup.plist")
  #else
    private let backup = Files.root.appendingPathComponent("proxy-backup.plist")
    private var authorization: AuthorizationRef?
  #endif
  var enabled: Bool { FileManager.default.fileExists(atPath: backup.path) }
  #if !NETWORK_SERVICE
    deinit { if let authorization { AuthorizationFree(authorization, []) } }

  #endif
  private func primary() throws -> String {
    guard let store = SCDynamicStoreCreate(nil, "ClashOv" as CFString, nil, nil) else {
      throw Failure("无法读取网络服务")
    }
    for key in ["State:/Network/Global/IPv4", "State:/Network/Global/IPv6"] {
      if let info = SCDynamicStoreCopyValue(store, key as CFString) as? Object,
        let id = info["PrimaryService"] as? String
      {
        return id
      }
    }
    throw Failure("未找到当前网络服务")
  }

  private func access(_ id: String, edit: (Object) throws -> Object) throws {
    #if NETWORK_SERVICE
      guard let prefs = SCPreferencesCreate(nil, "ClashOv Network" as CFString, nil),
        SCPreferencesLock(prefs, false)
      else { throw Failure("系统网络设置正忙") }
    #else
      if authorization == nil {
        guard AuthorizationCreate(nil, nil, [], &authorization) == errAuthorizationSuccess else {
          throw Failure("无法请求网络设置权限")
        }
      }
      guard let auth = authorization,
        let prefs = SCPreferencesCreateWithAuthorization(nil, "ClashOv" as CFString, nil, auth),
        SCPreferencesLock(prefs, false)
      else { throw Failure("网络设置被锁定或未获授权，请稍后重试") }
    #endif
    defer { SCPreferencesUnlock(prefs) }
    guard let service = SCNetworkServiceCopy(prefs, id as CFString),
      let proto = SCNetworkServiceCopyProtocol(service, kSCNetworkProtocolTypeProxies)
    else { throw Failure("网络服务不可用，原代理备份已保留") }
    let before = SCNetworkProtocolGetConfiguration(proto) as? Object ?? [:]
    let after = try edit(before)
    if NSDictionary(dictionary: before).isEqual(to: after) { return }
    guard SCNetworkProtocolSetConfiguration(proto, after as CFDictionary),
      SCPreferencesCommitChanges(prefs), SCPreferencesApplyChanges(prefs)
    else {
      throw Failure("无法应用系统代理，请检查 macOS 授权")
    }
  }

  func enable(port: Int, bypass: String, pac: String) throws {
    guard !enabled else { throw Failure("请先恢复原代理") }
    let id = try primary()
    let values = try ProxyPlan.values(port: port, bypass: bypass, pac: pac)
    try access(id) { before in
      let data = try PropertyListSerialization.data(
        fromPropertyList: ["service": id, "before": before, "applied": values] as Object,
        format: .binary, options: 0)
      try data.write(to: backup, options: .atomic)
      return before.merging(values) { _, new in new }
    }
  }

  func reconcile(restore: Bool) throws {
    guard enabled else { return }
    guard
      let snapshot = try PropertyListSerialization.propertyList(
        from: Data(contentsOf: backup), format: nil) as? Object,
      let service = snapshot["service"] as? String, let original = snapshot["before"] as? Object,
      let applied = snapshot["applied"] as? Object
    else { throw Failure("无法读取代理备份") }
    try access(service) { current in
      restore
        ? ProxyPlan.restore(current, original: original, applied: applied)
        : current.merging(applied) { _, new in new }
    }
    if restore { try FileManager.default.removeItem(at: backup) }
  }
}
