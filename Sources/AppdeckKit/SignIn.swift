import Darwin
import Foundation

/// A prompt adapter for upstream sign-in and device bootstrap. Only typed events leave this class.
@MainActor public final class StoreSignIn {
  public enum Event: Equatable, Sendable {
    case email, password, code, working, complete
    case device(DevicePrompt)
    case minting, ready
    case failed(String)
  }
  public enum DevicePrompt: Equatable, Sendable {
    case identifier, user, password, keyPath, keyPassphrase, sudoPassword
    public var allowsEmpty: Bool { self == .keyPassphrase || self == .sudoPassword }
  }
  private var child: Process?
  private var writer: FileHandle?
  private var reader: FileHandle?
  private var stage: URL?
  private var pending = Data()
  private var expected: Event?
  private var onEvent: ((Event) -> Void)?
  private var timeout: Task<Void, Never>?
  private var generation = UUID()
  private let destination: URL
  private var devicePort: Int?
  public private(set) var isDeviceSetup = false
  public var isActive: Bool { child != nil }

  private let profileDirectory: URL?
  public init(destination: URL = AccountProfile.root, profileDirectory: URL? = nil) {
    self.destination = destination
    self.profileDirectory = profileDirectory
    if destination == AccountProfile.root { Self.removeAbandonedStaging() }
  }

