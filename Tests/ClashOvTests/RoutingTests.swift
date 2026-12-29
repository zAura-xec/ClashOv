import XCTest
import Yams

@testable import ClashOv

final class RoutingTests: XCTestCase {
  func testRoutingDefaultsAndMigration() throws {
    let encoder = JSONEncoder()
    var old = try JSONDecoder().decode(Library.self, from: encoder.encode(Library()))
    XCTAssertTrue(old.routing.hijack)
    XCTAssertTrue(old.routing.sniff)
    XCTAssertFalse(old.routing.fakeIP)
    old.routing.fakeIP = true
    old.routing.sniff = false
    XCTAssertEqual(
      try JSONDecoder().decode(Library.self, from: encoder.encode(old)).routing, old.routing)
    let flow = Flow(["metadata": ["host": "cached.test", "sniffHost": "live.test"]])
    XCTAssertEqual(flow.host, "live.test")
  }

  func testRoutingPolicies() async throws {
    let cfg = RuntimeConfig(port: 7897, controller: 42001, secret: "test", dnsPort: 42002)
    let raw = """
      rules: ["MATCH,DIRECT"]
      dns: {enable: true, listen: "0.0.0.0:53", nameserver: [system, "1.1.1.1"], enhanced-mode: fake-ip}
      sniffer: {enable: false}
      """
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
    let binary = repo.appendingPathComponent(".build/mihomo")
    for options in [
      RoutingOptions(), RoutingOptions(fakeIP: true), RoutingOptions(hijack: false, sniff: false),
    ] {
      let main = try cfg.build(raw, interface: "en0", routing: options)
      let parsed = try XCTUnwrap(try Yams.load(yaml: main) as? Object)
      let dns = try XCTUnwrap(parsed["dns"] as? Object)
      XCTAssertEqual(dns["listen"] as? String, options.hijack ? "127.0.0.1:42002" : nil)
      XCTAssertEqual(dns["enhanced-mode"] as? String, options.fakeIP ? "fake-ip" : "redir-host")
      XCTAssertEqual((parsed["sniffer"] as? Object)?["enable"] as? Bool, options.sniff)
      let relay = try Relay.configuration(port: cfg.port, dnsPort: options.hijack ? cfg.dnsPort : 0)
      let config = try XCTUnwrap(try Yams.load(yaml: relay) as? Object)
      let tun = try XCTUnwrap(config["tun"] as? Object)
      XCTAssertEqual(tun["auto-detect-interface"] as? Bool, true)
      XCTAssertEqual(tun["disable-icmp-forwarding"] as? Bool, false)
      XCTAssertEqual(tun["dns-mode"] as? String, options.hijack ? "hijack" : "disabled")
      XCTAssertEqual(
        tun["dns-hijack"] as? [String], options.hijack ? ["any:53", "tcp://any:53"] : [])
      if options.hijack {
        XCTAssertEqual(
          (config["dns"] as? Object)?["nameserver"] as? [String], ["tcp://127.0.0.1:42002"])
        XCTAssertEqual(dns["nameserver"] as? [String], ["1.1.1.1"])
      }
      try await Sidecar.validate(binary: binary, directory: root, yaml: main)
      try await Sidecar.validate(binary: binary, directory: root, yaml: relay)
    }
    XCTAssertThrowsError(try Relay.configuration(port: cfg.port, dnsPort: cfg.port))
    XCTAssertThrowsError(try Relay.configuration(port: cfg.port, dnsPort: 53))
  }
}

