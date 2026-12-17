import SwiftUI

enum Optics {
  static let blue = LinearGradient(
    colors: [Color(red: 0.20, green: 0.65, blue: 1), Color(red: 0.03, green: 0.39, blue: 0.97)],
    startPoint: .topLeading, endPoint: .bottomTrailing)
  static func edge(_ dark: Bool) -> LinearGradient {
    LinearGradient(
      colors: [.white.opacity(dark ? 0.38 : 0.96), .white.opacity(dark ? 0.06 : 0.32)],
      startPoint: .topLeading, endPoint: .bottomTrailing)
  }
}

private struct Press: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) var reduce
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.scaleEffect(configuration.isPressed && !reduce ? 0.955 : 1)
      .animation(reduce ? nil : .snappy(duration: 0.18), value: configuration.isPressed)
  }
}

struct CorePower: View {
  @Bindable var client: Client
  @Environment(\.accessibilityReduceMotion) private var reduce
  @Environment(\.colorScheme) private var scheme
  @State private var hovering = false
  @State private var pending: String?
  private var active: Bool { client.running }
  private var dark: Bool { scheme == .dark }
  private var action: String { pending ?? (active ? "停止内核" : "启动内核") }
  private var destination: String {
    if !active { return client.active.name }
    if client.mode == "direct" { return "DIRECT" }
    return client.chosen?.now ?? client.active.name
  }

  var body: some View {
    GeometryReader { geometry in
      let large = geometry.size.height >= 300
      VStack(spacing: 0) {
        HStack {
          Heading("Mihomo", "cpu")
          Spacer()
          HStack(spacing: 6) {
            Circle().fill(active ? Color.green : .secondary).frame(width: 7, height: 7)
            Text(active ? "运行中" : "已停止").font(.system(size: 12, weight: .medium))
          }.padding(.horizontal, 10).frame(height: 26)
            .background((active ? Color.mint : Color.secondary).opacity(0.12), in: Capsule())
        }
        Spacer(minLength: 10)
        VStack(spacing: large ? 9 : 5) {
          Text("运行时长").foregroundStyle(.secondary).font(.callout)
          TimelineView(.periodic(from: .now, by: 1)) { time in
            let seconds = active ? max(0, Int(time.date.timeIntervalSince(client.started))) : 0
            Text(String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60))
              .font(
                .system(
                  size: min(48, geometry.size.width * 0.155), weight: .semibold, design: .rounded)
              )
              .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
              .foregroundStyle(Color.primary.opacity(active ? 0.88 : 0.42))
              .contentTransition(.numericText(countsDown: false))
              .animation(reduce ? nil : .snappy(duration: 0.2), value: seconds)
          }
        }
        Spacer(minLength: 10)
        Button {
          client.page = active ? .proxies : .profiles
        } label: {
          HStack(spacing: 10) {
            Image(systemName: active ? "network" : "square.3.layers.3d").font(.system(size: 16))
              .foregroundStyle(.blue)
            Text(destination).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(
              .middle)
            Spacer(minLength: 2)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(
              .secondary)
          }.padding(.horizontal, 15).frame(height: large ? 48 : 42)
            .background(
              .primary.opacity(dark ? 0.055 : 0.038), in: RoundedRectangle(cornerRadius: 14)
            )
            .contentShape(Rectangle())
        }.buttonStyle(Press()).help(active ? "切换节点" : "选择配置")
        Spacer().frame(height: large ? 14 : 10)
        Button {
          guard !client.busy else { return }
          let stopping = client.running
          pending = stopping ? "正在停止…" : "正在启动…"
          client.perform {
            defer { pending = nil }
            if stopping { try await client.stop() } else { try await client.start() }
          }
        } label: {
          HStack(spacing: 9) {
            Image(systemName: pending != nil ? "ellipsis" : active ? "stop.fill" : "power")
              .font(.system(size: active ? 12 : 16, weight: .semibold))
            Text(action).font(.system(size: 15, weight: .semibold))
          }
          .frame(maxWidth: .infinity).frame(height: large ? 52 : 46)
          .foregroundStyle(active ? (hovering ? Color.red : Color.blue) : Color.white)
          .background {
            if active {
              Capsule().fill(.white.opacity(dark ? 0.09 : 0.6))
              Capsule().fill(hovering ? Color.red.opacity(0.07) : Color.clear)
            } else {
              Capsule().fill(Optics.blue).brightness(hovering ? 0.045 : 0)
            }
          }
          .overlay(Capsule().strokeBorder(Optics.edge(dark), lineWidth: 1.2))
          .shadow(color: .blue.opacity(active ? 0.09 : 0.24), radius: 8, y: 4)
          .contentShape(Capsule())
        }.buttonStyle(Press()).disabled(client.busy).onHover { hovering = $0 }
          .animation(reduce ? nil : .easeOut(duration: 0.15), value: hovering)
          .accessibilityLabel(action)
      }.frame(width: geometry.size.width, height: geometry.size.height)
    }.panel().background(.blue.opacity(dark ? 0.085 : 0.06), in: RoundedRectangle(cornerRadius: 24))
  }
}

