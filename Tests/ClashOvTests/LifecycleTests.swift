import AppKit
import XCTest

@testable import ClashOv

final class LifecycleTests: XCTestCase {
  @MainActor func testReopenWhenOnlyMenuBarRemains() {
    let delegate = Delegate()
    var opens = 0
    delegate.openMain = { opens += 1 }
    XCTAssertFalse(delegate.applicationShouldHandleReopen(.shared, hasVisibleWindows: true))
    XCTAssertEqual(opens, 1)
  }

  func testMixedPortAfterTCPDisconnect() throws {
    let server = socket(AF_INET, SOCK_STREAM, 0)
    let client = socket(AF_INET, SOCK_STREAM, 0)

    var yes: Int32 = 1
    XCTAssertEqual(setsockopt(server, SOL_SOCKET, SO_REUSEADDR, &yes, 4), 0)
    var address = sockaddr_in()
    address.sin_family = sa_family_t(AF_INET)
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    var length = socklen_t(address.sin_len)
    let connected = withUnsafeMutablePointer(to: &address) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.bind(server, $0, length) == 0 && getsockname(server, $0, &length) == 0
          && listen(server, 1) == 0 && Darwin.connect(client, $0, length) == 0
      }
    }
    guard connected else { close(server); close(client); return XCTFail("Loopback setup failed") }
    let port = Int(UInt16(bigEndian: address.sin_port))
    XCTAssertThrowsError(try Controller.freePort(port))
    let accepted = accept(server, nil, nil)
    guard accepted >= 0 else { close(server); close(client); return XCTFail("Accept failed") }
    close(accepted)
    var byte: UInt8 = 0
    XCTAssertEqual(read(client, &byte, 1), 0)
    close(client)
    close(server)
    XCTAssertEqual(try Controller.freePort(port), port)
  }
}