extension RoutingTests {
  // Substitute loopback inbounds for the privileged utun device. Both DNS and
  // proxied traffic still traverse the real relay and production rule engine.
  func testDualCoreRouting() async throws {
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
    let binary = repo.appendingPathComponent(".build/mihomo")
    func run(_ tool: String, _ args: [String]) throws -> String {
      let child = Process()
      let output = Pipe()
      child.executableURL = URL(fileURLWithPath: tool)
      child.arguments = args
      child.standardOutput = output
      child.standardError = FileHandle.nullDevice
      try child.run()
      return String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }
    for fake in [false, true] {
      let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      var children: [Process] = []
      defer {
        for child in children.reversed() where child.isRunning { child.terminate() }
        try? FileManager.default.removeItem(at: root)
      }
      var ports: [Int] = []
      for _ in 0..<5 { ports.append(try Controller.dnsPort(excluding: ports)) }
      let cfg = RuntimeConfig(
        port: ports[0], controller: ports[1], secret: UUID().uuidString, dnsPort: ports[2])
      let raw = """
        hosts:
          route.test: 203.0.113.17
        rules:
          - DOMAIN,route.test,REJECT
          - DOMAIN,sni.test,REJECT
          - DOMAIN,headers.test,REJECT
          - MATCH,REJECT
        """
      // Static hosts intentionally take priority over synthetic answers.
      let profile =
        fake ? raw.replacingOccurrences(of: "hosts:\n  route.test: 203.0.113.17\n", with: "") : raw
      let main = try cfg.build(profile, interface: "lo0", routing: RoutingOptions(fakeIP: fake))
      let relay = try Relay.configuration(port: cfg.port, dnsPort: cfg.dnsPort)
        .replacingOccurrences(of: "tun:\n  enable: true", with: "tun:\n  enable: false")
        .replacingOccurrences(
          of: "dns:\n", with: "mixed-port: \(ports[3])\ndns:\n  listen: 127.0.0.1:\(ports[4])\n")
      let controller = Controller(cfg)
      let initial = try cfg.build(profile)
      let log = Pipe()
      for (i, yaml) in [initial, relay].enumerated() {
        let parsed = try XCTUnwrap(try Yams.load(yaml: yaml) as? Object)
        guard (parsed["tun"] as? Object)?["enable"] as? Bool != true else {
          throw Failure("Unexpected TUN")
        }
        let dir = root.appendingPathComponent("core-\(i)")
        let file = dir.appendingPathComponent("config.yaml")
        try Files.write(Data(yaml.utf8), to: file)
        let child = Sidecar.process(binary: binary, directory: dir, file: file)
        if i == 0 { child.standardOutput = log }
        try child.run()
        children.append(child)
        if i == 0 {
          for _ in 0..<40 {
            if (try? await controller.call("version")) != nil { break }
            try await Task.sleep(for: .milliseconds(50))
          }
          try await controller.call("configs", "PUT", ["payload": main])
        }
        try await Controller.waitForDNS(ports[i == 0 ? 2 : 4])
      }
      let ip = try run(
        "/usr/bin/dig",
        ["@127.0.0.1", "-p", String(ports[4]), "+short", "+tries=1", "+time=2", "route.test", "A"]
      )
      .trimmingCharacters(in: .whitespacesAndNewlines)
      guard fake ? ip.hasPrefix("198.19.") : ip == "203.0.113.17" else {
        XCTFail("Unexpected DNS result: \(ip)")
        return
      }
      let proxy = ["-q", "--noproxy", "", "--socks5", "127.0.0.1:\(ports[3])", "--max-time", "3"]
      _ = try run("/usr/bin/curl", proxy + ["http://\(ip):9001/"])
      _ = try run("/usr/bin/curl", proxy + ["-H", "Host: headers.test", "http://203.0.113.21/"])
      _ = try run(
        "/usr/bin/curl", proxy + ["--resolve", "sni.test:443:203.0.113.22", "https://sni.test/"])
      try await controller.call("configs", "PUT", ["payload": initial])
      let trace = String(decoding: log.fileHandleForReading.availableData, as: UTF8.self)
      for domain in ["route.test", "headers.test", "sni.test"] {
        XCTAssertTrue(trace.contains("Domain(\(domain))"), trace)
      }
    }
  }
}