// The sliding lens stretches between stops and settles at its original volume.
private struct Lens: View, Animatable {
  var position: CGFloat
  let width: CGFloat
  var animatableData: CGFloat {
    get { position }
    set { position = newValue }
  }
  var body: some View {
    let stretch = 1 + 0.115 * abs(sin(position * .pi))
    RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Optics.blue)
      .overlay(
        RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Optics.edge(false))
      )
      .shadow(color: .blue.opacity(0.25), radius: 5, y: 3)
      .frame(width: width).scaleEffect(x: stretch, y: 1 / sqrt(stretch)).offset(x: width * position)
  }
}

private struct ModeBar: View {
  @Bindable var client: Client
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduce
  @State private var hover: String?
  let modes = [
    ("rule", "规则", "arrow.triangle.branch"), ("global", "全局", "globe"),
    ("direct", "直连", "arrow.up.right"),
  ]
  var body: some View {
    let index = modes.firstIndex { $0.0 == client.mode } ?? 0
    HStack(spacing: 0) {
      ForEach(modes, id: \.0) { mode in
        let selected = mode.0 == client.mode
        Button {
          if !selected { client.changeMode(mode.0) }
        } label: {
          HStack(spacing: 5) {
            Image(systemName: mode.2).font(.system(size: 13, weight: .medium))
            Text(mode.1).font(.system(size: 13, weight: selected ? .semibold : .medium))
          }.lineLimit(1).foregroundStyle(selected ? .white : Color.primary.opacity(0.78))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
              .blue.opacity(hover == mode.0 && !selected ? 0.09 : 0),
              in: RoundedRectangle(cornerRadius: 13)
            )
            .contentShape(Rectangle())
        }.buttonStyle(Press()).onHover { hover = $0 ? mode.0 : nil }
          .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }.background {
      GeometryReader { g in
        Lens(position: CGFloat(index), width: g.size.width / 3)
          .animation(reduce ? nil : .spring(duration: 0.23, bounce: 0.21), value: index)
      }
    }
    .padding(4)
    .background(
      .blue.opacity(scheme == .dark ? 0.13 : 0.075), in: RoundedRectangle(cornerRadius: 17)
    )
    .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(Optics.edge(scheme == .dark)))
    .disabled(!client.running || client.busy).opacity(client.running ? 1 : 0.64)
    .accessibilityElement(children: .contain).accessibilityLabel("代理模式")
  }
}

