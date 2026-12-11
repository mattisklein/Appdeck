import AppdeckKit
import SwiftUI

struct CatalogPage: View {
  @Bindable var model: Model

  var body: some View {
    GeometryReader { geo in
      let width = geo.size.width - StoreStyle.margin * 2
      let discover = model.query.isEmpty && model.page == .discover
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          HStack(alignment: .firstTextBaseline) {
            Text(L(model.query.isEmpty ? model.page.rawValue : "Search Results")).font(
              StoreStyle.heading
            ).tracking(-1.3)
            Spacer()
            if model.page == .charts && model.query.isEmpty {
              Picker(L("Chart"), selection: $model.paid) {
                Text(L("Free")).tag(false)
                Text(L("Paid")).tag(true)
              }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
          }
          if discover {
            featured(width: width)
            SectionTitle(title: L("Top Free Apps")) { model.charts(paid: false) }
          }
          if model.showingSavedChart {
            HStack {
              Label(L("Showing the last saved chart"), systemImage: "clock").foregroundStyle(
                .secondary)
              Spacer()
              Button(L("Refresh")) { Task { await model.load(force: true) } }.buttonStyle(.link)
            }.font(.callout)
          }
          if model.loading {
            ProgressView().frame(maxWidth: .infinity, minHeight: 100).accessibilityLabel(
              L("Loading apps"))
          } else if let error = model.storeError {
            ContentUnavailableView {
              Label(L("Store unavailable"), systemImage: "wifi.exclamationmark")
            } description: {
              Text(error)
            } actions: {
              Button(L("Try Again")) { Task { await model.load(force: true) } }
            }
          } else if model.results.isEmpty {
            ContentUnavailableView.search(text: model.query)
          } else if model.page == .charts && model.query.isEmpty {
            ChartsContent(model: model, width: width)
              .id([model.country, model.language, String(model.paid)])
          } else {
            let columns = max(1, Int((width + 20) / 300))
            let items = discover ? Array(model.results.prefix(columns * 3)) : model.results
            if !model.query.isEmpty {
              LazyVGrid(
                columns: [GridItem(.adaptive(minimum: min(max(width, 1), 300)), spacing: 20)],
                spacing: 20
              ) {
                ForEach(items) { app in SearchCard(item: app, model: model) }
              }
            } else {
              if discover {
                ScrollView(.horizontal) {
                  HStack(spacing: 16) {
                    ForEach(model.results.prefix(6)) { app in
                      SearchCard(item: app, model: model).frame(width: min(320, max(220, width * 0.39)))
                    }
                  }.padding(.vertical, 4)
                }.scrollIndicators(.automatic)
              } else {
                RankedShelf(items: items, columns: columns, model: model)
              }
              if discover && !model.studio.isEmpty {
                SectionTitle(title: L("Creative apps"))
                LazyVGrid(
                  columns: [GridItem(.adaptive(minimum: min(max(width, 1), 280)), spacing: 20)],
                  spacing: 20
                ) {
                  ForEach(model.studio.prefix(max(1, Int((width + 20) / 300)))) { item in
                    SearchCard(item: item, model: model)
                  }
                }
              }
              if discover {
                DiscoverShelves(model: model, width: width, viewportHeight: geo.size.height,
                  excluded: Set((items + model.studio + [model.spotlight].compactMap { $0 }).map(\.id)))
                  .id([model.country, model.language])
              }
            }
          }
        }.padding(.horizontal, StoreStyle.margin).padding(.top, 8).padding(.bottom, 32)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .id(model.page)
    }
  }

  @ViewBuilder private func featured(width: CGFloat) -> some View {
    let height = min(448, max(272, width * 0.35))
    let lead = (model.results.prefix(12).first { $0.ipadScreenshotUrls?.isEmpty == false }) ?? model.spotlight ?? model.results.first
    if width >= 736 {
      HStack(spacing: 16) {
        if let app = lead {
          FeatureApp(item: app, model: model).frame(width: (width - 16) * 0.63)
        } else if model.studioLoading {
          RoundedRectangle(cornerRadius: StoreStyle.corner).fill(.quaternary)
            .frame(width: (width - 16) * 0.63).accessibilityHidden(true)
        }
        CollectionLink(model: model)
      }.frame(height: height)
    } else {
      VStack(spacing: 12) {
        if let app = lead { FeatureApp(item: app, model: model).frame(height: height) }
        CollectionLink(model: model, strip: true).frame(height: 100)
      }
    }
  }
}

