import AppdeckKit
import SwiftUI

struct ChartsContent: View {
  @Bindable var model: Model
  let width: CGFloat
  @State private var genre: String?
  @Environment(\.locale) private var locale

  private var genres: [String] {
    Set(model.results.compactMap(\.primaryGenreName))
      .sorted { L($0).localizedStandardCompare(L($1)) == .orderedAscending }
  }
  private var ranked: [StoreApp] {
    if let genre { return model.results.filter { $0.primaryGenreName == genre } }
    return Array(model.results.dropFirst(3))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 8) {
        Image(systemName: "globe").accessibilityHidden(true)
        Text(
          locale.localizedString(forRegionCode: model.country.uppercased())
            ?? model.country.uppercased())
        Text("·").accessibilityHidden(true)
        Text(String(format: L("%d apps"), model.results.count))
      }.font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
      if genre == nil {
        let compact = width < 600
        let layout =
          compact
          ? AnyLayout(VStackLayout(spacing: 8))
          : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
          ForEach(model.results.prefix(3)) { app in
            ChartLeader(item: app, compact: compact, model: model)
          }
        }
      }
      HStack {
        Text(genre.map(L) ?? L("Rankings")).font(StoreStyle.section).tracking(-0.45)
          .lineLimit(1).accessibilityAddTraits(.isHeader)
        Spacer()
        Menu {
          Picker(L("Category"), selection: $genre) {
            Text(L("All categories")).tag(nil as String?)
            ForEach(genres, id: \.self) { Text(L($0)).tag(Optional($0)) }
          }.pickerStyle(.inline)
        } label: {
          Label(L("Category"), systemImage: "line.3.horizontal.decrease")
        }
        .fixedSize().accessibilityValue(genre.map(L) ?? L("All categories"))
      }.padding(.top, 8)
      LazyVGrid(
        columns: [
          GridItem(.adaptive(minimum: min(max(width, 1), 288)), spacing: 24, alignment: .top)
        ],
        alignment: .leading, spacing: 0
      ) {
        ForEach(ranked) { app in
          AppRow(item: app, rank: app.chartRank, model: model)
        }
      }
    }
    .onChange(of: genres) {
      if let genre, !genres.contains(genre) { self.genre = nil }
    }
  }
}

private struct ChartLeader: View {
  let item: StoreApp
  let compact: Bool
  @Bindable var model: Model
  @Environment(\.locale) private var locale
  @State private var origin = CGRect.zero
  @State private var hovered = false

  var body: some View {
    Button {
      model.detail(item, from: origin)
    } label: {
      Group {
        if compact {
          HStack(spacing: 12) {
            PublisherCover(item: item).frame(width: 100, height: 68).clipShape(RoundedRectangle(cornerRadius: 12))
            numeral.font(.title2.bold())
            identity
            Spacer(minLength: 0)
          }.padding(8)
        } else {
          VStack(alignment: .leading, spacing: 0) {
            PublisherCover(item: item).aspectRatio(1.7, contentMode: .fit)
              .overlay(alignment: .topLeading) {
                numeral.font(.headline.monospacedDigit()).padding(8).background(.regularMaterial, in: Capsule())
                  .padding(8)
              }
            HStack(spacing: 12) {
              Artwork(item: item, size: 44)
              identity
              Spacer(minLength: 0)
            }.padding(12)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(.background.secondary)
      .clipShape(RoundedRectangle(cornerRadius: 16))
      .overlay {
        RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(hovered ? 0.2 : 0.09))
      }
      .contentShape(RoundedRectangle(cornerRadius: 16))
    }
    .buttonStyle(EditorialButton()).onHover { hovered = $0 }
    .accessibilityLabel(
      [
        item.chartRank.map { String(format: L("Rank %d"), $0) }, item.trackName,
        item.primaryGenreName.map(L),
      ].compactMap { $0 }.joined(separator: ", ")
    )
    .onGeometryChange(for: CGRect.self) {
      $0.frame(in: .named(StoreStyle.window))
    } action: {
      origin = $0
    }
  }

  private var numeral: some View {
    Text(item.chartRank.map { String(format: "%02d", $0) } ?? "–")
      .monospacedDigit()
  }

  private var identity: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(item.trackName).font(compact ? .headline : .system(size: 17, weight: .bold))
        .lineLimit(compact ? 1 : 2, reservesSpace: !compact)
      Text(item.primaryGenreName.map(L) ?? item.artistName)
        .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
    }
  }
}
