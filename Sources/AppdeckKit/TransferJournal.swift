import Darwin
import Foundation

/// A queue record can survive a quit between publishing the file and saving the queue.
public enum TransferJournal {
  private struct Record: Codable {
    let path: String
    let volume: Int32
    let inode: UInt64
    let bytes: Int64
  }
  private static func file(_ job: UUID) -> URL {
    LocalStore.directory.appending(path: "Transfers").appending(path: job.uuidString + ".json")
  }
  static func preparing(_ job: UUID, output: URL, target: URL) throws {
    var item = stat()
    guard lstat(output.path, &item) == 0 else { throw POSIXError(.ENOENT) }
    try LocalStore.write(
      Record(
        path: target.path, volume: item.st_dev, inode: item.st_ino,
        bytes: item.st_size), to: file(job))
  }
  public static func published(_ job: UUID, directory: URL) -> URL? {
    guard let record = try? LocalStore.read(Record.self, from: file(job)) else { return nil }
    let url = URL(filePath: record.path)
    guard
      url.deletingLastPathComponent().standardizedFileURL.path
        == directory.standardizedFileURL.path,
      url.pathExtension.lowercased() == "ipa"
    else { return nil }
    var item = stat()
    guard lstat(url.path, &item) == 0, (item.st_mode & S_IFMT) == S_IFREG,
      item.st_dev == record.volume, item.st_ino == record.inode, item.st_size == record.bytes
    else { return nil }
    return url
  }
  public static func clear(_ job: UUID) { try? FileManager.default.removeItem(at: file(job)) }
}

final class TransferSpaceMonitor: @unchecked Sendable {
  private let lock = NSLock()
  private var measurements = DownloadMeasurements()
  private var checkedAt: Int64?
  private var failure: Error?
  var error: Error? { lock.withLock { failure } }

  func hasSpace(line: String, destination: URL, cache: URL) -> Bool {
    lock.withLock {
      guard failure == nil else { return false }
      guard measurements.receive(line, at: ProcessInfo.processInfo.systemUptime),
        let total = measurements.total
      else { return true }
      if let checkedAt, measurements.received >= checkedAt,
        measurements.received - checkedAt < 128 * 1024 * 1024
      {
        return true
      }
      checkedAt = measurements.received
      do {
        try StorageCheck.verify(
          destination: destination, input: total, cache: cache, received: measurements.received)
        return true
      } catch {
        failure = error
        return false
      }
    }
  }
}
