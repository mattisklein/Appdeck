import CryptoKit
import Darwin
import Foundation

public struct Release: Decodable, Sendable {
  public struct Asset: Decodable, Sendable {
    public let name: String
    public let browser_download_url: URL
    public let size: Int
    public let digest: String?
  }
  public let tag_name: String
  public let draft: Bool
  public let prerelease: Bool
  public let assets: [Asset]
}

public enum Tool {
  public static var installed: URL {
    let fm = FileManager.default
    let brew = URL(filePath: "/opt/homebrew/bin/ipadecrypt")
    let standard = URL(filePath: "/usr/local/bin/ipadecrypt")
    if fm.isExecutableFile(atPath: brew.path) { return brew }
    if fm.isExecutableFile(atPath: standard.path) { return standard }
    return fm.isWritableFile(atPath: brew.deletingLastPathComponent().path) ? brew : standard
  }
  public static let documentation = URL(
    string: "https://github.com/londek/ipadecrypt#first-time-setup")!
  public static func latest() async throws -> Release {
    let endpoint = URL(string: "https://api.github.com/repos/londek/ipadecrypt/releases/latest")!
    let release = try JSONDecoder().decode(Release.self, from: await Catalog.fetch(endpoint))
    _ = try asset(release)
    return release
  }

  public static func asset(_ release: Release) throws -> Release.Asset {
    let tag = release.tag_name
    guard !release.draft, !release.prerelease, tag.wholeMatch(of: /v[0-9]+\.[0-9]+\.[0-9]+/) != nil
    else {
      throw AppError(L("No stable release was found."))
    }
    #if arch(arm64)
      let arch = "arm64"
    #else
      let arch = "amd64"
    #endif
    let name = "ipadecrypt_\(tag.dropFirst())_darwin_\(arch)"
    let official = "https://github.com/londek/ipadecrypt/releases/download/\(tag)/\(name)"
    guard
      let file = release.assets.first(where: {
        $0.name == name && $0.browser_download_url.absoluteString == official
      }),
      (1...150_000_000).contains(file.size),
      file.digest?.wholeMatch(of: /sha256:[0-9a-f]{64}/) != nil
    else {
      throw AppError(L("No verified macOS release is available."))
    }
    return file
  }

  public static func version(at executable: URL = installed) async throws -> String {
    let answer = try await Runner().run(executable, ["--version"])
    let parts = answer.split(whereSeparator: \.isWhitespace)
    guard parts.count == 3, parts[0] == "ipadecrypt", parts[1] == "version", parts[2].first == "v"
    else {
      throw AppError(L("The installed tool reported an unknown version."))
    }
    return String(parts[2])
  }

