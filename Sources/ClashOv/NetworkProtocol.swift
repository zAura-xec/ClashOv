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
    _ operation: String, port: Int, dnsPort: Int, bypass: String, pac: String,
    reply: @escaping (Int, String) -> Void)
}

enum Relay {
  static func configuration(port: Int, dnsPort: Int = 0) throws -> String {
    guard (1024...65535).contains(port) else { throw Failure("混合端口无效") }
    guard dnsPort == 0 || ((1024...65535).contains(dnsPort) && dnsPort != port) else {
      throw Failure("DNS 端口无效")
    }
    // Forward DNS to the rule engine. The relay must not keep a separate IP->host
    // mapping or replace the destination before the main core sees the packet.
    let dns =
      dnsPort == 0
      ? ""
      : """
      dns:
        enable: true
        ipv6: true
        use-hosts: false
        use-system-hosts: false
        enhanced-mode: normal
        nameserver: ["tcp://127.0.0.1:\(dnsPort)"]
      """
    // Mihomo forwards ICMP directly in the relay. Without an outbound interface,
    // the system default route sends those packets straight back into utun.
    return """
      \(dns)
      mode: rule
      log-level: info
      allow-lan: false
      ipv6: true
      tun:
        enable: true
        stack: mixed
        auto-route: true
        auto-detect-interface: true
        disable-icmp-forwarding: false
        dns-mode: \(dnsPort == 0 ? "disabled" : "hijack")
        dns-hijack: \(dnsPort == 0 ? "[]" : "[any:53, tcp://any:53]")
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
