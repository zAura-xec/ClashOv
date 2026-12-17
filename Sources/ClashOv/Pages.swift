import SwiftUI
import UniformTypeIdentifiers

struct Profiles: View {
  @Bindable var c: Client
  var body: some View {
    VStack(spacing: 16) {
      HStack {
        Button("打开本地 YAML", systemImage: "folder") {
          let panel = NSOpenPanel()
          panel.allowedContentTypes = ["yaml", "yml"].compactMap { UTType(filenameExtension: $0) }
          if panel.runModal() == .OK, let url = panel.url {
            c.perform {
              let text = try String(contentsOf: url, encoding: .utf8)
              try await c.install(
                Subscription(name: url.deletingPathExtension().lastPathComponent, yaml: text))
            }
          }
        }
        Spacer()
        Button("导入订阅", systemImage: "plus") {
          c.importAddress = ""
          c.importing = true
        }.buttonStyle(GlassButton(prominent: true))
      }.controlSize(.large)
      ScrollView {
        ForEach(c.library.items) { item in
          VStack(alignment: .leading, spacing: 14) {
            HStack {
              Heading(item.name, item.url == nil ? "doc" : "cloud")
              Spacer()
              if item.id == c.active.id {
                Label("使用中", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
              } else {
                Button("使用配置") { c.perform { try await c.install(item, activate: true) } }
                Button(role: .destructive) {
                  if let j = c.library.items.firstIndex(where: { $0.id == item.id }) {
                    c.library.items.remove(at: j)
                    if j < c.library.active { c.library.active -= 1 }
                    c.save()
                  }
                } label: {
                  Image(systemName: "trash")
                }
              }
            }
            HStack {
              Text(item.url?.host ?? "本地配置")
              if let date = item.updated {
                Text(date, style: .relative)
                Text("前更新")
              }
              if item.interval > 0 { Text("每 \(item.interval) 小时更新") }
            }.foregroundStyle(.secondary)
            HStack {
              if let total = item.quota["total"], total > 0 {
                let left = total - min(total, item.quota["upload"] ?? 0)
                Text(
                  "剩余 " + bytes(max(0, left - (item.quota["download"] ?? 0))) + " / " + bytes(total)
                )
              }
              if let expires = item.quota["expire"], expires > 0 {
                Text(Date(timeIntervalSince1970: Double(expires)), style: .date)
                Text("到期")
              }
              Spacer()
              if item.url != nil {
                Button("更新") { c.perform { try await c.install(item.refresh()) } }
              }
              Button("编辑 YAML", systemImage: "square.and.pencil") { c.editing = item }
            }
          }.panel().padding(2)
        }
      }
    }.disabled(c.busy)
  }
}

struct Editor: View {
  var c: Client
  @State var item: Subscription
  @State private var error = ""
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      TextField("配置名称", text: $item.name).font(.title2)
      if item.url != nil {
        Stepper(
          item.interval == 0 ? "手动更新" : "每 \(item.interval) 小时更新", value: $item.interval,
          in: 0...720)
      }
      TextEditor(text: $item.yaml).font(.system(size: 14, design: .monospaced))
        .scrollContentBackground(.hidden).padding(10).background(
          .thinMaterial, in: RoundedRectangle(cornerRadius: 12))
      if !error.isEmpty {
        Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
          .textSelection(.enabled)
      }
      HStack {
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button("校验并保存") {
          c.perform {
            do {
              try await c.install(item)
              dismiss()
            } catch { self.error = error.localizedDescription }
          }
        }.buttonStyle(GlassButton(prominent: true)).keyboardShortcut(.defaultAction).disabled(
          item.name.isEmpty)
      }
    }.disabled(c.busy).interactiveDismissDisabled(c.busy).padding(22).frame(width: 660, height: 530)
  }
}

