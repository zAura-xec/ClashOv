import SwiftUI

enum Page: String, CaseIterable, Identifiable {
  case home = "概览"
  case proxies = "代理节点"
  case profiles = "订阅管理"
  case connections = "连接"
  case rules = "规则"
  case logs = "日志"
  case settings = "设置"
  case kernel = "内核管理"
  var id: Self { self }
  var icon: String {
    switch self {
    case .home: "square.grid.2x2"
    case .proxies: "paperplane"
    case .profiles: "square.3.layers.3d"
    case .connections: "point.3.connected.trianglepath.dotted"
    case .rules: "line.3.horizontal.decrease"
    case .logs: "doc.text"
    case .settings: "gearshape"
    case .kernel: "cpu"
    }
  }
}

@MainActor @Observable final class Client {
  var page: Page = .home
  var library = Library()
  var problem: String?
  var running = false
  var busy = false
  var testing = false
  var started = Date()
  var version = ""
  var mode = "rule"
  var groups: [Group] = []
  var delays = [String: Int]()
  var flows: [Flow] = []
  var rules: [String] = []
  var events: [Event] = []
  var down = Array(repeating: Int64(0), count: 60)
  var up = Array(repeating: Int64(0), count: 60)
  var memory: Int64 = 0
  var received: Int64 = 0
  var sent: Int64 = 0
  var proxyActive = false
  var tunActive = false
  var showInstaller = false
  var serviceReady = false
  var serviceIssue = ""
  private var checkingService = false
  private let bridge = NetworkBridge()
  private var launched = false
  private var boundInterface: String?
  var importAddress = ""
  var importing = false
  var editing: Subscription?
  var active: Subscription { library.items[library.active] }
  var chosen: Group? { groups.first { $0.id == "GLOBAL" && mode == "global" } ?? groups.first }
  var binary: URL { library.alpha ? Files.alpha : Files.stable }
  private let system = SystemProxy()
  private var process: Process?
  private var api: Controller?
  private var jobs: [Task<Void, Never>] = []
  private var failures = 0
  private var storageOK = true
  private var runtime: URL { Files.root.appendingPathComponent("runtime.yaml") }

  init() {
    if FileManager.default.fileExists(atPath: Files.library.path) {
      do {
        let saved = try JSONDecoder().decode(Library.self, from: Data(contentsOf: Files.library))
        guard saved.items.indices.contains(saved.active) else { throw Failure("配置索引损坏") }
        library = saved
      } catch {
        storageOK = false
        problem = "配置库损坏，已禁止覆盖。请检查 profiles.json"
      }
    }
    proxyActive = system.enabled
    if proxyActive { problem = "上次代理未恢复，请点击恢复原代理。" }
  }

  func persist() throws {
    guard storageOK else { throw Failure("配置库只读") }
    try Files.write(try JSONEncoder().encode(library), to: Files.library)
  }
  func save() { do { try persist() } catch { report(error) } }
  func log(_ message: String, _ type: String = "info") {
    events.insert(Event(level: type, message: message), at: 0)
    if events.count > 500 { events.removeLast() }
  }
  func report(_ error: Error) {
    problem = error.localizedDescription
    log(error.localizedDescription, "error")
  }
  func perform(_ work: @escaping @MainActor () async throws -> Void) {
    guard !busy else { return }
    busy = true
    Task {
      defer { busy = false }
      do { try await work() } catch { report(error) }
    }
  }

  func launch() {
    guard !launched else { return }
    launched = true
    Task { await refreshService() }
    guard library.startsOnLaunch, storageOK, !proxyActive, !running else { return }
    perform { try await self.start() }
  }

  func refreshService() async {
    guard !checkingService else { return }
    checkingService = true
    defer { checkingService = false }
    let matches = await Task.detached { NetworkBridge.installed() }.value
    guard matches else {
      serviceIssue =
        FileManager.default.fileExists(
          atPath: NetworkService.folder.appendingPathComponent("client.hash").path)
        ? "已安装的服务与此版本不匹配，请覆盖安装新版网络服务。" : ""
      serviceReady = false
      return
    }
    do {
      let flags = try await bridge.send("status")
      serviceReady = true
      serviceIssue = ""
      proxyActive = system.enabled || flags & NetworkService.proxyBit != 0
      if tunActive && flags & NetworkService.tunBit == 0 {
        tunActive = false
        boundInterface = nil
        if let api { try await applyRouting(api, interface: nil, options: library.routing) }
        log("TUN 已停止", "warning")
      }
    } catch {
      serviceReady = false
      serviceIssue = error.localizedDescription
    }
  }

