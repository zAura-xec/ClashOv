import AppKit
import Charts
import SwiftUI

@MainActor final class Delegate: NSObject, NSApplicationDelegate {
  weak var mainWindow: NSWindow?
  var openMain: (() -> Void)?

  func showMainWindow() {
    NSApp.unhide(nil)
    NSApp.activate(ignoringOtherApps: true)
    if let mainWindow, mainWindow.isVisible || mainWindow.isMiniaturized {
      if mainWindow.isMiniaturized { mainWindow.deminiaturize(nil) }
      mainWindow.makeKeyAndOrderFront(nil)
    } else {
      openMain?()
    }
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    guard mainWindow != nil || openMain != nil else { return true }
    showMainWindow()
    return false
  }

  var client: Client? {
    didSet {
      guard maintenance == nil else { return }
      maintenance = Task {
        var counter = 0
        while !Task.isCancelled {
          try? await Task.sleep(for: .seconds(10))
          counter += 1
          await client?.maintenance(counter)
        }
      }
    }
  }
  private var maintenance: Task<Void, Never>?
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard let client else { return .terminateNow }
    if client.busy {
      client.problem = "操作进行中，完成后再退出"
      showMainWindow()
      return .terminateCancel
    }
    client.busy = true
    Task { @MainActor in
      do {
        try await client.stop()
        sender.reply(toApplicationShouldTerminate: true)
      } catch {
        client.busy = false
        client.report(error)
        sender.reply(toApplicationShouldTerminate: false)
        showMainWindow()
      }
    }
    return .terminateLater
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

// Track only the SwiftUI main scene. Menu bar and panel windows may also be visible.
private struct MainWindowAnchor: NSViewRepresentable {
  let delegate: Delegate
  @Environment(\.openWindow) private var openWindow

  final class Anchor: NSView {
    weak var owner: Delegate?
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if let window { owner?.mainWindow = window }
    }
  }

  func makeNSView(context: Context) -> Anchor {
    let anchor = Anchor()
    anchor.owner = delegate
    delegate.openMain = { [openWindow] in openWindow(id: "main") }
    return anchor
  }

  func updateNSView(_ nsView: Anchor, context: Context) {}
}

@main struct ClashOvApp: App {
  @NSApplicationDelegateAdaptor(Delegate.self) var delegate
  @State private var client = Client()
  var body: some Scene {
    Window("ClashOv", id: "main") {
      MainView(c: client)
        .background(MainWindowAnchor(delegate: delegate))
        .frame(minWidth: 960, minHeight: 680)
        .preferredColorScheme(
          client.library.appearance == "暗色"
            ? .dark : client.library.appearance == "浅色" ? .light : nil
        )
        .onAppear {
          delegate.client = client
          client.launch()
        }
        .onOpenURL { url in
          do {
            client.importAddress = try Subscription.address(url.absoluteString).absoluteString
            client.importing = true
            client.page = .profiles
            delegate.showMainWindow()
          } catch { client.report(error) }
        }
    }
    .windowStyle(.hiddenTitleBar)
    .defaultSize(width: 1140, height: 770)
    .commands {
      CommandGroup(after: .newItem) {
        Button("显示主窗口") { delegate.showMainWindow() }.keyboardShortcut("0")
      }
      CommandMenu("代理") {
        Button(client.running ? "停止内核" : "启动内核") {
          client.perform {
            if client.running { try await client.stop() } else { try await client.start() }
          }
        }.keyboardShortcut("k", modifiers: [.command, .shift])
        Button("导入订阅") {
          delegate.showMainWindow()
          client.page = .profiles
          client.importing = true
        }.keyboardShortcut("i")
      }
    }
    MenuBarExtra(
      "ClashOv",
      systemImage: client.running ? "bolt.horizontal.circle.fill" : "bolt.horizontal.circle"
    ) {
      StatusMenu(c: client, delegate: delegate)
    }
  }
}

