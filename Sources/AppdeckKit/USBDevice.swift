import Darwin
import Foundation

public struct USBDevice: Identifiable, Equatable, Sendable {
  public let id: String
  public let name: String
  public init(id: String, name: String) {
    self.id = id
    self.name = name
  }
}

public struct USBSSHService: Equatable, Sendable {
  public let devicePort: Int
  public let isBootstrapSSH: Bool
  public var suggestedUser: String { isBootstrapSSH ? "root" : "mobile" }
}

public enum USBConnectionError: LocalizedError {
  case sshUnavailable
  public var errorDescription: String? {
    L("No SSH service answered on the device. Unlock it and check that its jailbreak and SSH service are running.")
  }
}

public enum USBTools {
  // Finder-launched apps do not inherit Homebrew's PATH.
  public static var environment: [String: String] {
    var values = ProcessInfo.processInfo.environment
    values["PATH"] =
      "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:"
      + (values["PATH"] ?? "")
    values["HOMEBREW_NO_AUTO_UPDATE"] = "1"
    values["NONINTERACTIVE"] = "1"
    return values
  }

  public static func executable(_ name: String) -> URL? {
    for folder in (environment["PATH"] ?? "").split(separator: ":") {
      let file = URL(filePath: String(folder)).appending(path: name)
      if FileManager.default.isExecutableFile(atPath: file.path) { return file }
    }
    return nil
  }

  public static var installed: Bool {
    executable("idevice_id") != nil && executable("iproxy") != nil
  }

  public static func install() async throws {
    guard !installed else { return }
    guard let brew = executable("brew") else {
      throw AppError(L("Automatic USB setup needs Homebrew. Install Homebrew, then try again."))
    }
    do {
      _ = try await Runner().run(brew, ["install", "libimobiledevice"], environment: environment)
      guard installed else { throw AppError(L("USB tools could not be installed. Try again.")) }
    } catch is CancellationError { throw CancellationError() } catch {
      throw AppError(L("USB tools could not be installed. Try again."))
    }
  }

  public static func connected() async throws -> [USBDevice] {
    guard let command = executable("idevice_id") else {
      throw AppError(L("USB tools could not be found."))
    }
    let output = try await Runner().run(command, ["--list"], environment: environment)
    let ids = identifiers(in: output)
    var devices = [USBDevice]()
    for (index, id) in ids.enumerated() {
      try Task.checkCancellation()
      let label = try? await Runner().run(command, [id], environment: environment)
      let name = label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      devices.append(
        USBDevice(
          id: id,
          name: name.isEmpty || name.contains("\n") || name.count > 128
            ? String(format: L("iPhone or iPad %d"), index + 1) : name))
    }
    return devices
  }

  static func identifiers(in text: String) -> [String] {
    var seen = Set<String>()
    return text.split(whereSeparator: \.isNewline).compactMap {
      let id = $0.trimmingCharacters(in: .whitespacesAndNewlines)
      // libusbmuxd knows the actual UDID, including the separator on newer devices.
      guard id.wholeMatch(of: /(?:[0-9a-fA-F]{40}|[0-9a-fA-F]{8}-[0-9a-fA-F]{16})/) != nil,
        seen.insert(id).inserted
      else { return nil }
      return id
    }
  }
}

/// Appdeck owns the tunnel, so cancelling bootstrap never leaves iproxy running.
@MainActor public final class USBTunnel {
  private var child: Process?
  private var lastExit: Task<Void, Never>?
  public init() {}

