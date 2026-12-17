import Foundation
import Yams

struct Subscription: Codable, Identifiable, Equatable {
  var id = UUID()
  var name = "本地直连"
  var url: URL?
  var interval = 0
  var updated: Date?
  var quota: [String: Int64] = [:]
  var yaml = """
    mode: rule
    proxy-groups:
      - name: 默认出口
        type: select
        proxies: [DIRECT, REJECT]
    rules:
      - MATCH,默认出口
    """

  static func metadata(_ header: String) -> [String: Int64] {
    var result = [String: Int64]()
    for entry in header.split(separator: ";") {
      let pair = entry.split(separator: "=", maxSplits: 1).map {
        $0.trimmingCharacters(in: .whitespaces)
      }
      if pair.count == 2, let value = Int64(pair[1]), value >= 0 {
        result[pair[0].lowercased()] = value
      }
    }
    return result
  }

  static func address(_ text: String) throws -> URL {
    var raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if let parts = URLComponents(string: raw), parts.scheme == "clash",
      parts.host == "install-config"
    {
      raw = parts.queryItems?.first(where: { $0.name == "url" })?.value ?? ""
    }
    guard let url = URL(string: raw), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
      url.host != nil
    else { throw Failure("请输入 HTTP 或 HTTPS 订阅地址") }
    return url
  }

  func refresh() async throws -> Self {
    guard let url else { throw Failure("缺少订阅地址") }
    let download = try await SubscriptionDownload.fetch(url)
    guard download.data.count <= SubscriptionDownload.limit,
      let text = String(data: download.data, encoding: .utf8)
    else {
      throw Failure("订阅下载失败，需提供 UTF-8 YAML 文件（最大 12 MB）")
    }
    var item = self
    item.yaml = text
    item.updated = Date()
    item.quota = Self.metadata(download.quota)
    return item
  }
}

struct Library: Codable {
  var items = [Subscription()]
  var active = 0
  var port = 7897
  var guardProxy = false
  var restart = true
  var launchCore: Bool?
  var startsOnLaunch: Bool {
    get { launchCore ?? true }
    set { launchCore = newValue }
  }
  var bypass = "localhost, 127.0.0.1, *.local, 169.254/16"
  var pac = ""
  var alpha = false
  var appearance = "跟随系统"
}

enum Files {
  static let root = FileManager.default.urls(
    for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ClashOv")
  static let library = root.appendingPathComponent("profiles.json")
  static let stable = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/mihomo")
  static let alpha = root.appendingPathComponent("mihomo-alpha")

  static func write(_ data: Data, to url: URL) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    try data.write(to: url, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }
}

struct RuntimeConfig {
  let port: Int
  let controller: Int
  let secret: String

  func build(_ text: String, interface: String? = nil) throws -> String {
    guard (1024...65535).contains(port), port != controller else {
      throw Failure("混合端口应在 1024 至 65535 之间，且不能与控制端口相同")
    }
    var config: [String: Any]
    do {
      guard let value = try Yams.load(yaml: text) as? [String: Any],
        !Set(value.keys).isDisjoint(with: ["proxies", "proxy-providers", "rules", "proxy-groups"])
      else {
        throw Failure("配置需要包含节点、代理组、订阅提供方或规则")
      }
      config = value
    } catch let error as Failure { throw error } catch { throw Failure("YAML 解析失败，请检查缩进、引号及列表格式") }
    // The subscription may supply routes, never the client's listeners or control plane.
    for key in Array(config.keys)
    where key.hasPrefix("external-")
      || [
        "listeners", "tunnels", "tun", "sniffer", "ntp", "hosts-policy", "script", "authentication",
        "tls", "port", "socks-port", "redir-port", "tproxy-port", "ss-config", "vmess-config",
        "routing-mark", "interface-name", "lan-allowed-ips", "global-client-fingerprint",
        "find-process-mode", "geox-url", "auto-redirect", "auto-redir", "iptables", "profile",
      ].contains(key)
    {
      config.removeValue(forKey: key)
    }
    if var dns = config["dns"] as? [String: Any] {
      dns.removeValue(forKey: "listen")
      config["dns"] = dns
    }
    if let interface { config["interface-name"] = interface }
    config["allow-lan"] = false
    config["bind-address"] = "127.0.0.1"
    config["mixed-port"] = port
    config["external-controller"] = "127.0.0.1:\(controller)"
    config["secret"] = secret
    config["log-level"] = "info"
    config["profile"] = ["store-selected": true]
    return try Yams.dump(object: config)
  }
}