/// Store charts read down each column before continuing to the next one.
private struct RankedShelf: View {
  let items: [StoreApp]
  let columns: Int
  @Bindable var model: Model

  var body: some View {
    LazyVStack(spacing: 20) {
      ForEach(Array(stride(from: 0, to: items.count, by: columns * 3)), id: \.self) { start in
        HStack(alignment: .top, spacing: 20) {
          ForEach(0..<columns, id: \.self) { column in
            VStack(spacing: 0) {
              ForEach(0..<3, id: \.self) { row in
                let index = start + column * 3 + row
                if index < items.count { AppRow(item: items[index], rank: index + 1, model: model) }
              }
            }.frame(maxWidth: .infinity, alignment: .topLeading)
          }
        }
      }
    }
  }
}

struct CollectionPage: View {
  @Bindable var model: Model
  var body: some View {
    GeometryReader { geo in
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          CollectionCover(apps: model.studio, strip: false, expanded: true).frame(
            height: min(360, max(220, geo.size.width * 0.29)))
          SectionTitle(title: L("In this collection"))
          if model.studioLoading {
            ProgressView().frame(maxWidth: .infinity)
          } else if let error = model.studioError {
            Text(error)
            Button(L("Try Again")) { Task { await model.loadStudio() } }
          } else if model.studio.isEmpty {
            ContentUnavailableView(
              L("No apps available in this storefront"), systemImage: "square.stack")
          } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 264), spacing: 20)], spacing: 20) {
              ForEach(model.studio) { SearchCard(item: $0, model: model) }
            }
          }
        }.padding(.horizontal, StoreStyle.margin).padding(.vertical, 12).frame(
          maxWidth: .infinity, alignment: .leading)
      }
    }
  }
}

private struct CollectionLink: View {
  @Bindable var model: Model
  var strip = false
  @State private var origin = CGRect.zero
  var body: some View {
    Button {
      model.openCollection(from: origin)
    } label: {
      CollectionCover(apps: model.studio, strip: strip)
    }.buttonStyle(EditorialButton()).accessibilityLabel(L("Explore Creative studio"))
      .onGeometryChange(for: CGRect.self) {
        $0.frame(in: .named(StoreStyle.canvas))
      } action: {
        origin = $0
      }
  }
}

private struct CollectionCover: View {
  let apps: [StoreApp]
  let strip: Bool
  var expanded = false
  var body: some View {
    GeometryReader { geo in
      let wide = geo.size.width > 620 || strip
      let iconSize = min(
        strip ? 58 : 112, max(52, (wide ? geo.size.height : geo.size.width) * 0.28))
      ZStack(alignment: .bottomLeading) {
        LinearGradient(
          colors: [
            Color(red: 0.23, green: 0.07, blue: 0.26), Color(red: 0.55, green: 0.16, blue: 0.41),
            Color(red: 0.91, green: 0.49, blue: 0.51),
          ], startPoint: .bottomLeading, endPoint: .topTrailing)
        let display = Array(apps.prefix(strip ? 2 : 5))
        ForEach(Array(display.enumerated()), id: \.element.id) { ix, app in
          let points: [CGPoint] =
            wide
            ? [
              .init(x: 0.67, y: 0.33), .init(x: 0.88, y: 0.58), .init(x: 0.47, y: 0.12),
              .init(x: 0.65, y: 0.83), .init(x: 0.92, y: 0.03),
            ]
            : [
              .init(x: 0.47, y: 0.33), .init(x: 0.81, y: 0.36), .init(x: 0.11, y: 0.31),
              .init(x: 0.68, y: -0.03), .init(x: 0.26, y: -0.03),
            ]
          Artwork(item: app, size: iconSize).shadow(color: .black.opacity(0.35), radius: 12, y: 8)
            .rotationEffect(.degrees(-11)).position( // grid: ok positions in artwork, relative to its canvas
              x: geo.size.width * points[ix].x, y: geo.size.height * points[ix].y)
        }
        LinearGradient(
          colors: [.black.opacity(0.44), .clear], startPoint: .bottom, endPoint: .center)
        VStack(alignment: .leading, spacing: 4) {
          Text(L("APP COLLECTION")).font(.caption.bold()).tracking(1.2).foregroundStyle(
            .white.opacity(0.8))
          Text(L("Creative studio")).font(
            .system(size: strip ? 24 : expanded ? 48 : 34, weight: .bold)
          ).tracking(-1.2)
          if !strip {
            Text(L("Drawing, photography and design.")).font(.body).foregroundStyle(
              .white.opacity(0.9))
          }
        }.padding(strip ? 16 : 24).foregroundStyle(.white)
      }.frame(width: geo.size.width, height: geo.size.height).clipShape(
        RoundedRectangle(cornerRadius: StoreStyle.corner))
    }
  }
}

