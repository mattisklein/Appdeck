import AppdeckKit
import SwiftUI

struct WatchlistView: View {
  @Bindable var model: Model
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        Text(L("Watchlist")).font(StoreStyle.heading)
        if model.library.watchlist.isEmpty {
          ContentUnavailableView {
            Label(L("Your watchlist is empty"), systemImage: "bookmark")
          } description: {
            Text(L("Save an app from its product page to find it here."))
          } actions: {
            Button(L("Discover Apps")) { model.select(.discover) }
          }.frame(maxWidth: .infinity, minHeight: 300)
        } else {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 20)], spacing: 24) {
            ForEach(model.library.watchlist) { item in
              SearchCard(item: item, model: model)
                .contextMenu { Button(L("Remove from watchlist")) { model.bookmark(item) } }
            }
          }
        }
      }.padding(.horizontal, StoreStyle.margin).padding(.vertical, 12).frame(
        maxWidth: .infinity, alignment: .leading)
    }.task(id: model.country) { await model.refreshWatchlist() }
  }
}
