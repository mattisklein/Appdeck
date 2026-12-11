import AppKit
import AppdeckKit
import SwiftUI

struct ProductPage: View {
  let item: StoreApp
  @Bindable var model: Model
  @State private var selectedVersion: StoreVersion?
  @State private var choosingVersion = false
  @State private var device = 0
  @State private var platform = ExportPlatform.automatic
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var phone: [URL] { item.screenshotUrls ?? [] }
  private var pad: [URL] { item.ipadScreenshotUrls ?? [] }
  private var shots: [URL] { (device == 1 || phone.isEmpty) && !pad.isEmpty ? pad : phone }
  private var storeURL: URL {
    URL(string: "https://apps.apple.com/\(model.country)/app/id\(item.id)")!
  }
  private var isSaved: Bool { model.library.watchlist.contains { $0.id == item.id } }

  var body: some View {
    GeometryReader { geo in
      let compact = geo.size.width < 820
      let margin: CGFloat = compact ? 24 : 36
      ZStack {
        ScrollView {
          VStack(alignment: .leading, spacing: 24) {
            Button {
              model.back()
            } label: {
              Label(L("Back"), systemImage: "chevron.left").font(.headline)
            }.buttonStyle(.borderless).keyboardShortcut(.cancelAction)
              .disabled(model.previewIndex != nil || model.panel != nil)
            HStack(alignment: .center, spacing: compact ? 20 : 28) {
              Artwork(item: item, size: compact ? 108 : 152)
              VStack(alignment: .leading, spacing: 8) {
                Text(item.trackName).font(.system(size: compact ? 32 : 44, weight: .bold))
                  .tracking(-1.3).fixedSize(horizontal: false, vertical: true)
                Text(item.artistName).font(.system(size: compact ? 16 : 20, weight: .medium))
                  .foregroundStyle(.secondary)
                if compact { exportControls }
              }
              Spacer(minLength: 0)
              if !compact { exportControls }
            }
            Divider()
            ViewThatFits(in: .horizontal) {
              HStack(spacing: 0) { facts }
              ScrollView(.horizontal) { HStack(spacing: 0) { facts } }.scrollIndicators(.automatic)
            }
            Divider()
            if !shots.isEmpty {
              HStack {
                SectionTitle(title: L("Preview"))
                if !phone.isEmpty && !pad.isEmpty {
                  Picker(L("Device"), selection: $device) {
                    Text("iPhone").tag(0)
                    Text("iPad").tag(1)
                  }.labelsHidden().pickerStyle(.segmented).fixedSize()
                }
              }
              ScrollView(.horizontal) {
                HStack(alignment: .center, spacing: 12) {
                  ForEach(Array(shots.enumerated()), id: \.element) { index, url in
                    Button {
                      model.previewIndex = index
                    } label: {
                      let tablet = device == 1 || phone.isEmpty
                      let ratio = storeScreenshotRatio(url) ?? (tablet ? 4.0 / 3 : 0.48)
                      let height = min(
                        min(516, max(260, geo.size.height * 0.46)),
                        (geo.size.width - 2 * margin) * 0.92 / ratio)
                      ScreenshotTile(url: url, width: height * ratio, height: height)
                    }.buttonStyle(EditorialButton()).accessibilityLabel(L("Enlarge screenshot"))
                  }
                }.scrollTargetLayout().padding(.vertical, 2)
              }.scrollTargetBehavior(.viewAligned).scrollIndicators(.automatic)
            }
            let layout =
              geo.size.width > 1000
              ? AnyLayout(HStackLayout(alignment: .top, spacing: 40))
              : AnyLayout(VStackLayout(alignment: .leading, spacing: 24))
            layout {
              if let text = item.description, !text.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                  SectionTitle(title: L("About this app"))
                  ExpandableText(text: text, size: 16)
                }.frame(maxWidth: .infinity, alignment: .leading)
              }
              if let notes = item.releaseNotes, !notes.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                  SectionTitle(title: L("What’s New"))
                  HStack {
                    if let v = item.version { Text(L("Version") + " " + v) }
                    if let raw = item.currentVersionReleaseDate,
                      let d = ISO8601DateFormatter().date(from: raw)
                    {
                      Text("·")
                      Text(d, format: .dateTime.year().month().day())
                    }
                  }.font(.callout).foregroundStyle(.secondary)
                  ExpandableText(text: notes, size: 15)
                }.frame(maxWidth: .infinity, alignment: .leading)
              }
            }
            Divider()
            PriceSection(item: item, model: model)
            RelatedApps(item: item, model: model)
            Divider()
            Link(L("View in App Store"), destination: storeURL)
          }.padding(.horizontal, margin).padding(.top, 44).padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
        }.disabled(model.previewIndex != nil).accessibilityHidden(model.previewIndex != nil)
        if let index = model.previewIndex, shots.indices.contains(index) {
          ScreenshotViewer(
            urls: shots, selection: $model.previewIndex, name: item.trackName)
        }
      }
    }
    .background {
      WindowKeys { key in
        guard model.panel == nil, !choosingVersion else { return false }
        if let index = model.previewIndex {
          switch key {
          case 53: model.previewIndex = nil
          case 123: model.previewIndex = max(0, index - 1)
          case 124: model.previewIndex = min(shots.count - 1, index + 1)
          default: return false
          }
          return true
        }
        guard key == 53 else { return false }
        model.back()
        return true
      }
    }
    .sheet(isPresented: $choosingVersion) { VersionChooser(item: item, model: model, selection: $selectedVersion) }

  }

  private func available(_ option: ExportPlatform) -> Bool {
    guard let devices = item.supportedDevices, !devices.isEmpty else { return true }
    switch option {
    case .phone: return devices.contains { $0.hasPrefix("iPhone") || $0.hasPrefix("iPod") }
    case .pad: return devices.contains { $0.hasPrefix("iPad") }
    default: return true
    }
  }

  private var exportControls: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Button {
          model.start(item, platform: platform, version: platform.requiresFile ? nil : selectedVersion)
        } label: {
          Label(
            platform.requiresFile ? L("Open IPA…") : L("Download IPA"),
            systemImage: platform.requiresFile ? "folder" : "arrow.down.to.line"
          )
          .font(.system(size: 15, weight: .semibold)).padding(.horizontal, 8).frame(minHeight: 28)
        }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
          .disabled(model.toolBusy || !available(platform))
        Button {
          model.bookmark(item)
        } label: {
          Image(systemName: isSaved ? "bookmark.fill" : "bookmark").frame(width: 28, height: 28)
        }.buttonStyle(.bordered).buttonBorderShape(.circle).controlSize(.large)
          .accessibilityLabel(L(isSaved ? "Remove from watchlist" : "Save to watchlist"))
          .help(L(isSaved ? "Remove from watchlist" : "Save to watchlist"))
        ShareLink(item: storeURL) {
          Image(systemName: "square.and.arrow.up").frame(width: 28, height: 28)
        }.buttonStyle(.bordered).buttonBorderShape(.circle).controlSize(.large)
          .accessibilityLabel(L("Share App")).help(L("Share App"))
      }
      Menu {
        Picker(L("Export platform"), selection: $platform) {
          ForEach(ExportPlatform.allCases) { option in
            Text(option.menuTitle).tag(option).disabled(!available(option))
          }
        }.pickerStyle(.inline)
      } label: {
        Label(
          platform == .automatic ? L("Automatic package") : platform.menuTitle,
          systemImage: "shippingbox")
      }.fixedSize().menuStyle(.borderlessButton).accessibilityLabel(L("Export platform"))
        .accessibilityValue(platform.menuTitle)
      if !platform.requiresFile {
        Button {
          choosingVersion = true
        } label: {
          Label(selectedVersion.map { $0.title + " · " + $0.id } ?? L("Choose a version"), systemImage: "clock.arrow.circlepath")
        }.buttonStyle(.link)
      }
      if platform.requiresFile {
        Text(L("Choose an existing IPA for this platform.")).font(.caption).foregroundStyle(
          .secondary)
      } else if platform == .watch {
        Text(L("Keeps the paired Watch app inside the IPA.")).font(.caption).foregroundStyle(
          .secondary)
      } else if platform == .phone || platform == .pad {
        Text(L("Saves the Store package after checking its device family.")).font(.caption)
          .foregroundStyle(.secondary)
      }
    }
  }
  @ViewBuilder private var facts: some View {
    if let n = item.userRatingCount, n > 0, let rating = item.averageUserRating {
      fact(L("Ratings"), "★ " + rating.formatted(.number.locale(Locale(identifier: InterfaceLanguage.current)).precision(.fractionLength(1))))
    }
    if let age = item.contentAdvisoryRating { fact(L("Age"), age) }
    if let genre = item.primaryGenreName { fact(L("Category"), L(genre)) }
    if let price = item.formattedPrice {
      fact(L("Store Price"), item.price == 0 ? L("Free") : price)
    }
    if let size = item.fileSizeBytes.flatMap(Int64.init) {
      fact(L("Size"), size.formatted(.byteCount(style: .file).locale(Locale(identifier: InterfaceLanguage.current))))
    }
  }
  private func fact(_ label: String, _ value: String) -> some View {
    VStack(spacing: 4) {
      Text(label.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(0.6)
        .foregroundStyle(.secondary)
      Text(value).font(.system(size: 16, weight: .semibold)).lineLimit(1)
    }
    .fixedSize(horizontal: true, vertical: true).padding(.horizontal, 12).frame(
      minWidth: 76, maxWidth: .infinity)
  }
}
private struct ScreenshotTile: View {
  let url: URL
  let width: CGFloat
  let height: CGFloat
  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 12).fill(.quaternary.opacity(0.5))
      CatalogImage(url: storeArtworkURL(url, pixels: 1000), fallback: url) { phase in
        if let image = phase.image {
          image.resizable().scaledToFit()
        } else if phase.error != nil {
          Image(systemName: "photo").foregroundStyle(.secondary)
        } else {
          ProgressView().controlSize(.small)
        }
      }
    }.frame(width: width, height: height).clipShape(RoundedRectangle(cornerRadius: 12))
      .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.08)) }
  }
}
