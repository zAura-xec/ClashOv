import Foundation
import Security

enum NetworkService {
  static let label = "com.zaura.clashov.network"
  static let folder = URL(fileURLWithPath: "/Library/PrivilegedHelperTools/" + label)
  static let package = "ClashOv-Network.pkg"
  static let proxyBit = 1
  static let tunBit = 2
}

// No shell commands, filesystem paths or user-supplied YAML cross this boundary.
@objc(ClashOvNetworkProtocol) protocol NetworkProtocol {
  func request(
    _ operation: String, port: Int, bypass: String, pac: String,
    reply: @escaping (Int, String) -> Void)
}

enum Relay {
  static func configuration(port: Int) throws -> String {
    guard (1024...65535).contains(port) else { throw Failure("混合端口无效") }
    return """
      mode: rule
      log-level: info
      allow-lan: false
      ipv6: true
      tun:
        enable: true
        stack: mixed
        auto-route: true
        auto-detect-interface: false
        dns-hijack: []
        mtu: 1500
      proxies:
        - name: LocalCore
          type: socks5
          server: 127.0.0.1
          port: \(port)
          udp: true
      rules:
        - MATCH,LocalCore
      """
  }
}

struct Failure: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

// Parse once before accepting clients. NSXPCConnection raises an ObjC exception for
// malformed requirement strings, so never interpolate NSObject properties in its callback.
struct ClientIdentity {
  let requirement: String
  init?(cdHash: String) {
    guard cdHash.utf8.count == 40, cdHash.allSatisfy({ $0.isHexDigit }) else { return nil }
    let expression = "cdhash H\"\(cdHash)\""
    var parsed: SecRequirement?
    guard SecRequirementCreateWithString(expression as CFString, [], &parsed) == errSecSuccess
    else { return nil }
    requirement = expression
  }
  func apply(to connection: NSXPCConnection) {
    connection.setCodeSigningRequirement(requirement)
  }
}
