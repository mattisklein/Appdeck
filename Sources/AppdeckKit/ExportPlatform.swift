import Foundation

public enum ExportPlatform: String, CaseIterable, Identifiable, Codable, Sendable {
  case automatic = "Automatic"
  case phone = "iOS"
  case pad = "iPadOS"
  case watch = "watchOS"
  case tv = "tvOS"
  case watchFile = "Standalone Watch IPA"
  public var requiresFile: Bool { self == .tv || self == .watchFile }
  public var platformName: String { self == .watchFile ? "watchOS" : rawValue }
  public var menuTitle: String {
    switch self {
    case .tv: L("tvOS · local IPA")
    case .watchFile: L("watchOS · local IPA")
    case .watch: L("watchOS · companion app")
    default: L(rawValue)
    }
  }
  public var id: Self { self }

  public func verify(archive: URL) async throws {
    guard self != .automatic else { return }
    try await Task.detached {
      let watch = self == .watch
      let pattern = watch ? "Payload/*.app/Watch/*.app/Info.plist" : "Payload/*.app/Info.plist"
      let listing = try Self.zipOutput(archive, "-Z1", pattern)
      let names = String(decoding: listing, as: UTF8.self).split(whereSeparator: \.isNewline).map(
        String.init)
      for name in names {
        let path = name.split(separator: "/", omittingEmptySubsequences: false)
        guard path.count == (watch ? 5 : 3), path[0] == "Payload", path[1].hasSuffix(".app"),
          path.last == "Info.plist", !watch || (path[2] == "Watch" && path[3].hasSuffix(".app"))
        else { continue }
        let literal = name.reduce(into: "") { result, c in
          if "\\*?[]".contains(c) { result.append("\\") }
          result.append(c)
        }
        let data = try Self.zipOutput(archive, "-p", literal)
        guard
          let info = try? PropertyListSerialization.propertyList(from: data, format: nil)
            as? [String: Any]
        else { continue }
        let families = info["UIDeviceFamily"] as? [Int] ?? []
        let platforms = info["CFBundleSupportedPlatforms"] as? [String] ?? []
        let matches: Bool
        switch self {
        case .watch, .watchFile:
          matches = platforms.contains("WatchOS") || (platforms.isEmpty && families.contains(4))
        case .tv:
          matches = platforms.contains("AppleTVOS") || (platforms.isEmpty && families.contains(3))
        case .phone, .pad:
          matches =
            (platforms.isEmpty || platforms.contains("iPhoneOS"))
            && families.contains(self == .phone ? 1 : 2)
        case .automatic: matches = true
        }
        if matches { return }
      }
      throw AppError(
        String(format: L("The package contains no verified %@ app."), self.platformName))
    }.value
    try Task.checkCancellation()
  }

  private static func zipOutput(_ archive: URL, _ operation: String, _ pattern: String) throws
    -> Data
  {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(filePath: "/usr/bin/unzip")
    process.arguments = [operation, archive.path, pattern]
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try process.run()
    defer {
      pipe.fileHandleForReading.closeFile()
      process.waitUntilExit()
    }
    var data = Data()
    while let chunk = try pipe.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty {
      guard data.count + chunk.count <= 4 * 1024 * 1024 else {
        process.terminate()
        throw AppError(L("The metadata file is too large."))
      }
      data.append(chunk)
    }
    process.waitUntilExit()
    // Info-ZIP returns 11 if this package has no matching member.
    guard process.terminationStatus == 0 || process.terminationStatus == 11 else {
      throw AppError(L("The package metadata could not be read."))
    }
    return data
  }
}
