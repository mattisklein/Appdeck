import Darwin
import Foundation
import Testing

@testable import AppdeckKit

@Suite struct DeviceSetupTests {
  private func directory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(
      path: "Appdeck-Device-Test-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    return url
  }

  private func fixture(in root: URL, result: String = "success") throws -> URL {
    let file = root.appending(path: "bootstrap-fixture")
    let script = #"""
      #!/usr/bin/python3
      import json, os, sys, time
      from pathlib import Path
      assert sys.argv[1] == '--root-dir' and sys.argv[3:] == ['--redact', 'bootstrap']
      stage = Path(sys.argv[2])
      Path(__file__ + '.stage').write_text(str(stage))
      config = json.loads((stage / 'config.json').read_text())
      assert config['device']['usb'] is True and config['device']['port'] >= 1024
      assert 'host' not in config['device'] and 'udid' not in config['device']
      def prompt(text):
          sys.stdout.write(text[:8]); sys.stdout.flush(); time.sleep(.02)
          sys.stdout.write(text[8:]); sys.stdout.flush()
          return sys.stdin.readline().rstrip('\n')
      assert prompt('Apple ID email: ') == 'test@example.invalid'
      assert prompt('Apple ID password: ') == 'apple-fixture'
      assert prompt('Apple sent a 6-digit code - enter it: ') == '123456'
      config['apple'] = dict(email='test@example.invalid', directoryServicesIdentifier='123', password='apple-fixture', passwordToken='session-fixture')
      (stage / 'config.json').write_text(json.dumps(config))
      print('Apple ID: ***\nName: Test User\nStorefront: ***\nStep 2/3', flush=True)
      device = config['device']
      device['udid'] = prompt('device UDID (leave empty if only one is connected): ')
      assert device['udid'] == '00008110-0000000000000001'
      device['user'] = prompt('device SSH user (root, or one that can sudo) [mobile]: ')
      assert device['user'] == 'mobile'
      password = prompt('device SSH password: ')
      assert password == 'ssh-fixture'
      device['auth'] = dict(kind='password', password=password)
      (stage / 'config.json').write_text(json.dumps(config))
      print('minting credential (one-time)', flush=True)
      time.sleep(.03)
      if 'RESULT' != 'failure':
          (stage / 'credentials').mkdir()
          (stage / 'credentials/123.bin').write_bytes(bytes(range(8 if 'RESULT' == 'invalid-key' else 16)))
          (stage / 'credentials/123.arcade.bin').write_bytes(bytes(range(16, 32)))
          print('credential minted and cached\nStep 3/3\n[fail] optional fallback not available\nbootstrap complete', flush=True)
      else:
          print('[fail] mint failed: fixture SSH error', flush=True)
      """#.replacingOccurrences(of: "'RESULT'", with: "'" + result + "'")
    try TestScripts.data(script).write(to: file)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
    return file
  }

  @MainActor private func finish(_ predicate: () -> Bool) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now + .seconds(5)
    while !predicate(), clock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
    #expect(predicate())
  }

  @Test func ignoresMalformedOrDuplicateUSBIdentifiers() {
    let modern = "00008110-0000000000000001"
    let legacy = String(repeating: "a", count: 40)
    #expect(
      USBTools.identifiers(in: "\(modern)\n\(legacy)\n\(modern)\nnot-a-device\n../config.json\n")
        == [modern, legacy])
  }

  @MainActor @Test func bootstrapContinuesAfterLoginAndImportsOnlyValidatedAccountKeys()
    async throws
  {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let command = try fixture(in: root)
    let login = StoreSignIn(destination: root, profileDirectory: root.appending(path: "profiles"))
    defer { login.cancel() }
    var events = [StoreSignIn.Event]()
    try login.begin(tool: command, devicePort: 43210) { event in
      events.append(event)
      switch event {
      case .email: try? login.send("test@example.invalid")
      case .password: try? login.send("apple-fixture")
      case .code: try? login.send("123456")
      case .complete:
        #expect(login.isDeviceSetup && login.isActive)
        #expect(Setup.read(root: root) == .credentialMissing)
      case .device(.identifier): try? login.send("00008110-0000000000000001")
      case .device(.user): try? login.send("mobile")
      case .device(.password): try? login.send("ssh-fixture")
      case .minting: #expect(Setup.read(root: root) == .credentialMissing)
      default: break
      }
    }
    try await finish {
      events.last == .ready
        || events.contains(where: { if case .failed = $0 { true } else { false } })
    }
    #expect(events.last == .ready)
    #expect(Setup.read(root: root) == .ready)
    #expect(!login.isActive)
    #expect(events.filter { $0 == .complete }.count == 1)
    #expect(events.contains(.device(.identifier)) && events.contains(.minting))
    #expect(try Data(contentsOf: root.appending(path: "credentials/123.bin")) == Data(0..<16))
    #expect(
      try Data(contentsOf: root.appending(path: "credentials/123.arcade.bin")) == Data(16..<32))
    let config = try #require(
      JSONSerialization.jsonObject(with: Data(contentsOf: root.appending(path: "config.json")))
        as? [String: Any])
    let apple = try #require(config["apple"] as? [String: Any])
    let device = try #require(config["device"] as? [String: Any])
    #expect(apple["password"] == nil && apple["passwordToken"] as? String == "session-fixture")
    #expect((device["auth"] as? [String: Any])?["password"] == nil)
    #expect(device["port"] as? Int == 2222)
  }

  @MainActor @Test(arguments: ["failure", "changed-account", "invalid-key"])
  func neverCompletesWithoutAMatchingCredential(result: String) async throws {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let command = try fixture(in: root, result: result == "changed-account" ? "success" : result)
    let login = StoreSignIn(destination: root, profileDirectory: root.appending(path: "profiles"))
    defer { login.cancel() }
    var last: StoreSignIn.Event?
    try login.begin(tool: command, devicePort: 43210) { event in
      last = event
      switch event {
      case .email: try? login.send("test@example.invalid")
      case .password: try? login.send("apple-fixture")
      case .code: try? login.send("123456")
      case .device(.identifier): try? login.send("00008110-0000000000000001")
      case .device(.user): try? login.send("mobile")
      case .device(.password): try? login.send("ssh-fixture")
      case .minting where result == "changed-account":
        try? Data(#"{"apple":{"directoryServicesIdentifier":"456"}}"#.utf8).write(
          to: root.appending(path: "config.json"))
      default: break
      }
    }
    try await finish { if case .failed = last { true } else { last == .ready } }
    guard case .failed(let reason) = last else {
      Issue.record("Failed mint must not complete")
      return
    }
    #expect(!reason.contains("ssh-fixture") && !reason.contains("session-fixture"))
    let expectedSetup: Setup = result == "changed-account" ? .accountMissing : .credentialMissing
    #expect(Setup.read(root: root) == expectedSetup)
    #expect(
      !FileManager.default.fileExists(atPath: root.appending(path: "credentials/123.bin").path))
  }

  @MainActor @Test func cancellingAtDeviceStepRemovesTheTransientSession() async throws {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let command = try fixture(in: root)
    let login = StoreSignIn(destination: root, profileDirectory: root.appending(path: "profiles"))
    var waiting = false
    try login.begin(tool: command, devicePort: 43210) { event in
      switch event {
      case .email: try? login.send("test@example.invalid")
      case .password: try? login.send("apple-fixture")
      case .code: try? login.send("123456")
      case .device(.identifier): waiting = true
      default: break
      }
    }
    try await finish { waiting }
    let stage = try String(contentsOf: URL(filePath: command.path + ".stage"), encoding: .utf8)
    #expect(FileManager.default.fileExists(atPath: stage))
    login.cancel()
    #expect(!login.isActive && !login.isDeviceSetup)
    #expect(Setup.read(root: root) == .credentialMissing)
    #expect(!FileManager.default.fileExists(atPath: stage))
  }

  @MainActor @Test func existingSSHKeySetupAcceptsEmptyPassphraseAndSudoPassword() async throws {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let prior =
      #"{"apple":{"directoryServicesIdentifier":"123","email":"test@example.invalid"},"device":{"user":"mobile","auth":{"kind":"key"}}}"#
    try Data(prior.utf8).write(to: root.appending(path: "config.json"))
    let command = root.appending(path: "key-fixture")
    let script = #"""
      #!/usr/bin/python3
      import json, sys
      from pathlib import Path
      stage = Path(sys.argv[2])
      config = json.loads((stage / 'config.json').read_text())
      assert config['device']['auth']['kind'] == 'key'
      config['apple'] = dict(email='test@example.invalid', directoryServicesIdentifier='123', passwordToken='session-fixture')
      (stage / 'config.json').write_text(json.dumps(config))
      def prompt(text):
          print(text, end='', flush=True)
          return sys.stdin.readline().rstrip('\n')
      print('Step 2/3', flush=True)
      assert prompt('device UDID (leave empty if only one is connected): ') == '00008110-0000000000000001'
      config['device']['user'] = prompt('device SSH user (root, or one that can sudo) [mobile]: ')
      assert config['device']['user'] == 'mobile'
      config['device']['auth']['keyPath'] = prompt('SSH private key path [~/.ssh/id_ed25519]: ')
      assert config['device']['auth']['keyPath'] == '~/.ssh/test_fixture'
      assert prompt('key passphrase (leave empty if unencrypted): ') == ''
      assert prompt('sudo password (leave empty if not needed): ') == ''
      (stage / 'config.json').write_text(json.dumps(config))
      (stage / 'credentials').mkdir()
      (stage / 'credentials/123.bin').write_bytes(bytes(range(16)))
      """#
    try TestScripts.data(script).write(to: command)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: command.path)
    let login = StoreSignIn(destination: root)
    defer { login.cancel() }
    var events = [StoreSignIn.Event]()
    try login.begin(tool: command, devicePort: 43210) { event in
      events.append(event)
      switch event {
      case .device(.identifier): try? login.send("00008110-0000000000000001")
      case .device(.user): try? login.send("mobile")
      case .device(.keyPath): try? login.send("~/.ssh/test_fixture")
      case .device(.keyPassphrase), .device(.sudoPassword): try? login.send("")
      default: break
      }
    }
    try await finish {
      events.last == .ready
        || events.contains(where: { if case .failed = $0 { true } else { false } })
    }
    #expect(events.last == .ready)
    #expect(events.contains(.device(.keyPassphrase)) && events.contains(.device(.sudoPassword)))
    #expect(Setup.read(root: root) == .ready)
  }

  @MainActor @Test func managedTunnelUsesLoopbackAndStopsOnCancellation() async throws {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let command = root.appending(path: "iproxy-fixture")
    let script = #"""
      #!/usr/bin/python3
      import os, socket, sys
      from pathlib import Path
      assert sys.argv[1:4] == ['--source', '127.0.0.1', '--local']
      assert sys.argv[4:6] == ['--udid', '00008110-0000000000000001']
      server = socket.socket()
      server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
      server.bind(('127.0.0.1', int(sys.argv[6].split(':')[0])))
      server.listen()
      Path(__file__ + '.pid').write_text(str(os.getpid()))
      while True:
          connection, _ = server.accept()
          try: connection.sendall(b'SSH-2.0-OpenSSH_fixture\r\n')
          except OSError: pass
          connection.close()
      """#
    try TestScripts.data(script).write(to: command)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: command.path)
    let tunnel = USBTunnel()
    defer { tunnel.stop() }
    let port = try USBTunnel.availablePort()
    let service = try await tunnel.start(
      device: USBDevice(id: "00008110-0000000000000001", name: "Test iPhone"), port: port,
      executable: command)
    #expect(service.devicePort == 22 && service.suggestedUser == "mobile")
    let pidText = try String(contentsOf: URL(filePath: command.path + ".pid"), encoding: .utf8)
    let pid = try #require(Int32(pidText))
    #expect(kill(pid, 0) == 0)
    let retargeted = try await tunnel.start(
      device: USBDevice(id: "00008110-0000000000000001", name: "Test iPhone"),
      port: port, devicePorts: [22], executable: command)
    #expect(retargeted.devicePort == 22)
    try await finish { kill(pid, 0) != 0 }
    let replacementText = try String(
      contentsOf: URL(filePath: command.path + ".pid"), encoding: .utf8)
    let replacement = try #require(Int32(replacementText))
    #expect(kill(replacement, 0) == 0)
    tunnel.stop()
    try await finish { kill(replacement, 0) != 0 }
    let cancelled = Task {
      try await tunnel.start(
        device: USBDevice(id: "00008110-0000000000000001", name: "Test iPhone"), port: port,
        executable: command)
    }
    cancelled.cancel()
    await #expect(throws: CancellationError.self) { try await cancelled.value }
  }

  @MainActor @Test(arguments: [44, 2222, 0])
  func verifiesSSHBehindTheTunnelBeforeChoosingTheDevicePort(answeringPort: Int) async throws {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let command = root.appending(path: "iproxy-port-fixture")
    let script = #"""
      #!/usr/bin/python3
      import os, socket, sys, time
      from pathlib import Path
      local, remote = map(int, sys.argv[-1].split(':'))
      with open(__file__ + '.ports', 'a') as log:
          log.write(str(remote) + '\n')
      server = socket.socket()
      server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
      server.bind(('127.0.0.1', local))
      server.listen()
      while True:
          connection, _ = server.accept()
          if remote == ANSWERING_PORT:
              try:
                  connection.sendall(b'SSH-2.0-')
                  time.sleep(.02)
                  connection.sendall(b'dropbear_fixture\r\n' if remote == 44 else b'OpenSSH_fixture\r\n')
              except OSError: pass
          else:
              try: connection.sendall(b'HTTP/1.1 503 Service Unavailable\r\n')
              except OSError: pass
          connection.close()
      """#.replacingOccurrences(of: "ANSWERING_PORT", with: String(answeringPort))
    try TestScripts.data(script).write(to: command)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: command.path)
    let tunnel = USBTunnel()
    defer { tunnel.stop() }
    do {
      let service = try await tunnel.start(
        device: USBDevice(id: "00008110-0000000000000001", name: "Test iPad"),
        port: USBTunnel.availablePort(), executable: command)
      #expect(service.devicePort == answeringPort)
      #expect(service.isBootstrapSSH == (answeringPort == 44))
      #expect(service.suggestedUser == (answeringPort == 44 ? "root" : "mobile"))
      #expect(answeringPort != 0)
    } catch let error as USBConnectionError {
      #expect(answeringPort == 0)
      #expect(
        error.localizedDescription
          == L(
            "No SSH service answered on the device. Unlock it and check that its jailbreak and SSH service are running."
          ))
    }
    let ports = try String(contentsOf: URL(filePath: command.path + ".ports"), encoding: .utf8)
    #expect(ports == (answeringPort == 2222 ? "22\n2222\n" : "22\n2222\n44\n"))
  }

  @Test func deviceFailureExplainsAuthenticationAndSFTPWithoutLeakingOutput() {
    let auth = StoreSignIn.deviceFailure(
      in: "[fail] mint failed: ssh handshake: unable to authenticate, user fixture-secret")
    #expect(
      auth
        == L(
          "SSH authentication failed. Use the login for the detected SSH service. The bootstrap SSH password can differ from your mobile/sudo password."
        ))
    #expect(!auth.contains("fixture-secret"))
    let sftp = StoreSignIn.deviceFailure(
      in: "[fail] sftp open: subsystem request failed, fixture-secret")
    #expect(
      sftp
        == L(
          "SSH connected, but the device could not start SFTP. Install the OpenSSH SFTP server in your jailbreak’s package manager and try again."
        ))
    #expect(!sftp.contains("fixture-secret"))
  }

  @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["APPDECK_USB_TEST"] == "1"))
  func connectedDeviceSSHServiceLive() async throws {
    let devices = try await USBTools.connected()
    try #require(devices.count == 1)
    let tunnel = USBTunnel()
    defer { tunnel.stop() }
    let port = try USBTunnel.availablePort()
    var service = try await tunnel.start(device: devices[0], port: port)
    #expect([22, 44, 2222].contains(service.devicePort))
    if service.isBootstrapSSH {
      let configured = try await SSHBootstrap.ports(localPort: port)
      service = try await tunnel.start(device: devices[0], port: port, devicePorts: configured)
      #expect(!service.isBootstrapSSH)
    }
    print(
      "USB SSH verified on device port \(service.devicePort); suggested user: \(service.suggestedUser)"
    )
  }

  @Test(arguments: ["APPDECK_PORT=55509", "invalid-output"])
  func bootstrapDiscoversConfiguredOpenSSHWithoutExposingOrRetainingPasswords(reply: String)
    async throws
  {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let command = root.appending(path: "ssh-fixture")
    let script = #"""
      #!/usr/bin/python3
      import os, stat, subprocess, sys
      from pathlib import Path
      assert 'fixture-ssh-password' not in sys.argv
      assert 'fixture-ssh-password' not in os.environ.values()
      assert 'NumberOfPasswordPrompts=1' in sys.argv
      secret = Path(os.environ['APPDECK_SSH_PASSWORD_FILE'])
      assert stat.S_IMODE(secret.stat().st_mode) == 0o600
      password = subprocess.check_output([os.environ['SSH_ASKPASS']], text=True)
      assert password == 'fixture-ssh-password'
      Path(__file__ + '.stage').write_text(str(secret.parent))
      print('REPLY')
      """#.replacingOccurrences(of: "REPLY", with: reply)
    try TestScripts.data(script).write(to: command)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: command.path)
    do {
      let ports = try await SSHBootstrap.ports(
        localPort: 43210, password: "fixture-ssh-password", executable: command)
      #expect(ports == [55509] && reply == "APPDECK_PORT=55509")
    } catch SSHBootstrap.DiscoveryError.configuration {
      #expect(reply == "invalid-output")
    }
    let stage = try String(contentsOf: URL(filePath: command.path + ".stage"), encoding: .utf8)
    #expect(!FileManager.default.fileExists(atPath: stage))
  }

  @Test func discoveredPortsIgnoreBannersMalformedValuesAndDuplicates() {
    #expect(SSHBootstrap.parsePorts("""
      Welcome to a device on port 1234
      APPDECK_PORT=48213
      APPDECK_PORT=22
      APPDECK_PORT=48213
      APPDECK_PORT=0
      APPDECK_PORT=65536
      APPDECK_PORT=-1
      APPDECK_PORT=22;echo bad
      APPDECK_PORT=not-a-port
      """) == [48213, 22])
  }

  @Test func bootstrapResolvesIncludedOpenSSHConfiguration() async throws {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let prefix = root.appending(path: "jb")
    let configDirectory = prefix.appending(path: "etc/ssh")
    let bin = prefix.appending(path: "usr/sbin")
    try FileManager.default.createDirectory(at: configDirectory, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
      at: bin.appending(path: "sshd"), withDestinationURL: URL(filePath: "/usr/sbin/sshd"))
    let key = root.appending(path: "host-key")
    _ = try await Runner().run(
      URL(filePath: "/usr/bin/ssh-keygen"), ["-q", "-t", "ed25519", "-N", "", "-f", key.path])
    try Data("Port 48213\nPort 48214\n".utf8).write(to: configDirectory.appending(path: "ports.conf"))
    try Data("HostKey \(key.path)\nInclude \(configDirectory.path)/*.conf\n".utf8).write(
      to: configDirectory.appending(path: "sshd_config"))
    let command = root.appending(path: "ssh-local-config-fixture")
    // Execute the actual remote query against an isolated rootless tree. sshd -T opens no listener.
    let script = #"""
      #!/usr/bin/python3
      import subprocess, sys
      from pathlib import Path
      prefix = str(Path(__file__).parent / 'jb')
      command = sys.argv[-1].replace('/var/jb', prefix)
      command = command.replace("for prefix in " + prefix + " '';", "for prefix in " + prefix + ";")
      command = command.replace(' /etc/ssh/sshd_config;', ';')
      subprocess.run(['/bin/sh', '-c', command], check=True)
      """#
    try TestScripts.data(script).write(to: command)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: command.path)
    #expect(try await SSHBootstrap.ports(localPort: 43210, executable: command) == [48213, 48214])
  }

  @Test(arguments: ["-oProxyCommand=bad", "root\nother", "root@elsewhere", "", "a b"])
  func rejectsInvalidBootstrapUsers(user: String) {
    #expect(!SSHBootstrap.validUser(user))
    #expect(SSHBootstrap.validUser("root") && SSHBootstrap.validUser("mobile"))
  }
}
