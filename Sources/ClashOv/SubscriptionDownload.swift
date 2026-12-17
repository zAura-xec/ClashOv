import Foundation

struct SubscriptionDownload {
  let data: Data
  let quota: String
  static let limit = 12_000_000
  static let agent = "clash-verge/ClashOv Mihomo"

  static func fetch(_ url: URL) async throws -> Self {
    var request = URLRequest(url: url, timeoutInterval: 15)
    request.setValue(agent, forHTTPHeaderField: "User-Agent")
    let session = URLSession(configuration: .ephemeral)
    defer { session.invalidateAndCancel() }
    do {
      let (data, res) = try await session.data(for: request)
      guard let http = res as? HTTPURLResponse else { throw Failure("订阅服务器没有返回 HTTP 响应") }
      guard (200...299).contains(http.statusCode) else {
        throw Failure("订阅下载失败 · HTTP \(http.statusCode)")
      }
      return Self(data: data, quota: http.value(forHTTPHeaderField: "subscription-userinfo") ?? "")
    } catch let error as URLError
      where [.timedOut, .networkConnectionLost, .cannotConnectToHost].contains(error.code)
    {
      try Task.checkCancellation()
      return try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global(qos: .utility).async {
          continuation.resume(with: Result { try retry(url) })
        }
      }
    }
  }

  // Keep subscription URLs out of process arguments. Retain TLS checks on retry.
  static func retry(_ url: URL) throws -> Self {
    let target = url.absoluteString
    guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
      !target.contains("\""), !target.contains("\\"),
      target.rangeOfCharacter(from: .controlCharacters) == nil
    else { throw Failure("订阅地址格式有误") }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(
      at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("response")
    let input = Pipe()
    let headers = Pipe()
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
    process.arguments = [
      "-q", "--globoff", "--silent", "--location", "--max-redirs", "5", "--fail",
      "--proto", "=https,http", "--proto-redir",
      url.scheme?.lowercased() == "https" ? "=https" : "=http,https",
      "--max-time", "30", "--max-filesize", String(limit), "--compressed", "--user-agent", agent,
      "--output", file.path, "--write-out", "%{response_code}\n%header{subscription-userinfo}",
      "--config", "-",
    ]
    process.standardInput = input
    process.standardOutput = headers
    process.standardError = FileHandle.nullDevice
    try process.run()
    try input.fileHandleForWriting.write(contentsOf: Data("url = \"\(target)\"\n".utf8))
    try input.fileHandleForWriting.close()
    let output = String(decoding: headers.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    let parts = output.components(separatedBy: "\n")
    guard process.terminationStatus == 0, let code = Int(parts[0]), (200...299).contains(code)
    else {
      throw Failure("订阅连接失败，自动重试未成功（curl \(process.terminationStatus)）。请检查网络和订阅有效期。")
    }
    return Self(data: try Data(contentsOf: file), quota: parts.dropFirst().first ?? "")
  }
}