struct StatusMenu: View {
  @Bindable var c: Client
  let delegate: Delegate
  var body: some View {
    Button("打开 ClashOv") { delegate.showMainWindow() }
    Divider()
    Text(c.running ? "↓ \(bytes(c.down.last ?? 0))/s   ↑ \(bytes(c.up.last ?? 0))/s" : "内核已停止")
    Button(c.running ? "停止内核" : "启动内核") {
      c.perform { if c.running { try await c.stop() } else { try await c.start() } }
    }.disabled(c.busy)
    Button(c.proxyActive ? "恢复原代理" : "开启系统代理") {
      if !c.serviceReady {
        delegate.showMainWindow()
      }
      c.perform { try await c.proxy(!c.proxyActive) }
    }.disabled(c.busy || (!c.running && !c.proxyActive && c.serviceReady))
    Button(c.tunActive ? "关闭 TUN" : "开启 TUN") {
      if !c.serviceReady {
        delegate.showMainWindow()
      }
      c.perform { try await c.tunnel(!c.tunActive) }
    }.disabled(c.busy || !c.running)
    Divider()
    Button("退出 ClashOv") { NSApp.terminate(nil) }.keyboardShortcut("q")

  }
}

func bytes(_ n: Int64) -> String {
  n == 0 ? "0 KB" : ByteCountFormatter.string(fromByteCount: n, countStyle: .binary)
}

struct Panel: ViewModifier {
  @Environment(\.colorScheme) private var scheme
  func body(content: Content) -> some View {
    content.padding(22)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background {
        RoundedRectangle(cornerRadius: 24).fill(.ultraThinMaterial).opacity(
          scheme == .dark ? 0.64 : 0.39)
      }
      .overlay(
        RoundedRectangle(cornerRadius: 24).stroke(
          LinearGradient(
            colors: [.white.opacity(0.72), .white.opacity(0.08)], startPoint: .topLeading,
            endPoint: .bottomTrailing))
      )
      .shadow(color: .blue.opacity(0.06), radius: 13, y: 7)
  }
}
extension View {
  func panel() -> some View { modifier(Panel()) }
}
struct Heading: View {
  let title: String
  let symbol: String
  init(_ title: String, _ symbol: String) {
    self.title = title
    self.symbol = symbol
  }
  var body: some View {
    HStack(spacing: 9) {
      Image(systemName: symbol).foregroundStyle(.blue)
      Text(title)
    }
    .font(.system(size: 16, weight: .semibold))
  }
}

struct MainView: View {
  private static let brandIcon = Bundle.main.url(forResource: "ClashOv", withExtension: "icns")
    .flatMap { NSImage(contentsOf: $0) }