struct ImportForm: View {
  @Bindable var c: Client
  @State private var name = ""
  @State private var error = ""
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Heading("远程订阅", "cloud")
      TextField("订阅名称（可选）", text: $name)
      TextField("https:// 或 clash://install-config", text: $c.importAddress)
      Text("仅导入可信来源的 Mihomo YAML。配置可能包含外部资源地址，校验时可能下载依赖。").foregroundStyle(.secondary).fixedSize(
        horizontal: false, vertical: true)
      if !error.isEmpty {
        Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
          .textSelection(.enabled)
      }
      HStack {
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button(c.busy ? "正在下载并校验…" : "下载并校验") {
          error = ""
          c.perform {
            do {
              let url = try Subscription.address(c.importAddress)
              let item = Subscription(
                name: name.isEmpty ? url.host ?? "远程配置" : name, url: url, interval: 24)
              try await c.install(item.refresh())
              dismiss()
            } catch { self.error = error.localizedDescription }
          }
        }.buttonStyle(GlassButton(prominent: true)).keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(width: 480).controlSize(.large).disabled(c.busy).interactiveDismissDisabled(
      c.busy)
  }
}

struct Nodes: View {
  @Bindable var c: Client
  @State private var query = ""
  @State private var groupID = ""
  @State private var hide = false
  @State private var sort = 0
  var group: Group? { c.groups.first { $0.id == groupID } ?? c.chosen }
  func filtered(_ group: Group) -> [String] {
    let list = group.nodes.filter {
      (query.isEmpty || $0.localizedCaseInsensitiveContains(query)) && (!hide || c.delays[$0] != 0)
    }
    if sort == 1 { return list.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
    if sort == 2 { return list.sorted { rank($0) < rank($1) } }
    return list
  }
  func rank(_ name: String) -> Int {
    guard let d = c.delays[name], d > 0 else { return Int.max }
    return d
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      if let group {
        HStack(spacing: 14) {
          ProxyGroupBar(
            groups: c.groups, selection: Binding(get: { group.id }, set: { groupID = $0 })
          )
          .frame(maxWidth: .infinity, alignment: .leading)
          Button(c.testing ? "测速中…" : "整组测速", systemImage: "bolt") { c.test(group.nodes) }
            .fixedSize().disabled(
              c.testing)
        }
        HStack {
          SearchBox(prompt: "搜索节点", query: $query)
          Toggle("隐藏超时", isOn: $hide).toggleStyle(.switch)
          Choice(label: "排序", selection: $sort, options: [(0, "默认排序"), (1, "按名称"), (2, "按延迟")])
        }
        let matches = filtered(group)
        if matches.isEmpty {
          EmptyPanel(
            symbol: "magnifyingglass", title: "没有匹配的节点", detail: "检查搜索关键词或超时筛选。",
            actionTitle: "清除筛选"
          ) {
            query = ""
            hide = false
          }
        } else {
          ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 245), spacing: 12)], spacing: 12) {
              ForEach(matches, id: \.self) { name in
                let selected = name == group.now
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                HStack {
                  Button {
                    c.select(group, name)
                  } label: {
                    HStack {
                      Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.white : Color.secondary)
                      Text(name).lineLimit(2).fontWeight(selected ? .semibold : .regular)
                        .foregroundStyle(selected ? Color.white : Color.primary)
                      Spacer(minLength: 0)
                    }.frame(minHeight: 35).padding(.leading, 15).padding(.vertical, 15)
                      .contentShape(Rectangle())
                  }.buttonStyle(.plain).disabled(group.type.lowercased() != "selector")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                  Button {
                    c.test([name])
                  } label: {
                    if let delay = c.delays[name] {
                      Text(delay == 0 ? "超时" : "\(delay) ms")
                    } else {
                      Image(systemName: "bolt")
                    }
                  }.buttonStyle(GlassButton(onAccent: selected))
                    .disabled(c.testing).help("延迟测试")
                }.padding(.trailing, 15)
                  .background {
                    if selected {
                      shape.fill(
                        LinearGradient(
                          colors: [
                            Color(red: 0.035, green: 0.46, blue: 0.90),
                            Color(red: 0.09, green: 0.29, blue: 0.87),
                          ],
                          startPoint: .topLeading, endPoint: .bottomTrailing)
                      )
                      .overlay(shape.strokeBorder(.white.opacity(0.26)))
                    } else {
                      shape.fill(.regularMaterial)
                    }
                  }
              }
            }
          }.frame(idealHeight: 360).id(group.id)
        }
      } else {
        EmptyPanel(
          symbol: "paperplane", title: "暂无代理组",
          detail: c.running ? "当前配置没有代理组，可以切换到其他配置。" : "选择配置并启动内核后，即可查看和切换节点。", actionTitle: "管理订阅"
        ) { c.page = .profiles }
      }
    }.disabled(c.busy).panel()
  }
}

