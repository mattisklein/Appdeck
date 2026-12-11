import Foundation
import ImageIO

public enum ImageThumbnail {
  public static func decode(_ data: Data, maximum: Int, pngOnly: Bool = false) -> CGImage? {
    guard
      let source = CGImageSourceCreateWithData(
        data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
      let type = CGImageSourceGetType(source) as String?,
      (pngOnly
        ? ["public.png"]
        : ["public.png", "public.jpeg", "org.webmproject.webp", "public.heic", "public.avif"])
        .contains(type),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = properties[kCGImagePropertyPixelWidth] as? Int,
      let height = properties[kCGImagePropertyPixelHeight] as? Int,
      (1...32768).contains(width), (1...32768).contains(height), width * height <= 90_000_000
    else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: maximum,
      kCGImageSourceShouldCacheImmediately: true,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
  }

  static func iconPNG(_ data: Data) -> Data? {
    guard let image = decode(data, maximum: 160) else { return nil }
    let buffer = NSMutableData()
    guard let target = CGImageDestinationCreateWithData(buffer, "public.png" as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(target, image, nil)
    return CGImageDestinationFinalize(target) ? buffer as Data : nil
  }
}
