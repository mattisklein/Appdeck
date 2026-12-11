import Darwin
import Foundation

public enum Setup: Equatable, Sendable {
  case accountMissing, credentialMissing, ready
  public static func read(root: URL = AccountProfile.root) -> Self {
    guard let id = AccountProfile.read(root: root, requiringSession: true)?.id else { return .accountMissing }
    let key = root.appending(path: "credentials").appending(path: id + ".bin")
    let info = try? key.resourceValues(forKeys: [
      .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey,
    ])
    return info?.isRegularFile == true && info?.isSymbolicLink != true && info?.fileSize == 16
      ? .ready : .credentialMissing
  }
}

public enum Transfer {
  public static func export(
    id: Int, name: String, directory: URL, country: String = "DE", tool: URL = Tool.installed,
    platform: ExportPlatform = .automatic, source: URL? = nil, version: StoreVersion? = nil,
    expectedBytes: Int64? = nil, jobID: UUID? = nil, runner: Runner,
    progress: @escaping @Sendable (String) -> Void
  ) async throws -> URL {
    guard (!platform.requiresFile || source != nil),
      (source == nil || platform.requiresFile || platform == .automatic),
      version.map({ source == nil && UInt64($0.id).map { $0 > 0 } == true }) ?? true
    else {
      throw AppError(L("Select a matching local IPA first."))
    }
    var localInfo: IPADetails?
    if let source {
      guard source.isFileURL, source.pathExtension.lowercased() == "ipa" else {
        throw AppError(L("Select a matching local IPA first."))
      }
      localInfo = try await IPAInspector.inspect(source)
      try await platform.verify(archive: source)
    }
    let fm = FileManager.default
    try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    try StorageCheck.verify(destination: directory, input: localInfo?.size ?? expectedBytes,
      expanded: localInfo?.expandedSize, cache: source == nil ? AccountProfile.root : nil)
    let work = directory.appending(path: ".appdeck-" + UUID().uuidString)
    try fm.createDirectory(
      at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: work) }
    let output = work.appending(path: "export.ipa")
    if source != nil { progress(L("Decrypting…")) }
    let monitor = TransferSpaceMonitor()
    let log: String
    do {
      log = try await runner.run(
      tool,
      [
        "decrypt", source?.path ?? String(id), "--storefront", country.uppercased(),
        "--no-on-device", "--redact",
        "--output", output.path,
      ] + (platform == .watch ? ["--keep-watch"] : [])
        + (version.map { ["--external-version-id", $0.id] } ?? []),
      environment: exportEnvironment(), terminalOutput: source == nil) { line in
          if source == nil, !monitor.hasSpace(line: line, destination: directory, cache: AccountProfile.root) {
            runner.stop()
          } else { progress(line) }
        }
    } catch {
      if let reason = monitor.error { throw reason }
      throw error
    }
    let failure = log.components(separatedBy: .newlines).last {
      $0.localizedCaseInsensitiveContains("[err]") || $0.localizedCaseInsensitiveContains("[fail]")
    }
    guard failure == nil, fm.fileExists(atPath: output.path) else {
      if log.contains("no Apple account configured") {
        throw AppError(L("Sign in to your App Store account first."))
      }
      if log.contains("no decryption credential") {
        throw AppError(L("The credential for this account is missing."))
      }
      throw AppError(L("No IPA was produced. Check your setup and access to this app."))
    }
    try Task.checkCancellation()
    progress(L("Verifying IPA…"))
    _ = try await Runner().run(URL(filePath: "/usr/bin/unzip"), ["-tq", output.path])
    _ = try await Runner().run(
      URL(filePath: "/usr/bin/unzip"), ["-Z1", output.path, "Payload/*.app/Info.plist"])
    try await platform.verify(archive: output)
    if let version { try await IPAInspector.verifyVersion(in: output, storeID: id, externalID: version.id, version: version.version) }
    let cleanName = (source?.deletingPathExtension().lastPathComponent ?? name).components(
      separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)
    ).joined(separator: "-")
    let stem = String(cleanName.prefix(54)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    let fileName =
      (stem.isEmpty ? "App" : stem) + (source == nil ? "-\(id)" : "")
      + (version.map { "-build-" + $0.id } ?? "")
      + (platform == .automatic ? "" : "-\(platform.platformName)")
    var number = 1
    while true {
      try Task.checkCancellation()
      let suffix = number == 1 ? "" : "-\(number)"
      let target = directory.appending(path: fileName + suffix + ".ipa")
      if let jobID { try TransferJournal.preparing(jobID, output: output, target: target) }
      if renamex_np(output.path, target.path, UInt32(RENAME_EXCL)) == 0 { return target }
      guard errno == EEXIST else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
      number += 1
    }
  }
  static func exportEnvironment() -> [String: String] {
    let fm = FileManager.default
    return ["HOME": fm.homeDirectoryForCurrentUser.path,
      "TMPDIR": fm.temporaryDirectory.path,
      "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin",
      "LANG": "en_US.UTF-8", "NO_COLOR": "1", "TERM": "xterm-256color"]
  }

}
