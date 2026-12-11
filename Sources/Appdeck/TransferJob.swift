import AppdeckKit
import Foundation

struct TransferJob: Identifiable, Codable, Equatable {
  enum State: String, Codable { case waiting, running, failed }
  let id: UUID
  let app: StoreApp?
  let source: URL?
  let destination: URL
  let storefront: String
  let account: String?
  let platform: ExportPlatform
  let version: StoreVersion?
  var state: State = .waiting
  // Only transient UI state may carry free-form errors.
  private enum CodingKeys: String, CodingKey {
    case id, app, source, destination, storefront, account, platform, version, state
  }
  var error: String? = nil
  var title: String { source?.deletingPathExtension().lastPathComponent ?? app?.trackName ?? L("IPA file") }
  var lane: TransferLane { source == nil ? .store : .local }
  var expectedBytes: Int64? {
    if let source { return ArchiveFile(source)?.size }
    return version == nil ? app?.fileSizeBytes.flatMap(Int64.init) : nil
  }
}

struct TransferActivity {
  enum Stage: String {
    case preparing = "Preparing download…"
    case inspecting = "Inspecting IPA…"
    case downloading = "Downloading…"
    case decrypting = "Decrypting…"
    case verifying = "Verifying IPA…"
  }
  var stage: Stage
  var measurements = DownloadMeasurements()

  mutating func receive(_ line: String, local: Bool) {
    if line == L("Verifying IPA…") { stage = .verifying; return }
    guard stage != .verifying else { return }
    if !local, measurements.receive(line, at: ProcessInfo.processInfo.systemUptime) {
      stage = .downloading
    } else if line == L("Decrypting…") || line.localizedCaseInsensitiveContains("decrypting") {
      stage = .decrypting
    }
  }
}
