import Foundation
import Testing

@testable import AppdeckKit

@MainActor @Suite struct DeviceConnectionTests {
  private let device = USBDevice(id: "00008110-0000000000000001", name: "Fixture iPad")

  private func write(_ source: String, to url: URL) throws -> URL {
    try TestScripts.data(source).write(to: url)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    return url
  }

  private func directory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "Appdeck-Connection-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    return url
  }

  private func proxy(in root: URL, bootstrap: Bool) throws -> URL {
    try write(#"""
      #!/usr/bin/python3
      import socket, sys
      local, remote = map(int, sys.argv[-1].split(':'))
      server = socket.socket()
      server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
      server.bind(('127.0.0.1', local))
      server.listen()
      while True:
          connection, _ = server.accept()
          greeting = b'HTTP/1.1 503 Service Unavailable\r\n'
          if remote == 48213:
              greeting = b'SSH-2.0-OpenSSH_fixture\r\n'
          elif remote == 44 and HAS_BOOTSTRAP:
              greeting = b'SSH-2.0-dropbear_fixture\r\n'
          try: connection.sendall(greeting)
          except OSError: pass
          connection.close()
      """#.replacingOccurrences(of: "HAS_BOOTSTRAP", with: bootstrap ? "True" : "False"),
      to: root.appending(path: "iproxy"))
  }

  private func ssh(in root: URL) throws -> URL {
    try write(#"""
      #!/usr/bin/python3
      import os, subprocess, sys
      from pathlib import Path
      password = subprocess.check_output([os.environ['SSH_ASKPASS']], text=True)
      with open(__file__ + '.attempts', 'a') as log:
          log.write('attempt\n')
      if password != 'changed-fixture-password':
          print('Permission denied (publickey,password).', file=sys.stderr)
          sys.exit(255)
      assert 'operator@127.0.0.1' in sys.argv
      print('A login banner is not a port: 12345')
      print('APPDECK_PORT=48212\nAPPDECK_PORT=48213\nAPPDECK_PORT=48213')
      """#, to: root.appending(path: "ssh"))
  }

  private func finish(_ predicate: () -> Bool) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now + .seconds(8)
    while !predicate(), clock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
    try #require(predicate(), "Device negotiation did not reach its expected state")
  }

  @Test func changedBootstrapLoginRetriesInPlaceAndUsesFirstReachableConfiguredPort() async throws {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let ssh = try ssh(in: root)
    let connection = DeviceConnection(proxy: try proxy(in: root, bootstrap: true), ssh: ssh)
    defer { connection.cancel() }
    var events = [DeviceConnection.Event]()
    connection.begin(device: device, localPort: try USBTunnel.availablePort()) { events.append($0) }
    func requests() -> Int {
      events.filter { if case .needs(.bootstrapLogin, _) = $0 { true } else { false } }.count
    }
    try await finish { requests() == 1 }
    // The automatic default attempt has stopped; no password guessing continues in the background.
    let attempts = try String(contentsOf: URL(filePath: ssh.path + ".attempts"), encoding: .utf8)
    #expect(attempts == "attempt\n")
    connection.submitBootstrap(user: "operator", password: "wrong-fixture-password")
    try await finish { requests() == 2 }
    connection.submitBootstrap(user: "operator", password: "changed-fixture-password")
    try await finish { if case .ready = events.last { true } else { false } }
    guard case .ready(let service) = events.last else { return }
    #expect(service.devicePort == 48213 && !service.isBootstrapSSH)
    #expect(service.suggestedUser == "mobile")
    #expect(!events.contains { if case .failed = $0 { true } else { false } })
  }

  @Test func unknownCustomPortCanBeEnteredAndCorrectedWithoutRestartingSetup() async throws {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let connection = DeviceConnection(proxy: try proxy(in: root, bootstrap: false), ssh: try ssh(in: root))
    defer { connection.cancel() }
    var events = [DeviceConnection.Event]()
    connection.begin(device: device, localPort: try USBTunnel.availablePort()) { events.append($0) }
    func requests() -> Int {
      events.filter { if case .needs(.port, _) = $0 { true } else { false } }.count
    }
    try await finish { requests() == 1 }
    connection.submitPort(48212)
    try await finish { requests() == 2 }
    connection.submitPort(48213)
    try await finish { if case .ready = events.last { true } else { false } }
    guard case .ready(let service) = events.last else { return }
    #expect(service.devicePort == 48213)
    #expect(!FileManager.default.fileExists(atPath: root.appending(path: "ssh.attempts").path))
  }

  @Test func cancelledAttemptCannotReplaceANewConnection() async throws {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let connection = DeviceConnection(proxy: try proxy(in: root, bootstrap: false))
    defer { connection.cancel() }
    let port = try USBTunnel.availablePort()
    var oldEvents = [DeviceConnection.Event]()
    var events = [DeviceConnection.Event]()
    connection.begin(device: device, localPort: port) { oldEvents.append($0) }
    connection.cancel()
    connection.begin(device: device, localPort: port) { events.append($0) }
    try await finish { if case .needs(.port, _) = events.last { true } else { false } }
    #expect(oldEvents.isEmpty)
    connection.submitPort(48213)
    try await finish { if case .ready = events.last { true } else { false } }
    connection.cancel()
    // Reusing the same local port waits for the cancelled listener to exit.
    connection.begin(device: device, localPort: port) { events.append($0) }
    try await finish { if case .needs(.port, _) = events.last { true } else { false } }
    connection.submitPort(48213)
    try await finish { if case .ready = events.last { true } else { false } }
  }
}
