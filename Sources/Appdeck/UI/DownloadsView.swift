import AppdeckKit
import QuickLook
import SwiftUI

extension URL {
  var abbreviatedPath: String { (path as NSString).abbreviatingWithTildeInPath }
}

struct DownloadsView: View {
  @Bindable var model: Model
  @State private var dropping = false

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text(L("Downloads")).font(StoreStyle.heading)
        Spacer()
        Button { model.importIPAs() } label: { Label(L("Import IPAs…"), systemImage: "doc.badge.plus") }
          .buttonStyle(.borderedProminent)
        Button {
          try? FileManager.default.createDirectory(at: model.directory, withIntermediateDirectories: true)
          NSWorkspace.shared.open(model.directory)
        } label: { Image(systemName: "folder") }
          .help(L("Show Folder")).accessibilityLabel(L("Show Folder"))
      }
      if !model.queue.isEmpty {
        HStack {
          Text(L("Queue")).font(StoreStyle.section)
          Text("\(model.queue.count)").monospacedDigit().foregroundStyle(.secondary)
          Spacer()
          Button(L(model.queuePaused ? "Resume queue" : "Pause queue")) { model.toggleQueue() }.buttonStyle(.link)
        }
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 8) {
            ForEach(model.queue) { job in TransferRow(job: job, model: model) }
          }
        }.frame(maxHeight: min(model.exports.isEmpty ? 460 : 258, CGFloat(model.queue.count) * 144))
      }
      if let problem = model.problem {
        Label(problem, systemImage: "exclamationmark.circle").font(.callout).textSelection(.enabled)
      }
      if !model.exports.isEmpty {
        HStack {
          Text(L("Saved IPAs")).font(StoreStyle.section)
          Text("\(model.exports.count)").monospacedDigit().foregroundStyle(.secondary)
          Spacer()
          Button {
            if let url = model.selectedExport { model.previewIPA(url) }
          } label: { Label(L("Quick Look"), systemImage: "eye") }.disabled(model.selectedExport == nil)
        }
        List(model.exports, selection: $model.selectedExport) { file in
          HStack(spacing: 12) {
            ArchiveLabel(library: model.archiveLibrary, file: file, fallback: file.url.deletingPathExtension().lastPathComponent,
              country: model.country)
            Spacer(minLength: 10)
            ViewThatFits(in: .horizontal) {
              VStack(alignment: .trailing, spacing: 4) {
                Text(byteCount(file.size)).font(.callout.monospacedDigit())
                Text(file.modified, format: .dateTime.day().month().year()).font(.caption).foregroundStyle(.secondary)
              }.fixedSize()
              EmptyView()
            }
            Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: { Image(systemName: "folder") }
              .buttonStyle(.borderless).accessibilityLabel(L("Show in Finder")).help(L("Show in Finder"))
            Button { model.trash(file) } label: { Image(systemName: "trash") }
              .buttonStyle(.borderless).accessibilityLabel(L("Move to Trash")).help(L("Move to Trash"))
          }
          .padding(.vertical, 8).tag(file.url).contentShape(Rectangle()).draggable(file.url)
          .onTapGesture(count: 2) { model.selectedExport = file.url; model.previewIPA(file.url) }
          .contextMenu {
            Button(L("Quick Look")) { model.selectedExport = file.url; model.previewIPA(file.url) }
            Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
            Divider()
            Button(L("Move to Trash"), role: .destructive) { model.trash(file) }
          }
        }
        .listStyle(.inset).clipShape(RoundedRectangle(cornerRadius: 12))
        .onDeleteCommand {
          if let file = model.exports.first(where: { $0.url == model.selectedExport }) { model.trash(file) }
        }
        .background {
          WindowKeys { key in
            guard key == 49, model.panel == nil, model.path.isEmpty, model.quickLookURL == nil,
              let url = model.selectedExport else { return false }
            model.previewIPA(url)
            return true
          }
        }
      } else if model.queue.isEmpty {
        ContentUnavailableView {
          Label(L("No downloads yet"), systemImage: "tray.and.arrow.down")
        } description: {
          Text(L("Drop an IPA here or choose an app from the catalog."))
        } actions: {
          Button(L("Discover Apps")) { model.select(.discover) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      } else { Spacer(minLength: 0) }
    }
    .padding(.horizontal, StoreStyle.margin).padding(.vertical, 16)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background {
      if dropping { RoundedRectangle(cornerRadius: 16).strokeBorder(.tint, lineWidth: 2).padding(4) }
    }
    .dropDestination(for: URL.self) { urls, _ in
      let archives = urls.filter { $0.isFileURL && $0.pathExtension.lowercased() == "ipa" }
      model.addLocalFiles(archives)
      return !archives.isEmpty
    } isTargeted: { dropping = $0 }
    .quickLookPreview($model.quickLookURL)
    .onChange(of: model.quickLookURL) { _, url in if url == nil { model.clearIPAPreview() } }
    .onDisappear { model.clearIPAPreview() }
  }
}

private struct TransferRow: View {
  let job: TransferJob
  @Bindable var model: Model

  var body: some View {
    let activity = model.activities[job.id]
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 12) {
        ArchiveLabel(library: model.archiveLibrary, file: job.source.flatMap(ArchiveFile.init),
          storeApp: job.app, fallback: job.title, country: job.storefront, compact: true)
        Spacer(minLength: 8)
        Text(activity.map { L($0.stage.rawValue) } ?? L(job.state == .failed ? "Failed" : "Queued"))
          .font(.callout.weight(.medium)).foregroundStyle(.secondary)
        if job.state == .failed { Button(L("Try Again")) { model.retryJob(job.id) } }
        Button { model.removeJob(job.id) } label: { Image(systemName: "xmark.circle") }
          .buttonStyle(.borderless).accessibilityLabel(L("Cancel")).help(L("Cancel"))
      }
      if let error = job.error { Text(error).font(.callout).foregroundStyle(.secondary).textSelection(.enabled) }
      if let activity {
        let metrics = activity.measurements
        if let total = metrics.total, activity.stage == .downloading {
          ProgressView(value: Double(metrics.received), total: Double(total))
        } else { ProgressView().progressViewStyle(.linear) }
        if activity.stage == .preparing {
          Text(L("Preparing a Store download can take a few minutes. The download will start automatically."))
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else {
          HStack {
            if let total = metrics.total { Text(byteCount(metrics.received) + " / " + byteCount(total)) }
            else if let size = job.expectedBytes { Text(byteCount(size)) }
            Spacer()
            if let speed = metrics.bytesPerSecond, activity.stage == .downloading {
              Text((speed / 1_000_000).formatted(.number.locale(Locale(identifier: InterfaceLanguage.current))
                .precision(.fractionLength(1))) + " MB/s")
            }
          }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
      }
    }.padding(12).background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
  }
}

private func byteCount(_ bytes: Int64) -> String {
  bytes.formatted(.byteCount(style: .file).locale(Locale(identifier: InterfaceLanguage.current)))
}
