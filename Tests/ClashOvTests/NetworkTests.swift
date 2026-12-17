import XCTest
import Yams

@testable import ClashOv

final class NetworkTests: XCTestCase {
  func testUpgradeAndLaunchPreference() throws {
    var saved = try JSONDecoder().decode(Library.self, from: JSONEncoder().encode(Library()))
    XCTAssertNil(saved.launchCore)
    XCTAssertTrue(saved.startsOnLaunch)
    saved.startsOnLaunch = false
    XCTAssertFalse(
      try JSONDecoder().decode(Library.self, from: JSONEncoder().encode(saved)).startsOnLaunch)
  }

  @MainActor func testServiceGuideWithoutChangingNetwork() async throws {
    let c = Client()
    c.serviceReady = false
    try await c.proxy(true)
    XCTAssertTrue(c.showInstaller)
    c.showInstaller = false
    try await c.tunnel(true)
    XCTAssertTrue(c.showInstaller)
    XCTAssertFalse(c.tunActive)
  }

  func testRelayIsRestrictedToLoopback() async throws {
    XCTAssertThrowsError(try Relay.configuration(port: 0))
    let text = try Relay.configuration(port: 7897)
    let config = try XCTUnwrap(try Yams.load(yaml: text) as? Object)
    XCTAssertNil(config["external-controller"])
    XCTAssertEqual((config["proxies"] as? [Object])?.first?["server"] as? String, "127.0.0.1")
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let binary = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(
        ".build/mihomo")
    try await Sidecar.validate(binary: binary, directory: dir, yaml: text)
  }

  func testInterfaceIsClientControlled() throws {
    let cfg = RuntimeConfig(port: 7897, controller: 40123, secret: "test", dnsPort: 40124)
    let raw = "interface-name: utun0\nrules: [\"MATCH,DIRECT\"]"
    let normal = try Yams.load(yaml: cfg.build(raw)) as? Object
    let tunnel = try Yams.load(yaml: cfg.build(raw, interface: "en0")) as? Object
    XCTAssertNil(normal?["interface-name"])
    XCTAssertEqual(tunnel?["interface-name"] as? String, "en0")
  }
}
