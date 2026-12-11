import AppdeckKit
import SwiftUI

/// A publisher's landscape screenshot, a strip of phone screens, or their actual app artwork.
struct PublisherCover: View {
  let item: StoreApp
  var body: some View {
    GeometryReader { geo in
      let width = max(1, geo.size.width)
      let height = max(1, geo.size.height)
      let urls =
        (item.ipadScreenshotUrls?.isEmpty == false ? item.ipadScreenshotUrls : item.screenshotUrls)
        ?? []
      let landscape = urls.first { (storeScreenshotRatio($0) ?? 0) > 1.05 }
      ZStack {
        Rectangle().fill(.quaternary)
        CatalogImage(url: item.artworkUrl100) { phase in
          if let image = phase.image {
            image.resizable().scaledToFill().frame(width: width, height: height).clipped()
              .blur(radius: 24, opaque: true)
          }
        }
        if let landscape {
          CatalogImage(url: storeArtworkURL(landscape, pixels: 1200), fallback: landscape) {
            phase in
            if let image = phase.image {
              image.resizable().scaledToFill().frame(width: width, height: height).clipped()
            }
          }
        } else if !urls.isEmpty {
          HStack(spacing: 8) {
            ForEach(Array(urls.prefix(3).enumerated()), id: \.offset) { _, url in
              CatalogImage(url: storeArtworkURL(url, pixels: 600), fallback: url) { phase in
                if let image = phase.image {
                  image.resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 8))
                }
              }
            }
          }.padding(8)
        } else {
          Artwork(item: item, size: min(height * 0.68, width * 0.55)).shadow(
            color: .black.opacity(0.25), radius: 8, y: 4)
        }
      }.frame(width: width, height: height).clipped()
    }.accessibilityHidden(true)
  }
}