  public static func install(_ release: Release, to target: URL = installed) async throws {
    let file = try asset(release)
    let parent = target.deletingLastPathComponent()
    let privileged =
      target.path == "/usr/local/bin/ipadecrypt"
      && !FileManager.default.isWritableFile(atPath: parent.path)
    let temporary = (privileged ? FileManager.default.temporaryDirectory : parent).appending(
      path: ".appdeck-" + UUID().uuidString)
    let fm = FileManager.default
    try fm.createDirectory(
      at: temporary, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: temporary) }
    let (data, status) = try await PublicHTTP.read(URLRequest(url: file.browser_download_url),
      endpoint: .release, limit: file.size)
    guard status == 200 else { throw AppError(L("The tool download failed.")) }
    let staged = temporary.appending(path: "ipadecrypt")
    try data.write(to: staged, options: .withoutOverwriting)
    let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    guard data.count == file.size, file.digest == "sha256:" + hash else {
      throw AppError(L("The download failed SHA-256 verification."))
    }
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: staged.path)
    guard try await version(at: staged) == release.tag_name else {
      throw AppError(L("The downloaded version did not match the release."))
    }
    try Task.checkCancellation()
    if privileged {
      try await installWithAuthorization(staged: staged, hash: hash)
      return
    }
    guard rename(staged.path, target.path) == 0 else {
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
  }
  private static func installWithAuthorization(staged: URL, hash: String) async throws {
    // The authorized operation only copies to a fixed system destination. Verify the root-owned copy before replacement.
    let script = #"""
      on run argv
          set sourceFile to quoted form of (item 1 of argv)
          set expected to quoted form of (item 2 of argv)
          set cmd to "set -eu; /bin/mkdir -p /usr/local/bin; d=$(/usr/bin/mktemp -d /usr/local/bin/.appdeck.XXXXXXXX); trap '/bin/rm -rf \"$d\"' EXIT; /usr/bin/install -m 755 " & sourceFile & " \"$d/ipadecrypt\"; got=$(/usr/bin/shasum -a 256 \"$d/ipadecrypt\"); test \"${got%% *}\" = " & expected & "; /bin/mv -f \"$d/ipadecrypt\" /usr/local/bin/ipadecrypt"
          do shell script cmd with administrator privileges
      end run
      """#
    _ = try await Runner().run(
      URL(filePath: "/usr/bin/osascript"), ["-e", script, staged.path, hash])
  }

}

// One process per operation. Cancellation is safe before and during launch.
public final class Runner: @unchecked Sendable {
  private let lock = NSLock()
  private var child: Process?
  private var stopped = false

  public init() {}
  public func stop() {
    lock.withLock {
      stopped = true
      if let child, child.isRunning { child.terminate() }
    }
  }

  public func run(
    _ exe: URL, _ args: [String], environment: [String: String]? = nil, terminalOutput: Bool = false,
    onLine: @escaping @Sendable (String) -> Void = { _ in }
  ) async throws -> String {
    try await withTaskCancellationHandler {
      try await Task.detached {
        let task = Process()
        let pipe = Pipe()
        var reader = pipe.fileHandleForReading
        var writer = pipe.fileHandleForWriting
        if terminalOutput {
          var master: Int32 = -1
          var slave: Int32 = -1
          var size = winsize(ws_row: 24, ws_col: 240, ws_xpixel: 0, ws_ypixel: 0)
          guard openpty(&master, &slave, nil, nil, &size) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
          }
          reader = FileHandle(fileDescriptor: master, closeOnDealloc: true)
          writer = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
        }
        defer { try? reader.close(); try? writer.close() }
        task.executableURL = exe
        task.arguments = args
        task.environment = environment
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = writer
        task.standardError = writer
        try self.lock.withLock {
          if self.stopped { throw CancellationError() }
          try task.run()
          self.child = task
        }
        defer { self.lock.withLock { self.child = nil } }
        try? writer.close()
        var buffer = [UInt8](repeating: 0, count: 8192)
        var tail = Data()
        var pending = Data()
        while true {
          let count = read(reader.fileDescriptor, &buffer, buffer.count)
          if count < 0 && errno == EINTR { continue }
          guard count > 0 else { break }
          let bytes = Data(buffer[0..<count])
          tail.append(bytes)
          if tail.count > 16_384 { tail.removeFirst(tail.count - 16_384) }
          pending.append(bytes)
          if let split = pending.lastIndex(where: { $0 == 10 || $0 == 13 }) {
            let lines = String(decoding: pending[...split], as: UTF8.self).split(
              whereSeparator: \.isNewline)
            for line in lines { onLine(String(line.suffix(512))) }
            pending.removeSubrange(...split)
          } else if pending.count > 4096 {
            pending.removeAll()
          }
        }
        task.waitUntilExit()
        let output = String(decoding: tail, as: UTF8.self)
        if self.lock.withLock({ self.stopped }) { throw CancellationError() }
        guard task.terminationStatus == 0 else {
          if output.localizedCaseInsensitiveContains("permission denied") { throw POSIXError(.EACCES) }
          if output.localizedCaseInsensitiveContains("no space left on device") { throw POSIXError(.ENOSPC) }
          throw AppError(String(format: L("Process exited (%d)."), task.terminationStatus))
        }
        return output
      }.value
    } onCancel: {
      self.stop()
    }
  }
}
