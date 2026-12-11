import Darwin
import Foundation

/// Identifies the regular file that was visible in the user's chosen downloads folder.
public struct ArchiveFile: Identifiable, Codable, Hashable, Sendable {
  public let url: URL
  public let size: Int64
  public let modified: Date
  private let inode: UInt64
  private let device: Int32
  public var id: URL { url }

  public init?(_ url: URL) {
    guard url.isFileURL, url.pathExtension.lowercased() == "ipa" else { return nil }
    var stat = Darwin.stat()
    guard lstat(url.path, &stat) == 0, (stat.st_mode & S_IFMT) == S_IFREG else { return nil }
    self.url = url.standardizedFileURL
    size = stat.st_size
    inode = stat.st_ino
    device = stat.st_dev
    modified = Date(timeIntervalSince1970: Double(stat.st_mtimespec.tv_sec) + Double(stat.st_mtimespec.tv_nsec) / 1e9)
  }

  public func moveToTrash(in directory: URL) throws {
    guard url.deletingLastPathComponent().standardizedFileURL.path == directory.standardizedFileURL.path,
      ArchiveFile(url) == self
    else { throw AppError(L("This file has changed. Select it again in Downloads.")) }
    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
  }
}

public enum TransferLane: CaseIterable, Sendable {
  case store, local

  public static func next<ID: Hashable>(
    waiting: [(id: ID, lane: TransferLane)], active: Set<TransferLane>
  ) -> [ID] {
    var occupied = active
    return waiting.compactMap { occupied.insert($0.lane).inserted ? $0.id : nil }
  }
}