struct Diagnostics: View {
  @Bindable var c: Client
  @State private var query = ""
  @State private var level = "全部"
  @State private var confirm = false
  func match(_ s: String) -> Bool { query.isEmpty || s.localizedCaseInsensitiveContains(query) }

  var body: some View {
    VStack(spacing: 16) {
      HStack(spacing: 12) {
        SearchBox(prompt: c.page == .connections ? "搜索目标地址、进程、规则或链路" : "关键词筛选", query: $query)
        if c.page == .connections {
          Button("断开全部", role: .destructive) { confirm = true }.disabled(c.flows.isEmpty || c.busy)
            .confirmationDialog("断开所有活跃连接？", isPresented: $confirm) {
              Button("断开", role: .destructive) { c.disconnect() }
            }
        }
        if c.page == .logs {
          Choice(
            label: "日志级别", selection: $level,
            options: ["全部", "debug", "info", "warning", "error"].map { ($0, $0) })
          Button("清空") { c.events = [] }.disabled(c.events.isEmpty)
        }
      }
      if c.page == .connections {
        let rows = c.flows.filter {
          match([$0.host, $0.process, $0.rule, $0.chain].joined(separator: " "))
        }
        if rows.isEmpty {
          empty
        } else {
          FlowRow()
          Divider()
          ScrollView {
            LazyVStack(spacing: 0) {
              ForEach(rows) { f in
                FlowRow(flow: f) { c.disconnect(f.id) }.disabled(c.busy)
                Divider()
              }
            }
          }
        }
      } else if c.page == .rules {
        let ids = c.rules.indices.filter { match(c.rules[$0]) }
        if ids.isEmpty {
          empty
        } else {
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
              ForEach(ids, id: \.self) { k in
                HStack {
                  Text("\(k+1)").foregroundStyle(.secondary).frame(width: 48, alignment: .trailing)
                  Text(c.rules[k]).textSelection(.enabled)
                }.padding(.vertical, 11)
                Divider()
              }
            }
          }
        }
      } else {
        let rows = c.events.filter { (level == "全部" || $0.level == level) && match($0.message) }
        if rows.isEmpty {
          empty
        } else {
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
              ForEach(rows) { event in
                HStack(alignment: .top) {
                  Text(event.time, style: .time).monospacedDigit().foregroundStyle(.secondary)
                  Text(event.level).foregroundStyle(event.level == "error" ? .red : .blue).frame(
                    width: 64)
                  Text(event.message).textSelection(.enabled)
                }.padding(.vertical, 10)
                Divider()
              }
            }
          }
        }
      }
    }.panel()
  }

  @ViewBuilder var empty: some View {
    if !query.isEmpty || level != "全部" {
      EmptyPanel(
        symbol: "magnifyingglass", title: "没有匹配结果", detail: "试试其他关键词或清除筛选条件。", actionTitle: "清除筛选"
      ) {
        query = ""
        level = "全部"
      }
    } else if c.page == .connections {
      EmptyPanel(
        symbol: "network", title: "暂无活跃连接",
        detail: c.running ? "流量经过代理时，连接会自动显示在这里。" : "启动内核后，可在这里查看经过代理的连接。")
    } else if c.page == .rules {
      EmptyPanel(
        symbol: "line.3.horizontal.decrease", title: "暂无分流规则",
        detail: c.running ? "当前配置没有分流规则。" : "启动内核后，可在这里查看生效的规则。")
    } else {
      EmptyPanel(symbol: "doc.text", title: "暂无日志", detail: "新的内核日志会自动显示在这里。")
    }
  }
}