  func proxy(_ desired: Bool) async throws {
    if !desired && system.enabled {
      try system.reconcile(restore: true)
      proxyActive = false
      return
    }
    guard desired || proxyActive else { return }
    guard serviceReady else {
      showInstaller = true
      return
    }
    if desired {
      guard running, let api, process?.isRunning == true, api.config.port == library.port else {
        throw Failure("请先启动内核")
      }
    }
    do {
      let flags = try await bridge.send(desired ? "enable" : "restore", library: library)
      proxyActive = flags & NetworkService.proxyBit != 0
    } catch {
      await refreshService()
      throw error
    }
  }

  private func applyRouting(_ controller: Controller, interface: String?, options: RoutingOptions)
    async throws
  {
    let yaml = try controller.config.build(
      active.yaml, interface: interface, routing: options, mode: mode)
    try await controller.call("configs", "PUT", ["payload": yaml])
    try Files.write(Data(yaml.utf8), to: runtime)
  }

  func updateRouting(_ key: WritableKeyPath<RoutingOptions, Bool>, _ value: Bool) {
    guard !tunActive || key == \.sniff else { return }
    perform {
      let old = self.library.routing
      var next = old
      next[keyPath: key] = value
      if !next.hijack { next.fakeIP = false }
      do {
        if key == \.sniff, let api = self.api {
          try await self.applyRouting(api, interface: self.boundInterface, options: next)
        }
        self.library.routing = next
        try self.persist()
      } catch {
        self.library.routing = old
        if key == \.sniff, let api = self.api {
          try? await self.applyRouting(api, interface: self.boundInterface, options: old)
        }
        throw error
      }
    }
  }

  func tunnel(_ desired: Bool) async throws {
    guard desired != tunActive else { return }
    guard serviceReady else {
      showInstaller = true
      return
    }
    guard running, let api else { throw Failure("请先启动内核") }
    let service = bridge
    let settings = library
    if desired {
      let name = try NetworkBridge.defaultInterface()
      // Bind the ordinary user's outbound sockets before installing the tunnel routes.
      let dnsPort = settings.routing.hijack ? api.config.dnsPort : 0
      do {
        try await applyRouting(api, interface: name, options: settings.routing)
        if dnsPort != 0 { try await Controller.waitForDNS(dnsPort) }
        let flags = try await service.send("tunStart", library: settings, dnsPort: dnsPort)
        guard flags & NetworkService.tunBit != 0, process?.isRunning == true else {
          throw Failure("内核或虚拟网卡未就绪")
        }
        boundInterface = name
        tunActive = true
      } catch {
        _ = try? await bridge.send("tunStop")
        try? await applyRouting(api, interface: nil, options: settings.routing)
        throw error
      }
    } else {
      try await bridge.send("tunStop")
      boundInterface = nil
      tunActive = false
      try await applyRouting(api, interface: nil, options: settings.routing)
    }
    log(desired ? "TUN 已开启" : "TUN 已关闭")
  }

  private func releaseNetwork() async throws {
    if tunActive {
      try await bridge.send("tunStop")
      tunActive = false
      boundInterface = nil
    }
    try await proxy(false)
    if proxyActive { throw Failure("原代理未恢复，请检查网络服务。") }
  }

  func stop() async throws {
    try await releaseNetwork()
    process?.terminationHandler = nil
    clear()
    if let p = process, p.isRunning {
      p.terminate()
      for _ in 0..<70 {
        if !p.isRunning { break }
        try? await Task.sleep(for: .milliseconds(50))
      }
      if p.isRunning { throw Failure("内核尚未退出，请稍后重试") }
    }
    process = nil
    try? FileManager.default.removeItem(at: runtime)
    log("内核已停止")
  }