  @Bindable var c: Client
  @Environment(\.colorScheme) var scheme
  @Environment(\.accessibilityReduceMotion) var reduce
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 7) {
        HStack {
          if let icon = Self.brandIcon {
            Image(nsImage: icon).resizable().interpolation(.high)
              .frame(width: 46, height: 46).frame(width: 37, height: 37)
              .accessibilityHidden(true)
          } else {
            Image(systemName: "bolt.horizontal.fill").font(.title2).foregroundStyle(.white)
              .frame(width: 37, height: 37).background(
                .blue.gradient, in: RoundedRectangle(cornerRadius: 12))
          }
          Text("ClashOv").font(.system(size: 22, weight: .bold))
        }.padding(.leading, 10).padding(.bottom, 19)
        ForEach(Page.allCases.filter { $0 != .kernel }) { page in
          if page == .settings { Divider().padding(.vertical, 10) }
          Button {
            withAnimation(reduce ? nil : .snappy(duration: 0.2)) { c.page = page }
          } label: {
            HStack(spacing: 13) {
              Image(systemName: page.icon).frame(width: 22)
              Text(page.rawValue)
              Spacer()
            }.font(.system(size: 15, weight: .medium)).padding(.horizontal, 15).frame(height: 44)
              .foregroundStyle(c.page == page ? Color.white : Color.primary.opacity(0.74))
              .background {
                if c.page == page {
                  RoundedRectangle(cornerRadius: 14).fill(.blue.gradient).shadow(
                    color: .blue.opacity(0.21), radius: 8, y: 4)
                }
              }
              .contentShape(Rectangle())
          }.buttonStyle(.plain)
        }
        Spacer()
        Button {
          c.page = .kernel
        } label: {
          VStack(alignment: .leading, spacing: 8) {
            HStack {
              Label("Mihomo", systemImage: "cpu")
              Spacer()
              Circle().fill(c.running ? .green : .secondary).frame(width: 8, height: 8)
            }
            Text(c.running ? c.version : "已停止").font(.caption).foregroundStyle(.secondary)
          }.padding(14).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 15))
        }.buttonStyle(.plain)
      }.padding(.horizontal, 16).padding(.top, 39).padding(.bottom, 22).frame(width: 193)
        .background(.ultraThinMaterial)
      Divider()
      VStack(spacing: 18) {
        HStack(spacing: 14) {
          Text(c.page.rawValue).font(.system(size: 25, weight: .bold))
          Spacer()
          if c.busy { ProgressView().controlSize(.small) }
          Label("内存  " + bytes(c.memory), systemImage: "memorychip").foregroundStyle(.secondary)
          Divider().frame(height: 18)
          Button {
            c.library.appearance = scheme == .light ? "暗色" : "浅色"
            c.save()
          } label: {
            Image(systemName: scheme == .light ? "moon" : "sun.max").frame(width: 34, height: 34)
              .background(.thinMaterial, in: Circle())
          }.buttonStyle(.plain).help("切换外观")
          Button {
            c.page = .logs
          } label: {
            Image(systemName: "bell").frame(width: 34, height: 34).background(
              .thinMaterial, in: Circle())
          }.buttonStyle(.plain).help("查看日志")
        }.frame(height: 40)
        switch c.page {
        case .home: Dashboard(c: c)
        case .profiles: Profiles(c: c)
        case .proxies: Nodes(c: c)
        case .settings, .kernel: Preferences(c: c)
        default: Diagnostics(c: c).id(c.page)
        }
      }.padding(23).padding(.top, 7)
    }
    .background {
      ZStack {
        Color(nsColor: .windowBackgroundColor)
        ForEach(0..<4, id: \.self) { k in
          RadialGradient(
            colors: [
              [Color.blue, .mint, .orange, .cyan][k].opacity([0.2, 0.09, 0.06, 0.16][k]), .clear,
            ], center: [UnitPoint.topLeading, .topTrailing, .bottomLeading, .bottomTrailing][k],
            startRadius: 0, endRadius: 680)
        }
      }.ignoresSafeArea()
    }
    .buttonStyle(GlassButton()).textFieldStyle(GlassField())
    .sheet(isPresented: $c.showInstaller) { ServiceGuide(c: c).buttonStyle(GlassButton()) }
    .sheet(isPresented: $c.importing) {
      ImportForm(c: c).buttonStyle(GlassButton()).textFieldStyle(GlassField())
    }
    .sheet(item: $c.editing) { item in
      Editor(c: c, item: item).buttonStyle(GlassButton()).textFieldStyle(GlassField())
    }
    .alert(
      "ClashOv",
      isPresented: Binding(get: { c.problem != nil }, set: { if !$0 { c.problem = nil } })
    ) {
      Button("好") { c.problem = nil }
    } message: {
      Text(c.problem ?? "")
    }
  }
}