private struct FlowRow: View {
  var flow: Flow? = nil
  var disconnect: () -> Void = {}
  var body: some View {
    HStack(spacing: 12) {
      column("目标地址", flow?.host)
      column("进程", flow?.process)
      column("命中规则", flow?.rule)
      column("链路", flow?.chain)
      Text(flow.map { bytes($0.download) } ?? "下载").monospacedDigit().frame(
        width: 84, alignment: .trailing)
      SwiftUI.Group {
        if flow != nil { Button("断开", role: .destructive, action: disconnect) } else { Text("操作") }
      }.frame(width: 68)
    }.font(flow == nil ? .callout : .body).foregroundStyle(flow == nil ? .secondary : .primary)
      .padding(.vertical, flow == nil ? 0 : 7)
  }
  func column(_ heading: String, _ value: String?) -> some View {
    let label = value.map { $0.isEmpty ? "—" : $0 } ?? heading
    return Text(label).lineLimit(1).truncationMode(.middle).frame(
      maxWidth: .infinity, alignment: .leading
    ).help(label).textSelection(.enabled)
  }
}

struct Preferences: View {
  @Bindable var c: Client
  @State private var port = ""

  private func routingSwitch(_ label: String, _ key: WritableKeyPath<RoutingOptions, Bool>)
    -> some View
  {
    HStack {
      Text(label)
      Spacer()
      Toggle(
        label,
        isOn: Binding(
          get: { c.library.routing[keyPath: key] },
          set: { c.updateRouting(key, $0) }
        )
      ).labelsHidden()
    }
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        if c.page == .settings {
          HStack {
            Heading("外观", "moon")
            Spacer()
            Choice(
              label: "主题", selection: $c.library.appearance,
              options: ["跟随系统", "浅色", "暗色"].map { ($0, $0) })
            Divider().frame(height: 20).padding(.horizontal, 10)
            Button("内核管理", systemImage: "cpu") { c.page = .kernel }
          }.panel()
          OptionsPanel(title: "系统代理", icon: "display") {
            Toggle("代理守卫 · 每 10 秒检查一次", isOn: $c.library.guardProxy)
            HStack {
              Text("绕过列表").frame(width: 80, alignment: .leading)
              TextField("绕过列表", text: $c.library.bypass).disabled(c.proxyActive)
            }
            HStack {
              Text("PAC 地址").frame(width: 80, alignment: .leading)
              TextField("留空使用 HTTP / SOCKS", text: $c.library.pac).disabled(c.proxyActive)
            }
            if c.proxyActive { Button("恢复原代理") { c.perform { try await c.proxy(false) } } }
            Text("仅接管启用时的主网络服务。先关闭代理再编辑绕过列表和 PAC。").foregroundStyle(.secondary)
          }
          OptionsPanel(title: "域名与分流", icon: "point.3.connected.trianglepath.dotted") {
            routingSwitch("DNS 劫持", \.hijack).disabled(c.tunActive)
            routingSwitch("Fake-IP", \.fakeIP).disabled(c.tunActive || !c.library.routing.hijack)
            Text(
              c.tunActive
                ? "关闭 TUN 后可修改 DNS 设置，避免中断现有连接。"
                : (c.library.routing.hijack
                  ? "TUN 接管普通 DNS 查询。关闭 Fake-IP 时使用真实 IP（Redir-Host）。" : "开启 DNS 劫持后可使用 Fake-IP。")
            ).font(.callout).foregroundStyle(.secondary)
            Divider()
            routingSwitch("域名嗅探", \.sniff)
            Text("从 HTTP、TLS 和 QUIC 连接中识别域名，辅助匹配分流规则。").font(.callout).foregroundStyle(.secondary)
          }
          OptionsPanel(title: "网络服务", icon: "network") {
            HStack {
              Label(
                c.serviceReady ? "服务已就绪" : "系统代理与 TUN 共用一次授权",
                systemImage: c.serviceReady ? "checkmark.circle.fill" : "lock.shield")
              Spacer()
              Button(c.serviceReady ? "管理服务" : "安装服务") { c.showInstaller = true }
            }
            Toggle("打开 ClashOv 时启动 Mihomo", isOn: $c.library.startsOnLaunch)
          }
        } else {
          OptionsPanel(title: "Mihomo", icon: "cpu") {
            LabeledContent("内核", value: c.running ? c.version : "未启动")
            HStack {
              Text("版本")
              Spacer()
              Choice(
                label: "版本", selection: $c.library.alpha,
                options: [(false, "稳定版"), (true, "本地 Alpha")],
                disabled: FileManager.default.isExecutableFile(atPath: Files.alpha.path)
                  ? [] : [true]
              ).disabled(c.running)
            }
            Text("可将可信 Alpha 可执行文件放在配置目录下并命名为 mihomo-alpha。").font(.caption).foregroundStyle(
              .secondary)
            Toggle("异常退出自动重启", isOn: $c.library.restart)
            HStack {
              Text("混合端口")
              TextField("混合端口", text: $port)
              Button("应用") {
                if let p = Int(port), (1024...65535).contains(p) {
                  c.library.port = p
                } else {
                  c.problem = "端口范围为 1024–65535"
                }
              }
            }.disabled(c.running).onAppear { port = String(c.library.port) }
            HStack {
              Button(c.running ? "停止" : "启动") {
                c.perform { if c.running { try await c.stop() } else { try await c.start() } }
              }
              Button("重启") {
                c.perform {
                  try await c.stop()
                  try await c.start()
                }
              }.disabled(!c.running)
              Button("热重载") { c.perform { try await c.install(c.active) } }.disabled(!c.running)
              Spacer()
              Button("打开配置目录") {
                c.save()
                NSWorkspace.shared.open(Files.root)
              }
            }
          }
        }
      }.padding(2)
    }.frame(idealHeight: 520).toggleStyle(.switch).disabled(c.busy)
      .onChange(of: c.library.appearance) { c.save() }
      .onChange(of: c.library.bypass) { c.save() }
      .onChange(of: c.library.pac) { c.save() }
      .onChange(of: c.library.startsOnLaunch) { c.save() }
      .onChange(of: c.library.restart) { c.save() }
      .onChange(of: c.library.alpha) { c.save() }
      .onChange(of: c.library.guardProxy) { c.save() }
      .onChange(of: c.library.port) { c.save() }
  }
}

