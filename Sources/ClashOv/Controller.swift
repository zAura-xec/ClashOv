import Darwin
import Foundation

typealias Object = [String: Any]
struct Group: Identifiable {
  var id: String
  var type: String
  var now: String
  var nodes: [String]
}
struct Flow: Identifiable {
  let id, host, process, rule, chain: String
  let download, upload: Int64
  init(_ data: Object) {
    let m = data["metadata"] as? Object ?? [:]
    id = data["id"] as? String ?? ""
    host =
      (m["sniffHost"] as? String).flatMap { $0.isEmpty ? nil : $0 }
      ?? (m["host"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? m["destinationIP"] as? String
      ?? "—"
    process = m["process"] as? String ?? ""
    rule = [data["rule"], data["rulePayload"]].compactMap { $0 as? String }.joined(separator: " ")
    chain = (data["chains"] as? [String] ?? []).reversed().joined(separator: " → ")
    download = data["download"] as? Int64 ?? 0
    upload = data["upload"] as? Int64 ?? 0
  }
}
struct Event: Identifiable {
  let id = UUID()
  let time = Date()
  let level, message: String
}

struct Controller {
  let config: RuntimeConfig
  let session: URLSession

  init(_ config: RuntimeConfig) {
    self.config = config
    let settings = URLSessionConfiguration.ephemeral
    settings.connectionProxyDictionary = [
      "HTTPEnable": 0, "HTTPSEnable": 0, "SOCKSEnable": 0, "ProxyAutoConfigEnable": 0,
    ]
    settings.timeoutIntervalForRequest = 8
    session = URLSession(configuration: settings)
  }

  static func freePort(_ requested: Int = 0, udp: Bool = false) throws -> Int {
    let fd = socket(AF_INET, udp ? SOCK_DGRAM : SOCK_STREAM, 0)
    guard fd >= 0 else { throw Failure("无法创建本地套接字") }
    defer { Darwin.close(fd) }
    // Match Go's TCP listener. Closed connections can remain in TIME_WAIT
    // after a clean exit. Never enable SO_REUSEPORT or relax UDP exclusivity.
    if requested != 0 && !udp {
      var yes: Int32 = 1
      guard setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
        throw Failure("无法检查本地端口")
      }
    }
    var address = sockaddr_in()
    address.sin_port = UInt16(clamping: requested).bigEndian
    address.sin_family = sa_family_t(AF_INET)
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    var length = socklen_t(address.sin_len)
    let ok = withUnsafeMutablePointer(to: &address) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        bind(fd, $0, length) == 0 && getsockname(fd, $0, &length) == 0
      }
    }
    guard ok else { throw Failure(requested == 0 ? "无法分配控制端口" : "端口 \(requested) 已占用，请在设置中选择其他端口") }
    return Int(UInt16(bigEndian: address.sin_port))
  }

  static func waitForMixedPort(_ port: Int) async throws {
    guard (1024...65535).contains(port) else { throw Failure("端口范围为 1024–65535") }
    // A previous instance may still be releasing its listeners.
    for attempt in 0...25 {
      do {
        _ = try freePort(port)
        _ = try freePort(port, udp: true)
        return
      } catch {
        if attempt == 25 { throw error }
        try await Task.sleep(for: .milliseconds(100))
      }
    }
  }

  static func waitForDNS(_ port: Int) async throws {
    for _ in 0..<30 {
      let fd = socket(AF_INET, SOCK_STREAM, 0)
      guard fd >= 0 else { throw Failure("无法检查 DNS 端口") }
      var address = sockaddr_in()
      address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
      address.sin_family = sa_family_t(AF_INET)
      address.sin_addr.s_addr = inet_addr("127.0.0.1")
      address.sin_port = UInt16(port).bigEndian
      let connected = withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
          Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
        }
      }
      Darwin.close(fd)
      if connected { return }
      try await Task.sleep(for: .milliseconds(50))
    }
    throw Failure("主内核 DNS 未就绪，已取消开启 TUN")
  }

  static func dnsPort(excluding ports: [Int]) throws -> Int {
    for _ in 0..<12 {
      let port = try freePort()
      if !ports.contains(port), (try? freePort(port, udp: true)) != nil { return port }
    }
    throw Failure("无法分配 DNS 端口")
  }

  static func encode(_ name: String) -> String {
    name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
  }

  func request(_ path: String, ws: Bool = false) throws -> URLRequest {
    guard let url = URL(string: "\(ws ? "ws" : "http")://127.0.0.1:\(config.controller)/\(path)")
    else { throw Failure("控制地址无效") }
    var req = URLRequest(url: url)
    req.setValue("Bearer " + config.secret, forHTTPHeaderField: "Authorization")
    return req
  }
  @discardableResult
  func call(_ path: String, _ method: String = "GET", _ body: Object? = nil) async throws -> Object
  {
    var req = try request(path)
    req.httpMethod = method
    if let body {
      req.httpBody = try JSONSerialization.data(withJSONObject: body)
      req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    let (data, res) = try await session.data(for: req)
    guard let http = res as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
      throw Failure("内核请求失败 · HTTP \((res as? HTTPURLResponse)?.statusCode ?? 0)")
    }
    if data.isEmpty { return [:] }
    return try JSONSerialization.jsonObject(with: data) as? Object ?? [:]
  }

  func listen(_ path: String, receive: @escaping @MainActor (Object) -> Void) async throws {
    let socket = session.webSocketTask(with: try request(path, ws: true))
    socket.resume()
    defer { socket.cancel(with: .goingAway, reason: nil) }
    try await withTaskCancellationHandler {
      while !Task.isCancelled {
        let data: Data
        switch try await socket.receive() {
        case .string(let text): data = Data(text.utf8)
        case .data(let bytes): data = bytes
        @unknown default: continue
        }
        if let item = try JSONSerialization.jsonObject(with: data) as? Object {
          await receive(item)
        }
      }
    } onCancel: {
      socket.cancel()
    }
  }
}