private struct FeatureApp: View {
  let item: StoreApp
  @Bindable var model: Model
  @State private var origin = CGRect.zero
  var body: some View {
    Button {
      model.detail(item, from: origin)
    } label: {
      GeometryReader { geo in
        ZStack(alignment: .bottomLeading) {
          Color(red: 0.16, green: 0.30, blue: 0.42)
          ZStack {
            // Keep the publisher's standard rendition visible while its large version loads.
            CatalogImage(url:item.ipadScreenshotUrls?.first ?? item.screenshotUrls?.first ?? item.artwork) { phase in
              if let img = phase.image { img.resizable().scaledToFill() } else { Color.clear }
            }
            CatalogImage(url:item.featureArt) { phase in
              if let img = phase.image { img.resizable().scaledToFill() } else { Color.clear }
            }
          }.frame(width:geo.size.width,height:geo.size.height).clipped()
          LinearGradient(
            stops: [
              .init(color: .clear, location: 0.1),
              .init(color: .black.opacity(0.12), location: 0.42),
              .init(color: .black.opacity(0.85), location: 1),
            ], startPoint: .top, endPoint: .bottom)
          VStack(alignment: .leading, spacing: 8) {
            Text(L(item.id == Catalog.spotlightID ? "GAME SPOTLIGHT" : "APP SPOTLIGHT")).font(
              .caption.bold()
            ).tracking(1.4)
            Text(item.trackName).font(
              .system(size: min(52, max(32, geo.size.width * 0.065)), weight: .bold)
            ).tracking(-1.6).lineLimit(2)
            HStack(spacing: 8) {
              Artwork(item: item, size: 32)
              Text(item.artistName).font(.headline)
              Spacer()
              Image(systemName: "arrow.up.right").font(.headline).padding(8).background(
                .white.opacity(0.20), in: Circle())
            }
          }.foregroundStyle(.white).padding(24)
        }.frame(width: geo.size.width, height: geo.size.height).clipShape(
          RoundedRectangle(cornerRadius: StoreStyle.corner))
      }
    }.buttonStyle(EditorialButton()).accessibilityLabel(item.trackName)
      .task(id:item.id) { await prepareProductArt(item) }
      .onGeometryChange(for: CGRect.self) {
        $0.frame(in: .named(StoreStyle.window))
      } action: {
        origin = $0
      }
  }
}

extension StoreApp {
  fileprivate var featureArt: URL {
    guard let original = ipadScreenshotUrls?.first ?? screenshotUrls?.first else { return artwork }
    // Ask Apple's artwork service for a larger rendition of the same publisher image.
    guard original.host?.hasSuffix(".mzstatic.com") == true,
      original.lastPathComponent.contains("bb.")
    else { return original }
    return original.deletingLastPathComponent().appending(
      path: "1600x1200bb." + original.pathExtension)
  }
}

struct SearchCard: View {
  let item: StoreApp
  @Bindable var model: Model
  @State private var origin = CGRect.zero
  var body: some View {
    Button {
      model.detail(item, from: origin)
    } label: {
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 12) {
          Artwork(item: item, size: 56)
          VStack(alignment: .leading, spacing: 4) {
            Text(item.trackName).font(.headline).lineLimit(2)
            Text(item.artistName).font(.callout).foregroundStyle(.secondary).lineLimit(1)
          }
          Spacer(minLength: 0)
          Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
        }
        PublisherCover(item: item).aspectRatio(1.85, contentMode: .fit)
          .clipShape(RoundedRectangle(cornerRadius: 12))

      }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.38), in: RoundedRectangle(cornerRadius: 16))
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }.buttonStyle(EditorialButton()).accessibilityLabel(item.trackName)
      .onGeometryChange(for: CGRect.self) {
        $0.frame(in: .named(StoreStyle.window))
      } action: {
        origin = $0
      }
      .contextMenu {
        Button(L(model.library.watchlist.contains { $0.id == item.id } ? "Remove from watchlist" : "Save to watchlist")) { model.bookmark(item) }
        Button(L("View App")) { model.detail(item, from: origin) }
        Button(L("Download IPA")) { model.start(item) }
      }
  }
}