  private static func removeAbandonedStaging() {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory
    let cutoff = Date().addingTimeInterval(-86_400)
    guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
    for url in items where url.lastPathComponent.hasPrefix("Appdeck-SignIn-") {
      let suffix = String(url.lastPathComponent.dropFirst("Appdeck-SignIn-".count))
      guard UUID(uuidString: suffix) != nil,
        let info = try? fm.attributesOfItem(atPath: url.path),
        info[.type] as? FileAttributeType == .typeDirectory,
        (info[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
        (info[.posixPermissions] as? NSNumber)?.intValue == 0o700,
        let changed = info[.modificationDate] as? Date, changed < cutoff else { continue }
      try? fm.removeItem(at: url)
    }
  }
  public func begin(
    tool: URL = Tool.installed, devicePort: Int? = nil, onEvent: @escaping (Event) -> Void
  ) throws {
    cancel()
    let fm = FileManager.default
    let folder = fm.temporaryDirectory.appending(path: "Appdeck-SignIn-" + UUID().uuidString)
    try fm.createDirectory(
      at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    do {
      if let devicePort {
        guard (1024...65535).contains(devicePort) else {
          throw AppError(L("Could not open the USB SSH tunnel."))
        }
        // A pipe makes upstream Select choose its first option. Seed USB explicitly instead.
        let prior = (try? Data(contentsOf: destination.appending(path: "config.json")))
          .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        var device = prior?["device"] as? [String: Any] ?? [:]
        device["usb"] = true
        device["port"] = devicePort
        device.removeValue(forKey: "host")
        device.removeValue(forKey: "udid")  // Always resolve the currently attached device.
        device.removeValue(forKey: "user")  // The reachable SSH service may use a different login.
        if var auth = device["auth"] as? [String: Any] {
          auth.removeValue(forKey: "password")
          auth.removeValue(forKey: "keyPassphrase")
          device["auth"] = auth
        }
        var config: [String: Any] = ["version": 2, "device": device]
        if let email = AccountProfile.read(root: destination)?.email, !email.isEmpty {
          config["apple"] = ["email": email]
        }
        let bytes = try JSONSerialization.data(withJSONObject: config)
        let file = folder.appending(path: "config.json")
        guard
          fm.createFile(atPath: file.path, contents: bytes, attributes: [.posixPermissions: 0o600])
        else { throw AppError(L("Could not save the account on this Mac.")) }
      }
    } catch {
      try? fm.removeItem(at: folder)
      throw error
    }
    self.devicePort = devicePort
    let proc = Process()
    let input = Pipe()
    let output = Pipe()
    proc.executableURL = tool
    proc.arguments = ["--root-dir", folder.path, "--redact", "bootstrap"]
    proc.environment = USBTools.environment
    proc.standardInput = input
    proc.standardOutput = output
    proc.standardError = output
    self.onEvent = onEvent
    stage = folder
    child = proc
    writer = input.fileHandleForWriting
    reader = output.fileHandleForReading
    let run = generation
    do { try proc.run() } catch {
      cancel()
      throw error
    }
    // One reader preserves ordering, including a prompt split across pipe writes.
    let handle = output.fileHandleForReading
    Task.detached { [weak self] in
      while true {
        // Waiting for CLI input must not occupy Swift's cooperative thread pool.
        // Several interactive sessions can otherwise prevent their own answers from running.
        let bytes = await withCheckedContinuation { continuation in
          DispatchQueue.global(qos: .utility).async {
            continuation.resume(returning: handle.availableData)
          }
        }
        if bytes.isEmpty { break }
        await self?.receive(bytes, run: run)
      }
      await self?.ended(run: run)
    }
    armTimeout()
  }

  private func receive(_ data: Data, run: UUID) {
    guard run == generation else { return }
    pending.append(data)
    if pending.count > 16_384 { pending.removeFirst(pending.count - 16_384) }
    let output = String(decoding: pending, as: UTF8.self)
    let text = output.lowercased()
    if !isDeviceSetup, text.contains("step 2/3"), let stage,
      AccountProfile.read(root: stage) != nil
    {
      let callback = onEvent
      do {
        try adoptAccount(from: stage)
        if let name = Self.accountName(in: output), let account = AccountProfile.read(root: stage) {
          try? AccountIdentity.remember(storeName: name, for: account, base: profileDirectory)
        }
        if devicePort != nil {
          isDeviceSetup = true
          armTimeout()
          callback?(.complete)
          // The device prompt can share the same pipe write as the account summary.
          receiveDevicePrompt(text)
          return
        }
        cancel()
        callback?(.complete)
      } catch {
        cancel()
        callback?(.failed(error.localizedDescription))
      }
      return
    }
    if isDeviceSetup {
      receiveDevicePrompt(text)
      return
    }
    if text.contains("login failed") || text.contains("[err]") || text.contains("[fail]") {
      fail(L("Sign-in failed. Check your details and try again."))
      return
    }
    let event: Event
    if text.contains("apple sent a 6-digit code") {
      event = .code
    } else if text.contains("apple id password:") {
      event = .password
    } else if text.contains("apple id email:") {
      event = .email
    } else {
      return
    }
    pending.removeAll()
    expected = event
    armTimeout()
    onEvent?(event)
  }

  private func receiveDevicePrompt(_ text: String) {
    let prompt: DevicePrompt
    if text.contains("device udid (leave empty if only one is connected):") {
      prompt = .identifier
    } else if text.contains("device ssh user (root, or one that can sudo) [mobile]:") {
      prompt = .user
    } else if text.contains("device ssh password:") {
      prompt = .password
    } else if text.contains("ssh private key path [~/.ssh/id_ed25519]:") {
      prompt = .keyPath
    } else if text.contains("key passphrase (leave empty if unencrypted):") {
      prompt = .keyPassphrase
    } else if text.contains("sudo password"), text.contains(":") {
      prompt = .sudoPassword
    } else {
      if text.contains("minting credential"), expected == nil {
        pending.removeAll()
        armTimeout()
        onEvent?(.minting)
      }
      return
    }
    pending.removeAll()
    expected = .device(prompt)
    armTimeout()
    onEvent?(.device(prompt))
  }

  // The upstream sign-in prints these three fields together after Apple authenticates the account.
  static func accountName(in output: String) -> String? {
    let rows = output.split(whereSeparator: \.isNewline).map {
      $0.trimmingCharacters(in: .whitespaces)
    }
    guard let index = rows.lastIndex(where: { $0.hasPrefix("Apple ID:") }),
      index + 2 < rows.count, rows[index + 1].hasPrefix("Name:"),
      rows[index + 2].hasPrefix("Storefront:")
    else { return nil }
    let name = rows[index + 1].dropFirst("Name:".count).trimmingCharacters(in: .whitespaces)
    guard !name.isEmpty, name.count <= 256, !name.contains("\u{FFFD}"),
      name.rangeOfCharacter(from: .controlCharacters) == nil
    else { return nil }
    return name
  }

  public func send(_ value: String) throws {
    let allowsEmpty: Bool
    if case .device(let prompt) = expected {
      allowsEmpty = prompt.allowsEmpty
    } else {
      allowsEmpty = false
    }
    guard expected != nil, let writer, allowsEmpty || !value.isEmpty,
      !value.contains(where: { $0.isNewline || $0 == "\0" })
    else { throw AppError(L("Enter a valid response.")) }
    expected = nil
    pending.removeAll()
    onEvent?(.working)
    armTimeout()
    try writer.write(contentsOf: Data((value + "\n").utf8))
  }
  private func ended(run: UUID) {
    guard run == generation else { return }
    if isDeviceSetup, let stage, Setup.read(root: stage) == .ready {
      let callback = onEvent
      do {
        guard let account = AccountProfile.read(root: stage),
          account.id == AccountProfile.read(root: destination)?.id
        else { throw AppError(L("The account or key does not match the current setup.")) }
        try adoptAccount(from: stage)
        try account.importCredential(stage, root: destination)
        let arcade = stage.appending(path: "credentials/" + account.id + ".arcade.bin")
        if FileManager.default.fileExists(atPath: arcade.path) {
          // Arcade is optional upstream; a missing or unusable Arcade key must not block regular apps.
          try? account.importCredential(stage, root: destination, arcade: true)
        }
        guard Setup.read(root: destination) == .ready else {
          throw AppError(L("Could not import the credential."))
        }
        cancel()
        callback?(.ready)
      } catch {
        cancel()
        callback?(.failed(error.localizedDescription))
      }
      return
    }
    if isDeviceSetup {
      fail(Self.deviceFailure(in: String(decoding: pending, as: UTF8.self)))
      return
    }
    fail(L("The sign-in session ended before the account was saved."))
  }

  nonisolated static func deviceFailure(in output: String) -> String {
    let text = output.lowercased()
    // Report known failure classes, never raw device output or credentials.
    if text.contains("unable to authenticate") || text.contains("no supported methods remain") {
      return L(
        "SSH authentication failed. Use the login for the detected SSH service. The bootstrap SSH password can differ from your mobile/sudo password."
      )
    }
    if text.contains("sftp open") || text.contains("subsystem request failed") {
      return L(
        "SSH connected, but the device could not start SFTP. Install the OpenSSH SFTP server in your jailbreak’s package manager and try again."
      )
    }
    return L(
      "Device setup failed. Check that the device is unlocked, its SSH service is running, the SSH login is correct, and an app from this Apple Account is installed."
    )
  }
  private func fail(_ message: String) {
    let callback = onEvent
    cancel()
    callback?(.failed(message))
  }
  private func armTimeout() {
    timeout?.cancel()
    timeout = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(600)) } catch { return }
      guard let self else { return }
      self.fail(
        L(
          self.isDeviceSetup
            ? "Device setup timed out. Reconnect your device and try again."
            : "Sign-in timed out. Start a new session."))
    }
  }

