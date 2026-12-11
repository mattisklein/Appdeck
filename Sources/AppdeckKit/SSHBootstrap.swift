import Foundation

/// Reads the existing SSH configuration through palera1n's local bootstrap service.
/// It installs nothing and never changes the device's SSH settings or passwords.
public enum SSHBootstrap {
  public enum DiscoveryError: LocalizedError, Sendable {
    case authentication, configuration, connection
    public var errorDescription: String? {
      switch self {
      case .authentication: L("The bootstrap SSH login was not accepted. Enter its user and password to detect OpenSSH automatically.")
      case .configuration: L("No OpenSSH port could be read from the device. Check that OpenSSH is installed, or enter its port.")
      case .connection: L("The device’s SSH configuration could not be read. Check the connection or enter the OpenSSH port.")
      }
    }
  }

  public static func validUser(_ user: String) -> Bool {
    user.wholeMatch(of: /[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,31}/) != nil
  }

  public static func ports(
    localPort: Int, user: String = "root", password: String = "alpine",
    executable: URL = URL(filePath: "/usr/bin/ssh")
  ) async throws -> [Int] {
    guard (1024...65535).contains(localPort),
      validUser(user), !password.isEmpty,
      !password.contains(where: { $0.isNewline || $0 == "\0" })
    else { throw DiscoveryError.authentication }
    let fm = FileManager.default
    let folder = fm.temporaryDirectory.appending(path: "Appdeck-SSH-" + UUID().uuidString)
    try fm.createDirectory(
      at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: folder) }
    let secret = folder.appending(path: "password")
    let askpass = folder.appending(path: "askpass")
    guard
      fm.createFile(
        atPath: secret.path, contents: Data(password.utf8), attributes: [.posixPermissions: 0o600]),
      fm.createFile(
        atPath: askpass.path,
        contents: Data("#!/bin/sh\nexec /bin/cat \"$APPDECK_SSH_PASSWORD_FILE\"\n".utf8),
        attributes: [.posixPermissions: 0o700])
    else { throw AppError(L("Could not check the device’s SSH configuration.")) }
    var environment = USBTools.environment
    environment["SSH_ASKPASS"] = askpass.path
    environment["SSH_ASKPASS_REQUIRE"] = "force"
    environment["APPDECK_SSH_PASSWORD_FILE"] = secret.path
    environment["DISPLAY"] = "Appdeck"
    // Let OpenSSH resolve Include and multiple Port entries; use plain files for older builds.
    // Print only marked port values, never the rest of the device configuration.
    let command = """
      emit_ports() {
        while read -r keyword value remainder; do
          case "$keyword:$value" in
            [Pp][Oo][Rr][Tt]:[0-9]*) printf 'APPDECK_PORT=%s\\n' "$value" ;;
          esac
        done
      }
      for prefix in /var/jb ''; do
        daemon="$prefix/usr/sbin/sshd"
        config="$prefix/etc/ssh/sshd_config"
        if test -x "$daemon" && test -r "$config"; then
          "$daemon" -T -f "$config" 2>/dev/null | emit_ports
        fi
      done
      for config in /var/jb/etc/ssh/sshd_config /etc/ssh/sshd_config; do
        if test -r "$config"; then
          emit_ports < "$config"
        fi
      done
      exit 0
      """
    do {
      let output = try await Runner().run(
        executable,
        [
          "-T", "-F", "/dev/null", "-p", String(localPort), "-o", "ConnectTimeout=3",
          "-o", "LogLevel=ERROR",
          "-o", "NumberOfPasswordPrompts=1", "-o", "PreferredAuthentications=password",
          "-o", "PubkeyAuthentication=no", "-o", "StrictHostKeyChecking=accept-new",
          "-o", "UserKnownHostsFile=" + folder.appending(path: "known_hosts").path,
          user + "@127.0.0.1", command,
        ], environment: environment)
      try Task.checkCancellation()
      let ports = parsePorts(output)
      guard !ports.isEmpty else { throw DiscoveryError.configuration }
      return ports
    } catch is CancellationError { throw CancellationError() }
    catch let error as DiscoveryError { throw error }
    catch {
      let text = error.localizedDescription.lowercased()
      if text.contains("permission denied") || text.contains("authentication failed") {
        throw DiscoveryError.authentication
      }
      throw DiscoveryError.connection
    }
  }

  static func parsePorts(_ output: String) -> [Int] {
    var seen = Set<Int>()
    return Array(output.split(whereSeparator: \.isNewline).compactMap { line -> Int? in
      let row = line.trimmingCharacters(in: .whitespacesAndNewlines)
      guard row.hasPrefix("APPDECK_PORT=") else { return nil }
      let value = row.dropFirst("APPDECK_PORT=".count)
      guard !value.isEmpty, value.utf8.allSatisfy({ (48...57).contains($0) }),
        let port = Int(value), (1...65535).contains(port), seen.insert(port).inserted else { return nil }
      return port
    }.prefix(16))
  }
}
