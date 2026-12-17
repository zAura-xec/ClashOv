import Security
import XCTest

@testable import ClashOv

private final class FakeService: NSObject, NSXPCListenerDelegate, NetworkProtocol {
  let identity: ClientIdentity
  init(_ identity: ClientIdentity) { self.identity = identity }
  func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection)
    -> Bool
  {
    identity.apply(to: connection)
    connection.exportedInterface = NSXPCInterface(with: NetworkProtocol.self)
    connection.exportedObject = self
    connection.resume()
    return true
  }
  func request(
    _ operation: String, port: Int, dnsPort: Int, bypass: String, pac: String,
    reply: @escaping (Int, String) -> Void
  ) {
    if operation == "stall" {
      DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { reply(1, "") }
    } else {
      reply(0, "")
    }
  }
}

final class BridgeTests: XCTestCase {
  func testMalformedRequirementRejected() {
    XCTAssertNil(ClientIdentity(cdHash: "4379723264"))
    XCTAssertNil(ClientIdentity(cdHash: String(repeating: "X", count: 40)))
  }

  @MainActor func testAuthenticatedConnectionAndTimeout() async throws {
    var code: SecCode?
    var executable: SecStaticCode?
    var info: CFDictionary?
    XCTAssertEqual(SecCodeCopySelf([], &code), errSecSuccess)
    XCTAssertEqual(SecCodeCopyStaticCode(try XCTUnwrap(code), [], &executable), errSecSuccess)
    XCTAssertEqual(
      SecCodeCopySigningInformation(
        try XCTUnwrap(executable), SecCSFlags(rawValue: kSecCSSigningInformation), &info),
      errSecSuccess)
    let bytes = try XCTUnwrap((info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data)
    let cdHash = bytes.map { String(format: "%02x", $0) }.joined()
    let service = FakeService(try XCTUnwrap(ClientIdentity(cdHash: cdHash)))
    let listener = NSXPCListener.anonymous()
    listener.delegate = service
    listener.resume()
    defer {
      listener.invalidate()
      withExtendedLifetime(service) {}
    }
    let endpoint = listener.endpoint
    let bridge = NetworkBridge { NSXPCConnection(listenerEndpoint: endpoint) }
    let initial = try await bridge.send("status")
    XCTAssertEqual(initial, 0)
    var mainActorResponded = false
    Task { @MainActor in mainActorResponded = true }
    do {
      try await bridge.send("stall", timeout: .milliseconds(120))
      XCTFail("Expected a bounded timeout")
    } catch {
      XCTAssertTrue(error.localizedDescription.contains("超时"), error.localizedDescription)
    }
    XCTAssertTrue(mainActorResponded)
    let reconnected = try await bridge.send("status")
    XCTAssertEqual(reconnected, 0)
    try await Task.sleep(for: .milliseconds(550))
    let stable = try await bridge.send("status")
    XCTAssertEqual(stable, 0)
  }
}
