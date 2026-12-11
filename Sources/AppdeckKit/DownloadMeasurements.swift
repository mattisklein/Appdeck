import Foundation

public struct DownloadMeasurements: Equatable, Sendable {
  public private(set) var received: Int64 = 0
  public private(set) var total: Int64?
  public private(set) var bytesPerSecond: Double?
  private var lastTime: TimeInterval?
  private var lastBytes: Int64 = 0

  public init() {}

  @discardableResult public mutating func receive(_ line: String, at time: TimeInterval) -> Bool {
    guard line.contains("downloading IPA from App Store"),
      let match = line.firstMatch(of: /\(([\d.]+) (B|KB|MB|GB|TB) \/ ([\d.]+) (B|KB|MB|GB|TB)\)/),
      let bytes = Self.bytes(match.1, match.2), let size = Self.bytes(match.3, match.4), size > 0
    else { return false }
    if lastTime == nil || bytes < lastBytes || total != size {
      lastTime = time
      lastBytes = bytes
      bytesPerSecond = nil
    } else if let lastTime, time - lastTime >= 0.45 {
      let instant = Double(bytes - lastBytes) / (time - lastTime)
      bytesPerSecond = bytesPerSecond.map { $0 * 0.4 + instant * 0.6 } ?? instant
      self.lastTime = time
      lastBytes = bytes
    }
    total = size
    received = min(bytes, size)
    return true
  }

  private static func bytes(_ number: Substring, _ unit: Substring) -> Int64? {
    guard let exponent = ["B", "KB", "MB", "GB", "TB"].firstIndex(of: String(unit)),
      let count = Double(number)
    else { return nil }
    let result = count * pow(1024, Double(exponent))
    return result.isFinite && result >= 0 && result < Double(Int64.max)
      ? Int64(result.rounded()) : nil
  }
}

public enum StorageCheck {
  /// One workspace copy plus output. Store exports can also keep ciphertext in the CLI cache.
  public static func verify(
    destination: URL, input: Int64?, expanded: Int64? = nil, cache: URL? = nil, received: Int64 = 0
  ) throws {
    let floor: Int64 = 32 * 1024 * 1024
    let size = max(0, input ?? 0)
    guard size < Int64.max / 5, (expanded ?? 0) < Int64.max / 5 else {
      throw AppError(L("Not enough disk space for this export."))
    }
    let working = max(size, expanded ?? 0)
    let target = try volume(destination)
    var required = max(floor, size + working)
    if let cache {
      let other = try volume(cache)
      let cacheBytes = size * 2 - min(size, max(0, received))
      if target.url == other.url {
        required += cacheBytes
      } else if let available = other.free, available < max(floor, cacheBytes) {
        throw AppError(L("Not enough space on the ipadecrypt cache volume."))
      }
    }
    if let available = target.free, available < required {
      throw AppError(
        L("Not enough disk space for this export.") + " "
          + String(
            format: L("%@ needed · %@ available"),
            ByteCountFormatter.string(fromByteCount: required, countStyle: .file),
            ByteCountFormatter.string(fromByteCount: available, countStyle: .file)))
    }
  }

  private static func volume(_ location: URL) throws -> (url: URL?, free: Int64?) {
    var url = location.standardizedFileURL
    while !FileManager.default.fileExists(atPath: url.path), url.path != "/" {
      url.deleteLastPathComponent()
    }
    let values = try url.resourceValues(forKeys: [
      .volumeURLKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
    ])
    return (
      values.volume,
      values.volumeAvailableCapacityForImportantUsage
        ?? values.volumeAvailableCapacity.map(Int64.init)
    )
  }
}
