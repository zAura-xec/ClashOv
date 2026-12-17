import AppKit
import Security
import SystemConfiguration

actor NetworkBridge {
  private let makeConnection: @Sendable () -> NSXPCConnection
  private var pending: [UUID: CheckedContinuation<Int, Error>] = [:]
  init(
    makeConnection: @escaping @Sendable () -> NSXPCConnection = {
      NSXPCConnection(machServiceName: NetworkService.label, options: .privileged)
    }
  ) { self.makeConnection = makeConnection }
  private var link: NSXPCConnection?

  static func installed() -> Bool {
    guard
      let hash = try? String(
        contentsOf: NetworkService.folder.appendingPathComponent("client.hash"), encoding: .utf8)
    else { return false }
    var code: SecStaticCode?
    var info: CFDictionary?
    guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == errSecSuccess,
      let code,
      SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        == errSecSuccess,
      let data = (info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data
    else { return false }
    return data.map { String(format: "%02x", $0) }.joined()
      == hash.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  static func prepareInstaller() async throws -> URL {
    guard let script = Bundle.main.url(forResource: "network-package", withExtension: "sh") else {
      throw Failure("缺少内置网络服务，请重新安装 ClashOv。")
    }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    let file = folder.appendingPathComponent(NetworkService.package)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = [script.path, file.path]
    do {
      try process.run()
      process.waitUntilExit()
      guard process.terminationStatus == 0, FileManager.default.fileExists(atPath: file.path) else {
        throw Failure("无法生成网络服务安装包，请确认应用完整并检查磁盘空间。")
      }
      return file
    } catch {
      try? FileManager.default.removeItem(at: folder)
      throw error
    }
  }

  static func defaultInterface() throws -> String {
    guard let store = SCDynamicStoreCreate(nil, "ClashOv" as CFString, nil, nil) else {
      throw Failure("无法获取默认网络")
    }
    for key in ["State:/Network/Global/IPv4", "State:/Network/Global/IPv6"] {
      if let info = SCDynamicStoreCopyValue(store, key as CFString) as? Object,
        let name = info["PrimaryInterface"] as? String, !name.hasPrefix("utun"),
        if_nametoindex(name) != 0
      {
        return name
      }
    }
    throw Failure("找不到物理出口，请检查网络或先关闭其他 VPN。")
  }

  @discardableResult
  func send(_ op: String, library: Library = Library(), dnsPort: Int = 0, timeout: Duration? = nil)
    async throws
    -> Int
  {
    if link == nil {
      let connection = makeConnection()
      connection.remoteObjectInterface = NSXPCInterface(with: NetworkProtocol.self)
      connection.resume()
      link = connection
    }
    guard let connection = link else { throw Failure("无法连接网络服务") }
    let id = UUID()
    let deadline = timeout ?? (op == "status" ? .seconds(2) : .seconds(10))
    let timer = Task {
      do { try await Task.sleep(for: deadline) } catch { return }
      fail(id, "网络服务响应超时，请重新检查服务。")
    }
    defer { timer.cancel() }
    return try await withCheckedThrowingContinuation { continuation in
      pending[id] = continuation
      let proxy =
        connection.remoteObjectProxyWithErrorHandler { [weak self] _ in
          Task { await self?.fail(id, "网络服务连接已中断，请检查服务版本。") }
        } as? NetworkProtocol
      guard let proxy else {
        fail(id, "无法创建网络服务连接")
        return
      }
      proxy.request(
        op, port: library.port, dnsPort: dnsPort, bypass: library.bypass, pac: library.pac
      ) {
        [weak self] flags, message in
        Task { await self?.finish(id, flags, message) }
      }
    }
  }

  private func finish(_ id: UUID, _ flags: Int, _ message: String) {
    guard let callback = pending.removeValue(forKey: id) else { return }
    if message.isEmpty {
      callback.resume(returning: flags)
    } else {
      callback.resume(throwing: Failure(message))
    }
  }

  private func fail(_ id: UUID, _ message: String) {
    // A timeout, disconnect and late reply can all race. Only the first wins.
    guard pending[id] != nil else { return }
    let requests = pending
    pending.removeAll()
    link?.invalidate()
    link = nil
    for callback in requests.values { callback.resume(throwing: Failure(message)) }
  }
  deinit { link?.invalidate() }
}