private struct OptionsPanel<Content: View>: View {
  let title: String
  let icon: String
  @ViewBuilder var content: Content
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Heading(title, icon)
      content
    }.panel()
  }
}

struct ServiceGuide: View {
  @Bindable var c: Client
  @State private var message = ""
  @State private var preparing = false
  @State private var waiting = false
  @State private var started = Date()
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Heading(c.serviceReady ? "网络服务已就绪" : "安装网络服务", "lock.shield")
      Text("授权后，系统代理和 TUN 开关将通过本机服务执行。ClashOv 不读取或保存管理员密码。")
      if c.serviceReady {
        Label("现在可以从概览或菜单栏开启服务。", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
      } else {
        Text("在 macOS 安装器中完成安装并授权，然后返回此窗口。安装不会自动开启代理或 TUN。").foregroundStyle(.secondary)
        if waiting {
          Label("正在等待安装完成…", systemImage: "clock")
        } else if !c.serviceIssue.isEmpty {
          Text(c.serviceIssue).foregroundStyle(.orange)
        }
        if !message.isEmpty { Text(message).foregroundStyle(.red) }
      }
      HStack {
        Button(c.serviceReady ? "完成" : "稍后") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        if !c.serviceReady {
          Button(preparing ? "正在准备…" : "打开安装器") {
            waiting = false
            message = ""
            preparing = true
          }.buttonStyle(GlassButton(prominent: true)).disabled(preparing)
            .task(id: preparing) {
              guard preparing else { return }
              defer { preparing = false }
              do {
                let file = try await NetworkBridge.prepareInstaller()
                guard !Task.isCancelled, !c.serviceReady else { return }
                guard NSWorkspace.shared.open(file) else { throw Failure("无法打开 macOS 安装器。") }
                waiting = true
                started = Date()
              } catch { message = error.localizedDescription }
            }
        }
      }
    }.fixedSize(horizontal: false, vertical: true).padding(26).frame(width: 456)
      .task {
        while !Task.isCancelled {
          await c.refreshService()
          if c.serviceReady { return }
          if waiting && Date().timeIntervalSince(started) > 90 {
            waiting = false
            message = "尚未检测到匹配的服务，请检查安装结果。"
          }
          do { try await Task.sleep(for: .seconds(2)) } catch { return }
        }
      }
  }
}
