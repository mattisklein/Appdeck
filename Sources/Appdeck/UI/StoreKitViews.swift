import AppKit
import AppdeckKit
import SwiftUI

enum StoreStyle {
  static let margin: CGFloat = 20
  static let corner: CGFloat = 16
  static let heading = Font.system(size: 36, weight: .bold)
  static let section = Font.system(size: 23, weight: .bold)
  nonisolated static let window = "AppdeckWindowCanvas"
  nonisolated static let canvas = "AppdeckCatalogCanvas"

}
struct Artwork: View {
  let item: StoreApp
  let size: CGFloat
  var body: some View {
    CatalogImage(url:size > 72 ? item.artwork : item.artworkUrl100, fallback:item.artworkUrl100) { phase in
      if let image = phase.image {
        image.resizable().scaledToFill()
      } else {
        Rectangle().fill(.quaternary).overlay(Image(systemName: "app").foregroundStyle(.secondary))
      }
    }.frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.22))
      .overlay { RoundedRectangle(cornerRadius: size * 0.22).strokeBorder(.primary.opacity(0.09)) }
      .accessibilityHidden(true)
  }
}
struct EditorialButton: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) var reduceMotion
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
      .brightness(configuration.isPressed ? -0.035 : 0)
      .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: configuration.isPressed)
  }
}
struct SectionTitle: View {
  let title: String
  var action: (() -> Void)? = nil
  var body: some View {
    HStack(alignment: .firstTextBaseline) {
      Text(title).font(StoreStyle.section).tracking(-0.45)
      Spacer()
      if let action { Button(L("See All"), action: action).buttonStyle(.link) }
    }
  }
}
struct AppRow: View {
  let item: StoreApp
  var rank: Int?
  var subtitle: String? = nil
  @Bindable var model: Model
  @State private var hovered = false
  @State private var origin = CGRect.zero
  var body: some View {
    HStack(spacing: 12) {
      Button {
        model.detail(item, from: origin)
      } label: {
        HStack(spacing: 12) {
          Artwork(item: item, size: 52)
          if let rank {
            Text(String(rank)).foregroundStyle(.secondary).font(.headline.monospacedDigit())
          }
          VStack(alignment: .leading, spacing: 4) {
            Text(item.trackName).font(.system(size: 14, weight: .semibold)).lineLimit(2)
            Text(subtitle ?? item.primaryGenreName.map { L($0) } ?? item.artistName).font(.callout)
              .foregroundStyle(.secondary).lineLimit(1)
          }
          Spacer(minLength: 0)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain)
      Button {
        model.detail(item, from: origin)
      } label: {
        Text(item.price == 0 ? L("View") : (item.formattedPrice ?? L("View"))).lineLimit(1)
      }.font(.caption.bold()).buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small)
    }.padding(.vertical, 8).padding(.horizontal, 4).frame(minHeight: 68)
      .background(
        hovered ? Color.primary.opacity(0.04) : .clear, in: RoundedRectangle(cornerRadius: 8)
      )
      .onHover { hovered = $0 }
      .onGeometryChange(for: CGRect.self) {
        $0.frame(in: .named(StoreStyle.window))
      } action: {
        origin = $0
      }
      .overlay(alignment: .bottom) {
        Rectangle().fill(.separator).frame(height: 0.5).padding(.leading, 64)  // grid: ok one physical pixel on Retina
      }
      .contextMenu {
        Button(L(model.library.watchlist.contains { $0.id == item.id } ? "Remove from watchlist" : "Save to watchlist")) { model.bookmark(item) }
        Button(L("View App")) { model.detail(item, from: origin) }
        Button(L("Download IPA")) { model.start(item) }
      }
  }
}