  public static func availablePort() throws -> Int {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { throw AppError(L("Could not open the USB SSH tunnel.")) }
    defer { close(fd) }
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    let bound = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    var size = socklen_t(MemoryLayout<sockaddr_in>.size)
    let read = withUnsafeMutablePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &size) }
    }
    guard bound == 0, read == 0 else { throw AppError(L("Could not open the USB SSH tunnel.")) }
    return Int(UInt16(bigEndian: address.sin_port))
  }

  @discardableResult
  public func start(
    device: USBDevice, port: Int, devicePorts: [Int] = [22, 2222, 44],
    executable: URL? = USBTools.executable("iproxy")
  )
    async throws -> USBSSHService
  {
    try Task.checkCancellation()
    if let previous = terminateChild() {
      lastExit = Task.detached { await BlockingIO.run { previous.waitUntilExit() } }
    }
    await lastExit?.value
    try Task.checkCancellation()
    guard let executable, USBTools.identifiers(in: device.id) == [device.id],
      !devicePorts.isEmpty, devicePorts.allSatisfy({ (1...65535).contains($0) }),
      (1024...65535).contains(port), !Self.listening(port: port)
    else { throw AppError(L("Could not open the USB SSH tunnel.")) }
    // iproxy listens even when the device rejects its destination port. Verify SSH itself.
    for devicePort in devicePorts {
      try Task.checkCancellation()
      let process = Process()
      process.executableURL = executable
      process.arguments = [
        "--source", "127.0.0.1", "--local", "--udid", device.id, "\(port):\(devicePort)",
      ]
      process.environment = USBTools.environment
      process.standardInput = FileHandle.nullDevice
      process.standardOutput = FileHandle.nullDevice
      process.standardError = FileHandle.nullDevice
      try process.run()
      child = process
      do {
        var opened = false
        for _ in 0..<40 {
          try Task.checkCancellation()
          guard child === process, process.isRunning else {
            throw AppError(L("Could not open the USB SSH tunnel."))
          }
          if Self.listening(port: port) {
            opened = true
            break
          }
          try await Task.sleep(for: .milliseconds(100))
        }
        guard opened else { throw AppError(L("Could not open the USB SSH tunnel.")) }
        let service = await BlockingIO.run {
          Self.service(localPort: port, devicePort: devicePort)
        }
        try Task.checkCancellation()
        guard child === process else { throw CancellationError() }
        guard process.isRunning else { throw AppError(L("Could not open the USB SSH tunnel.")) }
        if let service { return service }
        child = nil
        process.terminate()
        // Wait for this listener to release the port before trying the next device port.
        lastExit = Task.detached { await BlockingIO.run { process.waitUntilExit() } }
        await lastExit?.value
      } catch {
        if child === process { stop() }
        throw error
      }
    }
    throw USBConnectionError.sshUnavailable
  }

  public func stop() {
    guard let process = terminateChild() else { return }
    lastExit = Task.detached { await BlockingIO.run { process.waitUntilExit() } }
  }

  private func terminateChild() -> Process? {
    guard let process = child else { return nil }
    child = nil
    if process.isRunning { process.terminate() }
    return process
  }

  private static func listening(port: Int) -> Bool {
    guard let fd = connection(port: port) else { return false }
    close(fd)
    return true
  }

  private nonisolated static func service(localPort: Int, devicePort: Int) -> USBSSHService? {
    guard let fd = connection(port: localPort) else { return nil }
    defer { close(fd) }
    var timeout = timeval(tv_sec: 2, tv_usec: 0)
    guard
      setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0
    else { return nil }
    var bytes = [UInt8]()
    var buffer = [UInt8](repeating: 0, count: 256)
    while bytes.count < 512 {
      let count = recv(fd, &buffer, 256, 0)
      guard count > 0 else { return nil }
      bytes.append(contentsOf: buffer.prefix(count))
      guard let end = bytes.firstIndex(of: 10) else { continue }
      let greeting = String(decoding: bytes[..<end], as: UTF8.self)
      guard greeting.hasPrefix("SSH-2.0-") || greeting.hasPrefix("SSH-1.99-") else { return nil }
      return USBSSHService(
        devicePort: devicePort,
        isBootstrapSSH: devicePort == 44 && greeting.lowercased().contains("dropbear"))
    }
    return nil
  }

  private nonisolated static func connection(port: Int) -> Int32? {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = UInt16(port).bigEndian
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    let connected = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
      }
    }
    guard connected else {
      close(fd)
      return nil
    }
    return fd
  }
}