enum Sidecar {
  static func process(binary: URL, directory: URL, file: URL, check: Bool = false) -> Process {
    let p = Process()
    p.executableURL = binary
    p.arguments = (check ? ["-t"] : []) + ["-d", directory.path, "-f", file.path]
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    return p
  }
  static func managedProcess(binary: URL, directory: URL, file: URL) -> Process {
    let child = process(binary: binary, directory: directory, file: file)
    let host = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/CoreHost")
    if Bundle.main.bundleURL.pathExtension == "app" {
      child.executableURL = host
      child.arguments = [String(getpid()), binary.path] + (child.arguments ?? [])
    }
    return child
  }

  static func prepareDatabase(
    directory: URL, source: URL? = Bundle.main.url(forResource: "geoip", withExtension: "metadb")
  ) throws {
    let destination = directory.appendingPathComponent("geoip.metadb")
    guard let source, !FileManager.default.fileExists(atPath: destination.path) else { return }
    try Files.write(Data(contentsOf: source), to: destination)
  }

  // Only surface known categories and numeric locations. Raw Mihomo output can include credentials.
  static func diagnostic(_ output: String) -> String {
    let message = output.lowercased()
    if message.contains("mmdb") && !message.contains("initial configuration complete")
      || message.contains("geoip.metadb") || message.contains("geosite.dat")
      || message.contains("geoip.dat")
    {
      return "地理数据库加载失败，请检查配置目录中的 GeoIP、GeoSite 文件及下载网络。"
    }
    if message.contains("timeout") || message.contains("download failed") {
      return "校验时无法下载外部资源，请检查网络和规则提供方。"
    }
    for (pattern, category) in [
      ("proxy group\\[([0-9]+)\\]", "代理组"), ("proxy\\[([0-9]+)\\]", "节点"),
      ("rules?\\[([0-9]+)\\]", "规则"), ("line ([0-9]+)", "YAML 行号"),
    ] {
      if let match = message.range(of: pattern, options: .regularExpression) {
        let number = String(message[match].filter { $0.isNumber })
        return "Mihomo 校验失败 · " + category + " " + number + "，请检查配置。"
      }
    }
    if message.contains("provider") { return "Mihomo 无法加载提供方，请检查路径、格式和引用。" }
    return "Mihomo 无法解析此配置，请检查节点协议、代理组与规则引用。"
  }

  static func validate(binary: URL, directory: URL, yaml: String) async throws {
    try prepareDatabase(directory: directory)
    let file = directory.appendingPathComponent(UUID().uuidString + ".yaml")
    try Files.write(Data(yaml.utf8), to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    let p = process(binary: binary, directory: directory, file: file, check: true)
    let output = Pipe()
    p.standardOutput = output
    p.standardError = output
    let (status, text): (Int32, String) = try await withCheckedThrowingContinuation {
      continuation in
      let finished = DispatchGroup()
      finished.enter()
      p.terminationHandler = { _ in finished.leave() }
      do { try p.run() } catch {
        continuation.resume(throwing: error)
        return
      }
      DispatchQueue.global(qos: .utility).async {
        var tail = Data()
        while true {
          let chunk = output.fileHandleForReading.availableData
          if chunk.isEmpty { break }
          tail.append(chunk)
          if tail.count > 16384 { tail = Data(tail.suffix(16384)) }
        }
        let message = String(decoding: tail, as: UTF8.self)
        finished.notify(queue: .global(qos: .utility)) {
          continuation.resume(returning: (p.terminationStatus, message))
        }
      }
    }
    guard status == 0 else { throw Failure(diagnostic(text)) }
  }
}
