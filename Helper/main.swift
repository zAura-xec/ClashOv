import Foundation
import SystemConfiguration

typealias Object = [String: Any]

private let queue = DispatchQueue(label: NetworkService.label)
private let state = NetworkService.folder.appendingPathComponent("state")

final class Tunnel {
  private var process: Process?
  var active: Bool { process?.isRunning == true }

  func start(port: Int, dnsPort: Int) throws {
    guard !active else { return }
    let config = try Relay.configuration(port: port, dnsPort: dnsPort)
    let file = state.appendingPathComponent("relay.yaml")
    try Data(config.utf8).write(to: file, options: .atomic)
    let child = Process()
    child.executableURL = NetworkService.folder.appendingPathComponent("mihomo")
    child.arguments = ["-d", state.path, "-f", file.path]
    child.environment = ["HOME": state.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
    child.currentDirectoryURL = state
    let ready = DispatchSemaphore(value: 0)
    let pipe = Pipe()
    child.standardOutput = pipe
    child.standardError = pipe
    try child.run()
    process = child
    // Drain the pipe for the full lifetime of the relay. Never persist traffic logs.
    DispatchQueue.global(qos: .utility).async {
      var buffer = Data()
      var listening = false
      while true {
        let chunk = pipe.fileHandleForReading.availableData
        if chunk.isEmpty { break }
        if !listening {
          buffer.append(chunk)
          if String(decoding: buffer, as: UTF8.self).contains("Tun adapter listening at:") {
            listening = true
            ready.signal()
          }
          buffer = Data(buffer.suffix(1024))
        }
      }
    }
    for _ in 0..<60 {
      if ready.wait(timeout: .now() + 0.1) == .success && active { return }
      if !active { break }
    }
    stop()
    throw Failure("TUN 网卡创建失败，请检查其他 VPN 或虚拟网卡是否占用路由")
  }
  func stop() {
    guard let child = process else { return }
    if child.isRunning {
      child.terminate()
      for _ in 0..<40 where child.isRunning { Thread.sleep(forTimeInterval: 0.05) }
      if child.isRunning { kill(child.processIdentifier, SIGKILL) }
    }
    process = nil
  }
}

final class Manager {
  let proxy = SystemProxy()
  let tunnel = Tunnel()
  var owner: UUID?
  var flags: Int {
    (proxy.enabled ? NetworkService.proxyBit : 0) | (tunnel.active ? NetworkService.tunBit : 0)
  }
  func cleanup() {
    tunnel.stop()
    try? proxy.reconcile(restore: true)
    owner = nil
  }
  func handle(
    _ id: UUID, _ op: String, _ port: Int, _ dnsPort: Int, _ bypass: String, _ pac: String
  ) throws {
    guard owner == nil || owner == id else { throw Failure("另一客户端正在控制服务") }
    guard bypass.utf8.count <= 16384, pac.utf8.count <= 4096 else { throw Failure("代理参数过长") }
    owner = id
    switch op {
    case "status": break
    case "enable":
      guard (1024...65535).contains(port) else { throw Failure("代理端口无效") }
      do { try proxy.enable(port: port, bypass: bypass, pac: pac) } catch {
        if proxy.enabled { try? proxy.reconcile(restore: true) }
        throw error
      }
    case "restore": try proxy.reconcile(restore: true)
    case "guard": try proxy.reconcile(restore: false)
    case "tunStart": try tunnel.start(port: port, dnsPort: dnsPort)
    case "tunStop": tunnel.stop()
    default: throw Failure("服务操作无效")
    }
  }
}

let manager = Manager()
let uid = uid_t(CommandLine.arguments.dropFirst().first ?? "") ?? 0
let approvedHash = CommandLine.arguments.dropFirst(2).first ?? ""
guard geteuid() == 0, uid > 0, let approvedIdentity = ClientIdentity(cdHash: approvedHash) else {
  exit(1)
}
umask(0o077)
try FileManager.default.createDirectory(
  at: state, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
manager.cleanup()

final class Session: NSObject, NetworkProtocol {
  let id = UUID()
  func request(
    _ operation: String, port: Int, dnsPort: Int, bypass: String, pac: String,
    reply: @escaping (Int, String) -> Void
  ) {
    queue.async {
      do {
        try manager.handle(self.id, operation, port, dnsPort, bypass, pac)
        reply(manager.flags, "")
      } catch { reply(manager.flags, error.localizedDescription) }
    }
  }
}
final class Listener: NSObject, NSXPCListenerDelegate {
  private let clientIdentity: ClientIdentity
  init(identity: ClientIdentity) {
    self.clientIdentity = identity
    super.init()
  }
  func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection)
    -> Bool
  {
    guard connection.effectiveUserIdentifier == uid else { return false }
    clientIdentity.apply(to: connection)
    let session = Session()
    connection.exportedInterface = NSXPCInterface(with: NetworkProtocol.self)
    connection.exportedObject = session
    let id = session.id
    connection.invalidationHandler = {
      queue.async { if manager.owner == id { manager.cleanup() } }
    }
    connection.resume()
    return true
  }
}
let delegate = Listener(identity: approvedIdentity)
let listener = NSXPCListener(machServiceName: NetworkService.label)
listener.delegate = delegate
signal(SIGTERM, SIG_IGN)
let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: queue)
termination.setEventHandler {
  manager.cleanup()
  exit(0)
}
termination.resume()
listener.resume()
dispatchMain()