  public func cancel() {
    generation = UUID()
    timeout?.cancel()
    timeout = nil
    let proc = child
    let cleanup = stage
    child = nil
    stage = nil
    expected = nil
    devicePort = nil
    isDeviceSetup = false
    onEvent = nil
    pending.removeAll()
    if let proc, proc.isRunning { proc.terminate() }
    try? writer?.close()
    writer = nil
    reader = nil
    // Remove transient authentication data after the CLI has closed its files.
    if let cleanup {
      try? FileManager.default.removeItem(at: cleanup)
      Task.detached {
        proc?.waitUntilExit()
        try? FileManager.default.removeItem(at: cleanup)
      }
    }
  }

  private func adoptAccount(from source: URL) throws {
    let fm = FileManager.default
    let file = destination.appending(path: "config.json")
    guard
      var config = try JSONSerialization.jsonObject(
        with: Data(contentsOf: source.appending(path: "config.json"))) as? [String: Any],
      var apple = config["apple"] as? [String: Any],
      !(apple["passwordToken"] as? String ?? "").isEmpty
    else { throw AppError(L("The account session is incomplete.")) }
    if apple.removeValue(forKey: "password") != nil {
      config["apple"] = apple
      try privateWrite(JSONSerialization.data(withJSONObject: config), to: source.appending(path: "config.json"))
    }
    let signedIn = AccountProfile.read(root: source)
    if let prior = AccountProfile.read(root: destination), prior.id != signedIn?.id {
      throw AppError(L("This Mac is configured for another Apple Account."))
    }
    try fm.createDirectory(
      at: destination, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    var merged: [String: Any] = ["version": 2]
    if fm.fileExists(atPath: file.path) {
      guard
        let prior = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
      else { throw AppError(L("The existing configuration could not be read.")) }
      merged = prior
    }
    merged["apple"] = apple
    if isDeviceSetup, var device = config["device"] as? [String: Any] {
      // The tunnel's random local port is only valid for this run. Do not retain device secrets.
      device["port"] = 2222
      if var auth = device["auth"] as? [String: Any] {
        auth.removeValue(forKey: "password")
        auth.removeValue(forKey: "keyPassphrase")
        device["auth"] = auth
      }
      merged["device"] = device
    }
    // Copy only the session files that belong to the Store client.
    for url in try fm.contentsOfDirectory(
      at: source, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
    {
      let name = url.lastPathComponent
      guard name == "cookies" || name.lowercased().contains("anisette") else { continue }
      let flags = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
      guard flags.isRegularFile == true, flags.isSymbolicLink != true else { continue }
      try privateWrite(Data(contentsOf: url), to: destination.appending(path: name))
    }
    try privateWrite(JSONSerialization.data(withJSONObject: merged), to: file)
  }

  private func privateWrite(_ bytes: Data, to url: URL) throws {
    let work = url.deletingLastPathComponent().appending(path: ".appdeck-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: work) }
    guard
      FileManager.default.createFile(
        atPath: work.path, contents: bytes, attributes: [.posixPermissions: 0o600]),
      rename(work.path, url.path) == 0
    else { throw AppError(L("Could not save the account on this Mac.")) }
  }
}
