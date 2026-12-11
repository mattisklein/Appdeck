import AppdeckKit
import SwiftUI

struct DiscoverShelves: View {
  @Bindable var model: Model
  let width: CGFloat
  let viewportHeight: CGFloat
  let excluded: Set<Int>
  private static let categories = [
    (6014, "Games"), (6008, "Photo & Video"), (6007, "Productivity"), (6011, "Music"),
    (6003, "Travel"), (6017, "Education"), (6027, "Graphics & Design"), (6013, "Health & Fitness"),
    (6016, "Entertainment"), (6005, "Social Networking"), (6012, "Lifestyle"), (6004, "Sports"),
    (6023, "Food & Drink"), (6009, "News"), (6018, "Books"), (6001, "Weather"),
    (6002, "Utilities"), (6010, "Navigation"), (6006, "Reference"), (6026, "Developer Tools"),
    (6024, "Shopping"), (6015, "Finance"), (6020, "Medical"), (6000, "Business"),
  ]
  private struct Shelf: Identifiable {
    let id: Int
    let name: String
    let apps: [StoreApp]
  }
  @State private var shelves = [Shelf]()
  @State private var cursor = 0
  @State private var loading = false
  @State private var error: String?
  @State private var retry = 0

  var body: some View {
    LazyVStack(alignment: .leading, spacing: 24) {
      ForEach(shelves) { shelf in
        let apps = shelf.apps.filter { !excluded.contains($0.id) }
        if !apps.isEmpty {
          VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: L(shelf.name))
            let pictures = featured(apps, in: shelf.id)
            let featuredIDs = Set(pictures.map(\.id))
            let columns = [GridItem(.adaptive(minimum: min(max(width, 1), 276)), spacing: 20)]
            if !pictures.isEmpty {
              LazyVGrid(columns: columns, spacing: 12) {
                ForEach(pictures) { SearchCard(item: $0, model: model) }
              }
            }
            LazyVGrid(columns: columns, spacing: 0) {
              ForEach(apps.filter { !featuredIDs.contains($0.id) }) { item in
                AppRow(item: item, subtitle: item.artistName, model: model)
              }
            }
          }
        }
      }
      if cursor < Self.categories.count {
        HStack {
          if let error {
            Label(error, systemImage: "wifi.exclamationmark").lineLimit(2)
            Button(L("Try Again")) {
              self.error = nil
              retry += 1
            }
          } else {
            if loading { ProgressView().controlSize(.small) }
            Button(L("More apps")) { retry += 1 }.disabled(loading)
          }
        }.font(.callout).frame(maxWidth: .infinity, minHeight: 44)
          .id(cursor)
          .onGeometryChange(for: Bool.self) { proxy in
            let rect = proxy.frame(in: .named(StoreStyle.canvas))
            return rect.maxY > 0 && rect.minY < viewportHeight + 100
          } action: { reached in
            if reached && !loading && error == nil { retry += 1 }
          }
      }
    }
    .task(id: retry) {
      // Preload the first category. Request more only as the viewport reaches the end.
      repeat {
        let start = cursor
        await loadNext()
        if cursor == start { return }
        await Task.yield()
      } while shelves.last?.apps.isEmpty == true && !Task.isCancelled
        && cursor < Self.categories.count && error == nil
    }
  }

  private func featured(_ apps: [StoreApp], in category: Int) -> [StoreApp] {
    guard [6008, 6003, 6017, 6027, 6016, 6023, 6018].contains(category) else { return [] }
    let columns = max(1, Int((width + 20) / 296))
    return Array(
      apps.filter {
        $0.ipadScreenshotUrls?.isEmpty == false || $0.screenshotUrls?.isEmpty == false
      }.prefix(columns))
  }

  private func loadNext() async {
    guard !loading, cursor < Self.categories.count else { return }
    loading = true
    defer { loading = false }
    let category = Self.categories[cursor]
    do {
      let matches = try await Catalog.apps(
        query: "", paid: false, country: model.country,
        language: InterfaceLanguage.current, genre: category.0)
      try Task.checkCancellation()
      var used = Set(shelves.flatMap { $0.apps.map(\.id) }).union(excluded)
      let apps = Array(matches.filter { used.insert($0.id).inserted }.prefix(12))
      shelves.append(Shelf(id: category.0, name: category.1, apps: apps))
      cursor += 1
    } catch {
      guard !Task.isCancelled else { return }
      self.error = error.localizedDescription
    }
  }
}
