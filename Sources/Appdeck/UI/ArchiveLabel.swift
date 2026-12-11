import AppdeckKit
import SwiftUI

struct ArchiveLabel: View {
  let library: ArchiveLibrary
  let file: ArchiveFile?
  var storeApp: StoreApp? = nil
  let fallback: String
  let country: String
  var compact = false
  @State private var details: IPADetails?
  @State private var inspected: ArchiveFile?
  @State private var embeddedIcon: NSImage?

  var body: some View {
    let metadata = file == inspected ? details : nil
    let listing = storeApp.map(ArchiveListing.init) ?? library.listing(for: file)
    let name = metadata?.name ?? listing?.name ?? fallback
    HStack(spacing: compact ? 10 : 14) {
      ZStack {
        if let embeddedIcon, file == inspected {
          Image(nsImage: embeddedIcon).resizable().scaledToFill()
        } else {
          CatalogImage(url: listing?.artwork) { phase in
            if let image = phase.image { image.resizable().scaledToFill() }
            else {
              RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.13))
                .overlay { Text(String(name.prefix(1)).uppercased()).font(.title2.weight(.semibold)).foregroundStyle(.tint) }
            }
          }
        }
      }
      .frame(width: compact ? 42 : 54, height: compact ? 42 : 54)
      .clipShape(RoundedRectangle(cornerRadius: compact ? 10 : 12))
      .overlay { RoundedRectangle(cornerRadius: compact ? 10 : 12).strokeBorder(.primary.opacity(0.1)) }
      .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text(name).font(compact ? .headline : .system(size: 16, weight: .semibold)).lineLimit(1)
        if let byline = metadata?.artist ?? listing?.artist ?? metadata?.bundleID, !byline.isEmpty {
          Text(byline).font(.callout).foregroundStyle(.secondary).lineLimit(1)
        }
        if !compact, let metadata {
          let pieces = [metadata.version.map { L("Version") + " " + $0 },
            metadata.platforms.isEmpty ? nil : metadata.platforms.joined(separator: ", ")]
          let text = pieces.compactMap { $0 }.joined(separator: "  ·  ")
          if !text.isEmpty { Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }
      }
    }
    .task(id: file) {
      guard let file else { return }
      let result = await library.details(for: file)
      guard !Task.isCancelled else { return }
      details = result
      embeddedIcon = result?.icon.flatMap(NSImage.init(data:))
      inspected = file
      if storeApp == nil, let result { await library.fetchMissingArtwork(for: file, details: result, country: country) }
    }
  }
}
