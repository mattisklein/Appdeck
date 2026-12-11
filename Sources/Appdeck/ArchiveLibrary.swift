import AppdeckKit
import Foundation

struct ArchiveListing: Codable {
  let name: String
  let artist: String
  let artwork: URL
  init(_ app: StoreApp) {
    name = app.trackName
    artist = app.artistName
    artwork = app.artworkUrl100
  }
}

@Observable final class ArchiveLibrary {
  private struct Record: Codable {
    let file: ArchiveFile
    let listing: ArchiveListing
  }
  private let file = LocalStore.directory.appending(path: "archive-artwork.json")
  private var listings: [URL: Record]
  @ObservationIgnored private var cache = [ArchiveFile: IPADetails]()
  @ObservationIgnored private var order = [ArchiveFile]()
  @ObservationIgnored private var inspections = [ArchiveFile: Task<IPADetails?, Never>]()
  @ObservationIgnored private var lastInspection: Task<IPADetails?, Never>?

  init() {
    let rows = (try? LocalStore.read([Record].self, from: file)) ?? []
    listings = Dictionary(rows.map { ($0.file.url, $0) }, uniquingKeysWith: { _, last in last })
  }

  func listing(for file: ArchiveFile?) -> ArchiveListing? {
    guard let file, let record = listings[file.url], record.file == file else { return nil }
    return record.listing
  }

  func remember(_ app: StoreApp, for archive: ArchiveFile) {
    listings[archive.url] = Record(file: archive, listing: ArchiveListing(app))
    try? LocalStore.write(Array(listings.values), to: file)
  }

  func forget(_ archive: ArchiveFile) {
    cache[archive] = nil
    order.removeAll { $0 == archive }
    if listings.removeValue(forKey: archive.url) != nil { try? LocalStore.write(Array(listings.values), to: file) }
  }

  func details(for file: ArchiveFile) async -> IPADetails? {
    if let details = cache[file] { return details }
    if let task = inspections[file] { return await task.value }
    let previous = lastInspection
    let task = Task {
      _ = await previous?.value
      guard ArchiveFile(file.url) == file else { return nil as IPADetails? }
      return try? await IPAInspector.inspect(file.url)
    }
    inspections[file] = task
    lastInspection = task
    let details = await task.value
    inspections[file] = nil
    if inspections.isEmpty { lastInspection = nil }
    guard let details, ArchiveFile(file.url) == file else { return nil }
    cache[file] = details
    order.append(file)
    if order.count > 96 { cache[order.removeFirst()] = nil }
    return details
  }

  func fetchMissingArtwork(for file: ArchiveFile, details: IPADetails, country: String) async {
    guard details.icon == nil, listing(for: file) == nil,
      let value = details.storeID, let id = Int(value), id > 0 else { return }
    guard let app = try? await Catalog.lookup(ids: [id], country: country, language: InterfaceLanguage.current)
      .first(where: { $0.id == id && (details.bundleID == nil || $0.bundleId == details.bundleID) }),
      !Task.isCancelled, ArchiveFile(file.url) == file else { return }
    remember(app, for: file)
  }
}