struct Dashboard: View {
  @Bindable var c: Client
  var body: some View {
    GeometryReader { g in
      VStack(spacing: 18) {
        HStack(spacing: 18) {
          CorePower(client: c).frame(width: max(270, g.size.width * 0.335))
          Traffic(c: c)
        }.frame(height: g.size.height * 0.54)
        HStack(spacing: 18) {
          QuickControls(c: c).frame(width: max(270, g.size.width * 0.335))
          VStack(spacing: 12) {
            HStack {
              Heading("活跃连接", "point.3.connected.trianglepath.dotted")
              Text("\(c.flows.count)").foregroundStyle(.blue).padding(.horizontal, 8).background(
                .blue.opacity(0.1), in: Capsule())
              Spacer()
              Button("查看全部  ›") { c.page = .connections }.buttonStyle(.plain).foregroundStyle(
                .secondary)
            }
            if c.flows.isEmpty {
              Spacer()
              Label(c.running ? "等待流量进入代理" : "启动内核后查看连接", systemImage: "network").foregroundStyle(
                .secondary)
              Spacer()
            } else {
              HStack {
                Text("目标地址")
                Spacer()
                Text("代理链路")
                Text("累计下载").frame(width: 90, alignment: .trailing)
              }.font(.caption).foregroundStyle(.secondary)
              ScrollView {
                ForEach(c.flows.prefix(6)) { flow in
                  Divider()
                  HStack {
                    Text(flow.host)
                    Spacer()
                    Text(flow.chain).foregroundStyle(.secondary)
                    Text(bytes(flow.download)).frame(width: 90, alignment: .trailing)
                  }.lineLimit(1).padding(.vertical, 7)
                }
              }
            }
          }.panel()
        }
      }
    }
  }
}

struct Traffic: View {
  var c: Client
  @State private var span = 60
  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      HStack {
        Heading("实时流量", "waveform.path.ecg")
        Spacer()
        Choice(label: "范围", selection: $span, options: [15, 30, 60].map { ($0, "最近 \($0) 秒") })
      }
      HStack(spacing: 38) {
        rate("下载速率", c.down.last ?? 0, .blue, "arrow.down")
        rate("上传速率", c.up.last ?? 0, .mint, "arrow.up")
      }
      Chart {
        ForEach(0..<span, id: \.self) { index in
          series("下载", c.down[60 - span + index], index, .blue)
          series("上传", c.up[60 - span + index], index, .mint)
        }
      }.chartLegend(.hidden).chartYAxis { AxisMarks(position: .leading) }
        .chartXAxis {
          AxisMarks(values: [1 - span, -span / 2, 0]) { value in
            AxisValueLabel { if let n = value.as(Int.self) { Text(n == 0 ? "现在" : "\(n)s") } }
          }
        }.chartYScale(
          domain: 0...max(1, Double(max(c.down.max() ?? 0, c.up.max() ?? 0)) / 1_048_576 * 1.15))
      Divider()
      HStack(spacing: 24) {
        Label("累计下载  " + bytes(c.received), systemImage: "arrow.down.to.line")
        Label("累计上传  " + bytes(c.sent), systemImage: "arrow.up.to.line")
      }.foregroundStyle(.secondary).font(.callout)
    }.panel()
  }
  @ChartContentBuilder func series(_ name: String, _ value: Int64, _ index: Int, _ color: Color)
    -> some ChartContent
  {
    let x = index - span + 1
    let y = Double(value) / 1_048_576
    AreaMark(
      x: .value("秒", x), y: .value("MB/s", y), series: .value("方向", name), stacking: .unstacked
    )
    .foregroundStyle(
      LinearGradient(
        colors: [color.opacity(0.2), color.opacity(0.01)], startPoint: .top, endPoint: .bottom)
    ).interpolationMethod(.monotone)
    LineMark(x: .value("秒", x), y: .value("MB/s", y), series: .value("方向", name)).foregroundStyle(
      color
    ).interpolationMethod(.monotone)
  }
  func rate(_ title: String, _ n: Int64, _ color: Color, _ icon: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Label(title, systemImage: icon).foregroundStyle(color)
      HStack(alignment: .firstTextBaseline, spacing: 5) {
        Text(String(format: "%.2f", Double(n) / 1_048_576)).font(
          .system(size: 28, weight: .semibold)
        ).monospacedDigit().contentTransition(.numericText())
        Text("MB/s").foregroundStyle(.secondary).font(.caption)
      }
    }
  }
}
