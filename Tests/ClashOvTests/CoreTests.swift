import XCTest
import Yams

@testable import ClashOv

final class CoreTests: XCTestCase {
  func testMetadata() throws {
    let values = Subscription.metadata(
      "upload=123; download=234; total=456; expire=789; invalid=-2")
    XCTAssertEqual(values, ["upload": 123, "download": 234, "total": 456, "expire": 789])
    XCTAssertEqual(
      try Subscription.address(
        "clash://install-config?url=https%3A%2F%2Fexample.org%2Fa%3Fx%3D1%26y%3D2"
      ).absoluteString, "https://example.org/a?x=1&y=2")
    XCTAssertThrowsError(try Subscription.address("file:///tmp/subscription"))
  }
  func testControlPlane() throws {
    let config = RuntimeConfig(port: 7897, controller: 19872, secret: "local")
    let text = try config.build(
      """
      rules: [MATCH]
      external-controller-unix: /tmp/test
      external-controller: 0.0.0.0:9090
      allow-lan: true
      tun: {enable: true}
      dns: {enable: true, listen: '0.0.0.0:53'}
      listeners: []
      """)
    let parsed = try XCTUnwrap(try Yams.load(yaml: text) as? Object)
    XCTAssertNil(parsed["tun"])
    XCTAssertNil(parsed["external-controller-unix"])
    XCTAssertNil(parsed["listeners"])
    XCTAssertNil((parsed["dns"] as? Object)?["listen"])
    XCTAssertEqual(parsed["allow-lan"] as? Bool, false)
    XCTAssertEqual(parsed["external-controller"] as? String, "127.0.0.1:19872")
    XCTAssertThrowsError(try config.build("rules: ["))
  }
  func testProxyPlan() throws {
    let before: Object = ["HTTPEnable": 1, "HTTPProxy": "old", "HTTPPort": 81, "Other": true]
    let applied = try ProxyPlan.values(port: 7897, bypass: "localhost, *.local", pac: "")
    var active = before.merging(applied) { _, new in new }
    XCTAssertTrue(
      NSDictionary(dictionary: ProxyPlan.restore(active, original: before, applied: applied))
        .isEqual(to: before))
    active["HTTPProxy"] = "new"
    let restored = ProxyPlan.restore(active, original: before, applied: applied)
    XCTAssertEqual(restored["HTTPProxy"] as? String, "new")
    XCTAssertNil(restored["HTTPSProxy"])
    let pac = try ProxyPlan.values(port: 7897, bypass: "", pac: "https://example.org/proxy.pac")
    XCTAssertEqual(pac["ProxyAutoConfigEnable"] as? Int, 1)
    XCTAssertEqual(pac["HTTPEnable"] as? Int, 0)
  }
  func testLiveCore() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let binary = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(
        ".build/mihomo")
    let config = RuntimeConfig(
      port: try Controller.freePort(), controller: try Controller.freePort(),
      secret: UUID().uuidString)
    let yaml = try config.build(Subscription().yaml)
    let file = root.appendingPathComponent("runtime.yaml")
    XCTAssertTrue(FileManager.default.fileExists(atPath: binary.path))
    try Files.write(Data(yaml.utf8), to: file)
    try await Sidecar.validate(binary: binary, directory: root, yaml: yaml)
    let child = Sidecar.process(binary: binary, directory: root, file: file)
    let exited = DispatchSemaphore(value: 0)
    child.terminationHandler = { _ in exited.signal() }
    try child.run()
    defer {
      if child.isRunning {
        child.terminate()
        XCTAssertEqual(exited.wait(timeout: .now() + 3), .success)
      }
    }
    let c = Controller(config)
    for _ in 0..<50 {
      if (try? await c.call("version")) != nil { break }
      try await Task.sleep(for: .milliseconds(100))
    }
    let version = try await c.call("version")
    XCTAssertNotNil(version["version"])
    try await c.call("configs", "PATCH", ["mode": "global"])
    let status = try await c.call("configs")
    XCTAssertEqual((status["mode"] as? String)?.lowercased(), "global")
    let path = "proxies/" + Controller.encode("默认出口")
    try await c.call(path, "PUT", ["name": "REJECT"])
    let choice = try await c.call(path)
    XCTAssertEqual(choice["now"] as? String, "REJECT")
    try await c.call("configs?force=true", "PUT", ["payload": yaml])
    let rules = try await c.call("rules")
    XCTAssertNotNil(rules["rules"])
    try await c.call("connections", "DELETE")
    let frames = ["traffic", "memory", "connections?interval=1000"].map { name in
      let expectation = expectation(description: name)
      expectation.assertForOverFulfill = false
      let listener = Task {
        try await c.listen(name) { data in
          if !data.isEmpty { expectation.fulfill() }
        }
      }
      return (expectation, listener)
    }
    await fulfillment(of: frames.map(\.0), timeout: 6)
    for (_, task) in frames { task.cancel() }
  }
}
