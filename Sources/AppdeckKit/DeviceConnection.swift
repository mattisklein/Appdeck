import Foundation

/// Keeps upstream bootstrap waiting while device settings or alternate login details are supplied.
@MainActor public final class DeviceConnection {
  public enum Request: Equatable, Sendable { case bootstrapLogin, port }
  public enum Event: Equatable, Sendable {
    case connecting, checkingConfiguration
    case needs(Request, String?)
    case ready(USBSSHService)
    case failed(String)
  }

  private let tunnel = USBTunnel()
  private let proxy: URL?
  private let ssh: URL
  private var device: USBDevice?
  private var localPort: Int?
  private var onEvent: ((Event) -> Void)?
  private var task: Task<Void, Never>?
  private var run = UUID()

  public init(proxy: URL? = nil, ssh: URL = URL(filePath: "/usr/bin/ssh")) {
    self.proxy = proxy
    self.ssh = ssh
  }

  public func begin(device: USBDevice, localPort: Int, onEvent: @escaping (Event) -> Void) {
    cancel()
    self.device = device
    self.localPort = localPort
    self.onEvent = onEvent
    let token = run
    task = Task {
      guard token == run, !Task.isCancelled else { return }
      emit(.connecting, run: token)
      do {
        let service = try await tunnel.start(
          device: device, port: localPort, executable: proxy ?? USBTools.executable("iproxy"))
        if service.isBootstrapSSH {
          // One documented default attempt. Changed credentials are requested from the person.
          await discover(user: "root", password: "alpine", run: token)
        } else {
          emit(.ready(service), run: token)
        }
      } catch is CancellationError {} catch is USBConnectionError {
        emit(.needs(.port, USBConnectionError.sshUnavailable.localizedDescription), run: token)
      } catch { emit(.failed(error.localizedDescription), run: token) }
    }
  }

  public func submitBootstrap(user: String, password: String) {
    task?.cancel()
    let token = run
    task = Task { await discover(user: user, password: password, run: token) }
  }

  public func submitPort(_ port: Int) {
    task?.cancel()
    let token = run
    task = Task { await connect(ports: [port], run: token) }
  }

  public func requestPort() {
    task?.cancel()
    emit(.needs(.port, nil), run: run)
  }

  public func cancel() {
    run = UUID()
    task?.cancel()
    task = nil
    onEvent = nil
    device = nil
    localPort = nil
    tunnel.stop()
  }

  private func discover(user: String, password: String, run token: UUID) async {
    guard let localPort, token == run, !Task.isCancelled else { return }
    emit(.checkingConfiguration, run: token)
    do {
      let ports = try await SSHBootstrap.ports(localPort: localPort, user: user, password: password, executable: ssh)
      await connect(ports: ports, run: token)
    } catch is CancellationError {} catch SSHBootstrap.DiscoveryError.authentication {
      emit(.needs(.bootstrapLogin, SSHBootstrap.DiscoveryError.authentication.localizedDescription), run: token)
    } catch {
      emit(.needs(.port, error.localizedDescription), run: token)
    }
  }

  private func connect(ports: [Int], run token: UUID) async {
    guard let device, let localPort, token == run, !Task.isCancelled else { return }
    emit(.connecting, run: token)
    do {
      let service = try await tunnel.start(
        device: device, port: localPort, devicePorts: ports,
        executable: proxy ?? USBTools.executable("iproxy"))
      emit(.ready(service), run: token)
    } catch is CancellationError {} catch {
      emit(.needs(.port, error.localizedDescription), run: token)
    }
  }

  private func emit(_ event: Event, run token: UUID) {
    guard token == run, !Task.isCancelled else { return }
    onEvent?(event)
  }
}
