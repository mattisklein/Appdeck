import AppKit
import AppdeckKit
import SwiftUI

/// The row, feature and product page share decoded artwork during a navigation transition.
@MainActor
final class StoreImages {
  static let shared = StoreImages()
  let images = NSCache<NSURL, NSImage>()
  private var pending = [URL: Task<NSImage, Error>]()
  init() { images.totalCostLimit = 72 * 1024 * 1024 }
  func image(for url: URL) async throws -> NSImage {
    if let image = images.object(forKey: url as NSURL) { return image }
    if let task = pending[url] { return try await task.value }
    let task = Task {
      let cg = try await Task.detached(priority: .utility) {
        let (bytes, code) = try await PublicHTTP.read(URLRequest(url: url), endpoint: .artwork, limit: 12 * 1024 * 1024)
        guard code == 200, let cg = ImageThumbnail.decode(bytes, maximum: 3072) else {
          throw URLError(.cannotDecodeContentData)
        }
        return cg
      }.value
      let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
      images.setObject(image, forKey: url as NSURL, cost: cg.bytesPerRow * cg.height)
      return image
    }
    pending[url] = task
    defer { pending[url] = nil }
    return try await task.value
  }
}

struct CatalogImage<Content: View>: View {
  let url: URL?
  var fallback: URL? = nil
  @ViewBuilder let content: (AsyncImagePhase) -> Content
  @State private var displayedURL: URL?
  @State private var phase = AsyncImagePhase.empty
  @State private var thumbnail: (url: URL, image: Image)?

  var body: some View {
    ZStack { content(current) }
      .task(id: fallback) {
        guard let fallback, let url, fallback != url,
          StoreImages.shared.images.object(forKey: url as NSURL) == nil,
          let preview = try? await StoreImages.shared.image(for: fallback), !Task.isCancelled
        else { return }
        thumbnail = (fallback, Image(nsImage: preview))
      }
      .task(id: url) {
        guard let url else { return }
        do {
          let image: NSImage
          do {
            image = try await StoreImages.shared.image(for: url)
          } catch {
            try Task.checkCancellation()
            guard let fallback, fallback != url else { throw error }
            image = try await StoreImages.shared.image(for: fallback)
          }
          try Task.checkCancellation()
          displayedURL = url
          phase = .success(Image(nsImage: image))
        } catch {
          guard !Task.isCancelled else { return }
          displayedURL = url
          phase = .failure(error)
        }
      }
  }
  private var current: AsyncImagePhase {
    if displayedURL == url, case .success = phase { return phase }
    for key in [url, fallback].compactMap({ $0 }) {
      if let image = StoreImages.shared.images.object(forKey: key as NSURL) {
        return .success(Image(nsImage: image))
      }
    }
    if let thumbnail, thumbnail.url == fallback { return .success(thumbnail.image) }
    return displayedURL == url ? phase : .empty
  }
}

@MainActor
func prepareProductArt(_ item: StoreApp) async {
  let previews =
    (item.screenshotUrls?.isEmpty == false ? item.screenshotUrls : item.ipadScreenshotUrls) ?? []
  // Warm only the first screen of the featured product.
  for url in [item.artwork] + Array(previews.prefix(2)) {
    guard !Task.isCancelled else { return }
    _ = try? await StoreImages.shared.image(for: url)
  }
}

@MainActor
func storeScreenshotRatio(_ url: URL, fallback: URL? = nil) -> CGFloat? {
  for key in [url, fallback].compactMap({ $0 }) {
    if let size = StoreImages.shared.images.object(forKey: key as NSURL)?.size, size.height > 0 {
      return size.width / size.height
    }
  }
  let dimensions = (fallback ?? url).deletingPathExtension().lastPathComponent.prefix {
    $0.isNumber || $0 == "x"
  }.split(separator: "x")
  guard dimensions.count == 2, let width = Double(dimensions[0]),
    let height = Double(dimensions[1]), width > 0, height > 0
  else { return nil }
  return width / height
}

func storeArtworkURL(_ url: URL, pixels: Int) -> URL {
  guard url.host?.hasSuffix(".mzstatic.com") == true, url.path.contains("/image/thumb/"),
    url.lastPathComponent.wholeMatch(of: /[0-9]+x[0-9]+bb\.(jpg|png|webp)/) != nil
  else { return url }
  return url.deletingLastPathComponent().appendingPathComponent("\(pixels)x\(pixels)bb." + url.pathExtension)
}