  private func clear() {
    running = false
    jobs.forEach { $0.cancel() }
    jobs.removeAll()
    api?.session.invalidateAndCancel()
    api = nil
    flows = []
    groups = []
    rules = []
    delays = [:]
    memory = 0
    received = 0
    sent = 0
    down = .init(repeating: 0, count: 60)
    up = down
  }

  func start() async throws {
    guard process == nil, !system.enabled else { throw Failure("请先停止内核并恢复原代理") }
    try await Controller.waitForMixedPort(library.port)
    var cfg = RuntimeConfig(
      port: library.port, controller: try Controller.freePort(), secret: UUID().uuidString)
    cfg.dnsPort = try Controller.dnsPort(excluding: [cfg.port, cfg.controller])
    let yaml = try cfg.build(active.yaml, routing: library.routing)
    try await Sidecar.validate(binary: binary, directory: Files.root, yaml: yaml)
    try Files.write(Data(yaml.utf8), to: runtime)
    let p = Sidecar.managedProcess(binary: binary, directory: Files.root, file: runtime)
    let controller = Controller(cfg)
    p.terminationHandler = { [weak self] child in
      Task { @MainActor in
        guard let self, self.process === child, self.running else { return }
        self.process = nil
        self.clear()
        do { try await self.releaseNetwork() } catch {
          self.report(error)
          return
        }
        self.log("Mihomo 意外退出", "error")
        if Date().timeIntervalSince(self.started) > 60 { self.failures = 0 }
        guard self.library.restart, self.failures < 3 else {
          self.problem = "内核意外退出"
          return
        }
        self.failures += 1
        self.perform {
          try await Task.sleep(for: .seconds(1))
          try await self.start()
        }
      }
    }
    try p.run()
    process = p
    api = controller
    do {
      for _ in 0..<80 {
        guard p.isRunning else { break }
        if let info = try? await controller.call("version"), let value = info["version"] as? String
        {
          version = value
          let actual = try await controller.call("configs")
          guard actual["mixed-port"] as? Int == library.port else { break }
          try await reloadInfo(controller)
          started = Date()
          running = true
          log("Mihomo \(value) 已启动 · 127.0.0.1:\(library.port)")
          watch(controller)
          return
        }
        try await Task.sleep(for: .milliseconds(100))
      }
      throw Failure("启动失败，请检查端口冲突及配置依赖")
    } catch {
      try? await stop()
      throw error
    }
  }

  func reloadInfo(_ c: Controller) async throws {
    let settings = try await c.call("configs")
    let proxies = try await c.call("proxies")["proxies"] as? [String: Object] ?? [:]
    let rows = try await c.call("rules")["rules"] as? [Object] ?? []
    guard api?.session === c.session else { return }
    mode = (settings["mode"] as? String ?? "rule").lowercased()
    groups = proxies.compactMap { name, value -> Group? in
      guard let all = value["all"] as? [String] else { return nil }
      return Group(
        id: name, type: value["type"] as? String ?? "", now: value["now"] as? String ?? "",
        nodes: all)
    }.sorted { ($0.id == "GLOBAL" ? 1 : 0, $0.id) < ($1.id == "GLOBAL" ? 1 : 0, $1.id) }
    rules = rows.map { row in
      ["type", "payload", "proxy"].compactMap { row[$0] as? String }.filter { !$0.isEmpty }.joined(
        separator: "    →    ")
    }
  }

  private func watch(_ c: Controller) {
    for path in ["traffic", "logs?level=debug", "connections?interval=1000", "memory"] {
      jobs.append(
        Task { [weak self] in
          while !Task.isCancelled {
            do {
              try await c.listen(path) { [weak self] data in
                guard let self, self.api?.session === c.session else { return }
                if path == "traffic" {
                  self.down.removeFirst()
                  self.down.append(data["down"] as? Int64 ?? 0)
                  self.up.removeFirst()
                  self.up.append(data["up"] as? Int64 ?? 0)
                } else if path.hasPrefix("connections") {
                  self.flows = (data["connections"] as? [Object] ?? []).map(Flow.init).sorted {
                    $0.download > $1.download
                  }
                  self.received = data["downloadTotal"] as? Int64 ?? 0
                  self.sent = data["uploadTotal"] as? Int64 ?? 0
                } else if path == "memory" {
                  self.memory = data["inuse"] as? Int64 ?? 0
                } else if let message = data["payload"] as? String {
                  self.log(message, data["type"] as? String ?? "info")
                }
              }
            } catch {
              if Task.isCancelled { return }
              self?.log("数据流 \(path) 断开，正在重连", "warning")
              try? await Task.sleep(for: .seconds(3))
            }
          }
        })
    }
  }