struct GlassSwitch: ToggleStyle {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.isEnabled) private var enabled
  @Environment(\.accessibilityReduceMotion) private var reduce
  @State private var hovering = false
  func makeBody(configuration: Configuration) -> some View {
    let on = configuration.isOn
    let noMotion = reduce
    let dark = scheme == .dark
    Button {
      configuration.isOn.toggle()
    } label: {
      HStack(spacing: 10) {
        configuration.label
        Spacer(minLength: 6)
        ZStack {
          Capsule().fill(.secondary.opacity(dark ? 0.36 : 0.24))
          Capsule().fill(Optics.blue).opacity(on ? 1 : 0)
          Capsule().strokeBorder(Optics.edge(dark), lineWidth: 1)
          Circle().fill(
            LinearGradient(
              colors: [.white, Color(red: 0.91, green: 0.95, blue: 1)], startPoint: .top,
              endPoint: .bottom)
          )
          .overlay(Circle().strokeBorder(.white, lineWidth: 1))
          .shadow(color: .indigo.opacity(0.22), radius: 2, y: 1.5)
          .frame(width: 22, height: 22)
          .keyframeAnimator(initialValue: 1.0, trigger: on) { view, stretch in
            view.scaleEffect(x: noMotion ? 1 : stretch, y: noMotion ? 1 : 1 / sqrt(stretch))
          } keyframes: { _ in
            LinearKeyframe(1.16, duration: 0.075)
            SpringKeyframe(1, duration: 0.15, spring: .snappy)
          }
          .offset(x: on ? 10 : -10)
        }.frame(width: 48, height: 28)
          .shadow(color: .blue.opacity(on ? 0.19 : 0.03), radius: 5, y: 2)
          .animation(reduce ? nil : .spring(duration: 0.22, bounce: 0.24), value: on)
      }.padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
          .blue.opacity(hovering && enabled ? 0.055 : 0), in: RoundedRectangle(cornerRadius: 16)
        )
        .contentShape(Rectangle())
    }.buttonStyle(.plain).onHover { hovering = $0 }.opacity(enabled ? 1 : 0.85)
      .accessibilityRepresentation {
        Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
      }
  }
}

struct QuickControls: View {
  @Bindable var c: Client
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    GeometryReader { g in
      let roomy = g.size.height >= 236
      VStack(alignment: .leading, spacing: 0) {
        HStack {
          Heading("快捷控制", "slider.horizontal.3")
          Spacer()
          Button {
            c.page = .settings
          } label: {
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
              .frame(width: 26, height: 26).background(.blue.opacity(0.08), in: Circle())
          }.buttonStyle(.plain).help("网络设置")
        }
        Spacer(minLength: 6)
        if roomy { Text("代理模式").font(.callout).foregroundStyle(.secondary).padding(.bottom, 7) }
        ModeBar(client: c).frame(height: roomy ? 48 : 42)
        Spacer(minLength: 9)
        VStack(spacing: 0) {
          Toggle(
            isOn: Binding(
              get: { c.proxyActive }, set: { value in c.perform { try await c.proxy(value) } })
          ) {
            row(
              c.proxyActive && !c.running ? "恢复原代理" : "系统代理", "display", c.proxyActive,
              "HTTP / SOCKS", roomy)
          }.disabled(c.busy || (!c.running && !c.proxyActive && c.serviceReady))
          Divider().padding(.leading, 56).padding(.trailing, 14).opacity(0.58)
          Toggle(
            isOn: Binding(
              get: { c.tunActive }, set: { value in c.perform { try await c.tunnel(value) } })
          ) {
            row("TUN 模式", "network", c.tunActive, "虚拟网卡", roomy)
          }.disabled(c.busy || (!c.running && c.serviceReady))
        }.toggleStyle(GlassSwitch())
          .frame(height: min(roomy ? 154 : 120, max(92, g.size.height - (roomy ? 135 : 96))))
          .background(
            .white.opacity(scheme == .dark ? 0.055 : 0.28), in: RoundedRectangle(cornerRadius: 18)
          )
          .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Optics.edge(scheme == .dark)))
      }.frame(width: g.size.width, height: g.size.height)
    }.panel()
  }
  private func row(_ title: String, _ icon: String, _ on: Bool, _ subtitle: String, _ roomy: Bool)
    -> some View
  {
    HStack(spacing: 11) {
      Image(systemName: icon).font(.system(size: 16, weight: .medium)).foregroundStyle(
        on ? Color.white : Color.blue
      )
      .frame(width: 34, height: 34).background {
        RoundedRectangle(cornerRadius: 11).fill(.blue.opacity(0.10))
        if on { RoundedRectangle(cornerRadius: 11).fill(Optics.blue) }
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.system(size: 14, weight: .medium))
        if roomy {
          Text(title == "系统代理" && !c.library.pac.isEmpty ? "PAC" : subtitle).font(.caption)
            .foregroundStyle(.secondary)
        }
      }
    }
  }
}
