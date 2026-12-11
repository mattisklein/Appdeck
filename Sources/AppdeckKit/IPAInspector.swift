import Foundation
import ZIPFoundation

public struct IPADetails: Codable, Sendable {
  public let name: String
  public let artist: String?
  public let bundleID: String?
  public let version: String?
  public let build: String?
  public let minimumOS: String?
  public let platforms: [String]
  public let extensions: [String]
  public let icon: Data?
  public let size: Int64
  public let expandedSize: Int64
  public let storeID: String?
  public let externalID: String?
}

private final class InspectionBundle: NSObject {}

public enum IPAInspector {
  public static func inspect(_ url: URL) async throws -> IPADetails {
    guard url.isFileURL else { throw AppError(L("Choose an IPA file.")) }
    let fm = FileManager.default
    let bundle = Bundle.main
    var candidates = [bundle.executableURL?.deletingLastPathComponent()].compactMap { $0 }
    if bundle.bundleURL.pathExtension != "app" {
      let loaded = [Bundle(for: InspectionBundle.self)] + Bundle.allBundles
      candidates += loaded.filter { $0.bundleURL.pathExtension == "xctest" }.map {
        $0.bundleURL.deletingLastPathComponent()
      }
    }
    guard
      let helper = candidates.map({ $0.appending(path: "AppdeckInspector") })
        .first(where: { fm.isExecutableFile(atPath: $0.path) })
    else { throw AppError(L("Preview unavailable")) }
    let folder = fm.temporaryDirectory.appending(path: "Appdeck-Inspection-" + UUID().uuidString)
    try fm.createDirectory(
      at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: folder) }
    let result = folder.appending(path: "result.json")
    do {
      _ = try await Runner().run(helper, [url.path, result.path])
      let size = try result.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
      guard (1...1_048_576).contains(size) else { throw AppError(L("Invalid IPA contents.")) }
      return try JSONDecoder().decode(IPADetails.self, from: Data(contentsOf: result))
    } catch is CancellationError { throw CancellationError() } catch {
      throw AppError(L("Invalid IPA contents."))
    }
  }

  /// Called only by the separately signed, resource-limited inspection process.
  public static func readForHelper(_ url: URL) throws -> IPADetails {
    let attributes = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
    guard attributes.isRegularFile == true, let size = attributes.fileSize else {
      throw AppError(L("Choose an IPA file."))
    }
    let archive = try Archive(url: url, accessMode: .read)
    var main: Entry?
    var storeMetadata: Entry?
    var plugins = [String]()
    var icons = [String: Entry]()
    var storeArt = [String: Entry]()
    var expanded: Int64 = 0
    for (index, entry) in archive.enumerated() {
      let path = entry.path
      let parts = path.split(separator: "/")
      guard index < 250_000, path.utf8.count <= 4096, !path.hasPrefix("/"), !parts.contains(".."),
        !path.contains("\\"), path.rangeOfCharacter(from: .controlCharacters) == nil,
        entry.uncompressedSize <= UInt64(Int64.max - expanded)
      else { throw AppError(L("Invalid IPA contents.")) }
      expanded += Int64(entry.uncompressedSize)
      guard entry.type == .file else { continue }
      if ["iTunesArtwork@2x", "iTunesArtwork", "iTunesArtwork@2x.png", "iTunesArtwork.png"].contains(path) { storeArt[path] = entry }
      if path == "iTunesMetadata.plist" {
        guard storeMetadata == nil else { throw AppError(L("Invalid IPA contents.")) }
        storeMetadata = entry
      }
      guard parts.count >= 3, parts[0] == "Payload", parts[1].hasSuffix(".app") else { continue }
      if parts.count == 3 {
        if parts[2] == "Info.plist" {
          guard main == nil else { throw AppError(L("Invalid IPA contents.")) }
          main = entry
        } else if parts[2].lowercased().hasSuffix(".png"), icons.count < 4096 {
          icons[path] = entry
        }
      } else if parts.count == 5, parts[2] == "PlugIns", parts[3].hasSuffix(".appex"),
        parts[4] == "Info.plist", plugins.count < 128
      {
        plugins.append(String(parts[3].dropLast(6).prefix(256)))
      }
    }
    guard let main, let info = try dictionary(main, in: archive) else {
      throw AppError(L("This archive has no app Info.plist."))
    }
    let appPath = String(main.path.dropLast("Info.plist".count))
    var names = [String]()
    for group in ["CFBundleIcons", "CFBundleIcons~ipad"] {
      if let primary = (info[group] as? [String: Any])?["CFBundlePrimaryIcon"] as? [String: Any] {
        names += (primary["CFBundleIconFiles"] as? [String] ?? []).suffix(16).reversed()
        if let name = primary["CFBundleIconName"] as? String { names.append(name) }
      }
    }
    names += (info["CFBundleIconFiles"] as? [String] ?? []).suffix(16).reversed()
    if let name = info["CFBundleIconFile"] as? String { names.append(name) }
    var candidates = [Entry]()
    for raw in names where !raw.contains("/") && raw.utf8.count <= 512 {
      let stem = (raw as NSString).deletingPathExtension
      for suffix in ["@3x.png", "@2x.png", "@2x~ipad.png", "@3x~ipad.png", "~ipad.png", ".png"] {
        if let entry = icons[appPath + stem + suffix] { candidates.append(entry) }
      }
    }
    candidates += ["iTunesArtwork@2x", "iTunesArtwork", "iTunesArtwork@2x.png", "iTunesArtwork.png"].compactMap { storeArt[$0] }
    let packaged = icons.keys.filter { path in
      guard path.hasPrefix(appPath) else { return false }
      let name = path.dropFirst(appPath.count).lowercased()
      return name.hasPrefix("appicon") || name == "icon.png" || name.hasPrefix("icon@")
    }.sorted().reversed()
    candidates += packaged.prefix(12).compactMap { icons[$0] }
    var seen = Set<String>()
    var icon: Data?
    for entry in candidates where seen.insert(entry.path).inserted {
      if seen.count > 24 { break }
      if let data = try? bytes(entry, in: archive), let thumbnail = ImageThumbnail.iconPNG(data) {
        icon = thumbnail
        break
      }
    }
    func label(_ key: String) -> String? { (info[key] as? String).map { String($0.prefix(512)) } }
    let families = (info["UIDeviceFamily"] as? [Int] ?? []).prefix(12).compactMap {
      [1: "iPhone", 2: "iPad", 3: "Apple TV", 4: "Apple Watch", 6: "Mac", 7: "Apple Vision Pro"][$0]
    }
    let platforms = (info["CFBundleSupportedPlatforms"] as? [String] ?? []).prefix(12).map {
      String($0.prefix(80))
    }
    let metadata = try storeMetadata.flatMap { try dictionary($0, in: archive) }
    return IPADetails(
      name: label("CFBundleDisplayName") ?? label("CFBundleName")
        ?? url.deletingPathExtension().lastPathComponent,
      artist: (metadata?["artistName"] as? String).map { String($0.prefix(512)) },
      bundleID: label("CFBundleIdentifier"), version: label("CFBundleShortVersionString"),
      build: label("CFBundleVersion"),
      minimumOS: label("MinimumOSVersion"), platforms: families.isEmpty ? platforms : families,
      extensions: plugins.sorted(), icon: icon, size: Int64(size), expandedSize: expanded,
      storeID: identifier(metadata?["itemId"]),
      externalID: identifier(metadata?["softwareVersionExternalIdentifier"]))
  }

  public static func verifyVersion(
    in url: URL, storeID: Int, externalID: String, version: String? = nil
  ) async throws {
    let details = try await inspect(url)
    guard details.storeID == String(storeID), details.externalID == externalID,
      version == nil || details.version == version
    else {
      throw AppError(L("The downloaded build does not match the requested version."))
    }
  }

  private static func identifier(_ value: Any?) -> String? {
    ((value as? NSNumber)?.stringValue ?? value as? String).flatMap { UInt64($0).map(String.init) }
  }
  private static func dictionary(_ entry: Entry, in archive: Archive) throws -> [String: Any]? {
    try PropertyListSerialization.propertyList(from: bytes(entry, in: archive), format: nil)
      as? [String: Any]
  }
  private static func bytes(_ entry: Entry, in archive: Archive) throws -> Data {
    let limit = 4 * 1024 * 1024
    guard entry.uncompressedSize <= limit else {
      throw AppError(L("The metadata file is too large."))
    }
    var data = Data()
    let crc = try archive.extract(entry) { chunk in
      guard data.count <= limit - chunk.count else {
        throw AppError(L("The metadata file is too large."))
      }
      data.append(chunk)
    }
    guard crc == entry.checksum else { throw AppError(L("Invalid IPA contents.")) }
    return data
  }
}
