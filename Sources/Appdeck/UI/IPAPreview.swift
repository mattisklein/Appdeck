import AppKit
import AppdeckKit
import SwiftUI

extension Model {
  func clearIPAPreview() {
    inspectionTask?.cancel()
    inspectionTask = nil
    quickLookURL = nil
    if let folder = previewDirectory {
      try? FileManager.default.removeItem(at: folder)
      previewDirectory = nil
    }
  }

  func previewIPA(_ url: URL) {
    clearIPAPreview()
    inspectionTask = Task {
      do {
        let details = try await IPAInspector.inspect(url)
        try Task.checkCancellation()
        let folder = FileManager.default.temporaryDirectory.appending(
          path: "Appdeck-Preview-" + UUID().uuidString)
        try FileManager.default.createDirectory(
          at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        previewDirectory = folder
        let file = folder.appending(path: url.deletingPathExtension().lastPathComponent + ".pdf")
        let page = InspectorPage(details: details, file: url.lastPathComponent)
          .environment(\.colorScheme, .light).environment(
            \.locale, Locale(identifier: InterfaceLanguage.current))
        let renderer = ImageRenderer(content: page)
        renderer.render { size, draw in
          var rect = CGRect(origin: .zero, size: size)
          guard let pdf = CGContext(file as CFURL, mediaBox: &rect, nil) else { return }
          pdf.beginPDFPage(nil)
          draw(pdf)
          pdf.endPDFPage()
          pdf.closePDF()
        }
        guard FileManager.default.fileExists(atPath: file.path) else {
          throw AppError(L("Preview unavailable"))
        }
        quickLookURL = file
      } catch is CancellationError {} catch {
        guard !Task.isCancelled else { return }
        clearIPAPreview()
        problem = error.localizedDescription
      }
    }
  }
}

private struct InspectorPage: View {
  let details: IPADetails
  let file: String
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 16) {
        if let data = details.icon, let image = NSImage(data: data) {
          Image(nsImage: image).resizable().frame(width: 64, height: 64).clipShape(
            RoundedRectangle(cornerRadius: 16))
        } else {
          Image(systemName: "doc.zipper").font(.system(size: 36)).foregroundStyle(.indigo)
            .frame(width: 64, height: 64).background(
              .indigo.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
        }
        VStack(alignment: .leading, spacing: 4) {
          Text(L("IPA Inspector")).font(.headline).foregroundStyle(.secondary)
          Text(details.name).font(.largeTitle.bold()).lineLimit(2)
        }
      }
      Divider()
      row("File", file)
      if let value = details.bundleID { row("Bundle ID", value) }
      if let value = details.version { row("Version", value) }
      if let value = details.build { row("Build", value) }
      if let value = details.minimumOS { row("Minimum OS", value) }
      if !details.platforms.isEmpty { row("Platforms", details.platforms.joined(separator: ", ")) }
      row(
        "Size",
        details.size.formatted(
          .byteCount(style: .file).locale(Locale(identifier: InterfaceLanguage.current))))
      if !details.extensions.isEmpty {
        row("Extensions", details.extensions.prefix(12).joined(separator: ", "))
      }
    }.padding(32).frame(width: 620, alignment: .leading).background(.white).foregroundStyle(.black)
  }
  private func row(_ key: String, _ value: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 16) {
      Text(L(key)).font(.body.weight(.medium)).frame(width: 112, alignment: .leading)
      Text(value).lineLimit(4)
    }
  }
}
