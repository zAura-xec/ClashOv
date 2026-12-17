import Foundation
import XCTest

@testable import ClashOv

final class ImportTests: XCTestCase {
  func testDatabaseSeedingDoesNotReplaceLocalUpdates() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let source = dir.appendingPathComponent("seed")
    let db = dir.appendingPathComponent("geoip.metadb")
    try Files.write(Data("seed".utf8), to: source)
    try Sidecar.prepareDatabase(directory: dir, source: source)
    XCTAssertEqual(try Data(contentsOf: db), Data("seed".utf8))
    try Files.write(Data("newer".utf8), to: db)
    try Sidecar.prepareDatabase(directory: dir, source: source)
    XCTAssertEqual(try Data(contentsOf: db), Data("newer".utf8))
  }

  func testDiagnosticsKeepSecretsOut() {
    let node = Sidecar.diagnostic("proxy[12]: unknown type secret-value")
    XCTAssertTrue(node.contains("节点 12"))
    XCTAssertFalse(node.contains("secret-value"))
    XCTAssertTrue(Sidecar.diagnostic("download geoip.metadb failed").contains("GeoIP"))
  }

  func testInvalidRuleIsRejected() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let binary = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(
        ".build/mihomo")
    do {
      try await Sidecar.validate(
        binary: binary, directory: dir, yaml: "rules:\n  - MATCH,MissingSecretGroup")
      XCTFail("Unexpected validation success")
    } catch let error as Failure {
      XCTAssertFalse(error.message.contains("MissingSecretGroup"))
      XCTAssertTrue(error.message.contains("规则"))
    }
  }
}