  func changeMode(_ value: String) {
    guard let api else { return }
    perform {
      try await api.call("configs", "PATCH", ["mode": value])
      self.mode = value
    }
  }
  func select(_ group: Group, _ name: String) {
    guard let api else { return }
    perform {
      try await api.call("proxies/" + Controller.encode(group.id), "PUT", ["name": name])
      try await self.reloadInfo(api)
    }
  }
  func disconnect(_ id: String? = nil) {
    guard let api else { return }
    perform {
      try await api.call("connections" + (id.map { "/" + Controller.encode($0) } ?? ""), "DELETE")
    }
  }
  func test(_ names: [String]) {
    guard let api, !testing else { return }
    testing = true
    Task {
      defer { testing = false }
      for offset in stride(from: 0, to: names.count, by: 8) {
        guard self.api?.session === api.session else { return }
        await withTaskGroup(of: (String, Int).self) { tasks in
          for name in names.dropFirst(offset).prefix(8) {
            tasks.addTask {
              let result = try? await api.call(
                "proxies/" + Controller.encode(name)
                  + "/delay?timeout=5000&url=https%3A%2F%2Fwww.gstatic.com%2Fgenerate_204")
              return (name, result?["delay"] as? Int ?? 0)
            }
          }
          for await (key, value) in tasks where self.api?.session === api.session {
            self.delays[key] = value
          }
        }
      }
    }
  }

  func install(_ item: Subscription, activate: Bool = false) async throws {
    let old = library
    let config =
      try api?.config
      ?? RuntimeConfig(
        port: library.port, controller: Controller.freePort(), secret: UUID().uuidString)
    let text = try config.build(item.yaml, interface: boundInterface, routing: library.routing)
    try await Sidecar.validate(binary: binary, directory: Files.root, yaml: text)
    let index = library.items.firstIndex { $0.id == item.id } ?? library.items.count
    let applies = activate || index == library.active
    if applies, let api {
      try await api.call("configs?force=true", "PUT", ["payload": text])
    }
    if index == library.items.count {
      library.items.append(item)
    } else {
      library.items[index] = item
    }
    if activate { library.active = index }
    do {
      if applies && running { try Files.write(Data(text.utf8), to: runtime) }
      try persist()
    } catch {
      library = old
      if applies, let api,
        let previous = try? config.build(
          active.yaml, interface: boundInterface, routing: library.routing)
      {
        _ = try? await api.call("configs?force=true", "PUT", ["payload": previous])
        try? Files.write(Data(previous.utf8), to: runtime)
      }
      throw error
    }
    if applies, let api {
      delays = [:]
      try await reloadInfo(api)
    }
    log("配置已保存 · " + item.name)
  }

  func maintenance(_ count: Int) async {
    guard !busy else { return }
    await refreshService()
    guard !busy else { return }
    if tunActive, (try? NetworkBridge.defaultInterface()) != boundInterface {
      perform {
        try await self.tunnel(false)
        self.problem = "出口网络已变化，已关闭 TUN。请确认网络后重新开启。"
      }
      return
    }
    if proxyActive && running && library.guardProxy && serviceReady && !system.enabled {
      do { try await bridge.send("guard") } catch {
        library.guardProxy = false
        report(error)
      }
    }
    if count % 6 == 0 {
      let due = library.items.filter {
        $0.url != nil && $0.interval > 0
          && Date().timeIntervalSince($0.updated ?? .distantPast) >= Double($0.interval) * 3600
      }
      guard !due.isEmpty else { return }
      perform {
        for item in due {
          do { try await self.install(item.refresh()) } catch {
            self.log("订阅更新失败 · " + item.name, "warning")
          }
        }
      }
    }
  }
}
