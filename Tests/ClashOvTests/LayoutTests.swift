import SwiftUI
import XCTest

@testable import ClashOv

final class LayoutTests: XCTestCase {
  @MainActor func testPageLayout() throws {
    _ = NSApplication.shared
    let client = Client()
    client.library = Library()
    client.problem = nil
    for page in Page.allCases {
      client.page = page
      let view = NSHostingView(rootView: MainView(c: client))
      let bounds = NSRect(x: 0, y: 0, width: 1080, height: 720)
      let window = NSWindow(
        contentRect: bounds, styleMask: [.borderless], backing: .buffered, defer: false)
      window.contentView = view
      view.frame = bounds
      view.layoutSubtreeIfNeeded()
      XCTAssertLessThanOrEqual(view.fittingSize.width, 960, page.rawValue)
      XCTAssertLessThanOrEqual(view.fittingSize.height, 680, page.rawValue)
      if let path = ProcessInfo.processInfo.environment["CLASHOV_PREVIEWS"] {
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(
          to: URL(fileURLWithPath: path).appendingPathComponent("\(page).png"))
      }
      window.contentView = nil
    }
  }
}

extension LayoutTests {
  @MainActor func testDashboardVariants() throws {
    _ = NSApplication.shared
    for (name, width, height, running, dark, mode) in [
      ("controls", 1429, 920, true, false, "rule"),
      ("compact", 960, 680, true, false, "global"),
      ("night", 1160, 805, true, true, "direct"),
      ("idle", 1140, 770, false, false, "rule"),
    ] {
      let c = Client()
      c.library = Library()
      c.problem = nil
      c.running = running
      c.started = Date().addingTimeInterval(-4362)
      c.version = "v1.19.35"
      c.memory = 33_030_144
      c.mode = mode
      c.serviceReady = true
      c.tunActive = running && !dark
      c.proxyActive = running && dark
      let bounds = NSRect(x: 0, y: 0, width: width, height: height)
      let window = NSWindow(
        contentRect: bounds, styleMask: [.borderless], backing: .buffered, defer: false)
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      let view = NSHostingView(
        rootView: MainView(c: c).environment(\.colorScheme, dark ? .dark : .light))
      window.contentView = view
      view.frame = bounds
      view.layoutSubtreeIfNeeded()
      XCTAssertLessThanOrEqual(view.fittingSize.width, bounds.width)
      XCTAssertLessThanOrEqual(view.fittingSize.height, bounds.height)
      if let path = ProcessInfo.processInfo.environment["CLASHOV_PREVIEWS"] {
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: bounds))
        view.cacheDisplay(in: bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(
          to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
      }
      window.contentView = nil
    }
  }
}

extension LayoutTests {
  @MainActor func testGroupBarLayout() throws {
    _ = NSApplication.shared
    let c = Client()
    c.library = Library()
    c.problem = nil
    c.page = .proxies
    c.running = true
    c.mode = "rule"
    let nodes = ["香港", "东京", "新加坡", "洛杉矶", "首尔", "伦敦"].flatMap { city in
      (1...3).map { "\(city) · 0\($0)" }
    }
    for (index, node) in nodes.enumerated() { c.delays[node] = 22 + index * 9 }
    for (width, dark) in [(1200, false), (960, false), (1200, true)] {
      c.delays[nodes[1]] = dark ? nil : 31
      var names = ["AI", "代理", "流媒体", "自动选择", "故障转移", "GLOBAL"]
      if width == 960 { names += ["海外专线与低延迟游戏节点自动分流策略组", "其他"] }
      c.groups = names.enumerated().map { i, name in
        ClashOv.Group(id: name, type: "Selector", now: nodes[1], nodes: Array(nodes.dropLast(i)))
      }
      let bounds = NSRect(x: 0, y: 0, width: width, height: 760)
      let window = NSWindow(
        contentRect: bounds, styleMask: [.borderless], backing: .buffered, defer: false)
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      let view = NSHostingView(
        rootView: MainView(c: c).environment(\.colorScheme, dark ? .dark : .light))
      window.contentView = view
      view.frame = bounds
      view.layoutSubtreeIfNeeded()
      XCTAssertLessThanOrEqual(view.fittingSize.width, bounds.width)
      XCTAssertLessThanOrEqual(view.fittingSize.height, bounds.height)
      if let path = ProcessInfo.processInfo.environment["CLASHOV_PREVIEWS"] {
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: bounds))
        view.cacheDisplay(in: bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(
          to: URL(fileURLWithPath: path).appendingPathComponent(
            dark ? "groups-dark.png" : (width == 960 ? "groups-small.png" : "groups.png")))
      }
      window.contentView = nil
    }
  }
}
