import AppKit
import AppdeckKit
import SwiftUI
import UniformTypeIdentifiers

extension Model {
  func chooseDownloadFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.directoryURL = directory
    panel.prompt = L("Choose folder")
    guard panel.runModal() == .OK, let url = panel.url else { return }
    downloadFolder = url
    UserDefaults.standard.set(url, forKey: "downloadDirectory")
    selectedExport = nil
    refreshFiles()
  }

  func restoreLibrary() {
    do {
      library =
        try LocalStore.read(
          StoreLibrary.self, from: LocalStore.directory.appending(path: "library.json"))
        ?? StoreLibrary()
    } catch { problem = error.localizedDescription }
  }

  func bookmark(_ item: StoreApp) {
    var updated = library
    updated.toggle(item)
    saveLibrary(updated)
  }

  func observe(_ apps: [StoreApp], region: String) {
    var updated = library
    var changed = false
    for app in apps {
      if region == country, updated.updateBookmark(app) { changed = true }
      if updated.observe(app, region: region) { changed = true }
    }
    if changed { saveLibrary(updated) }
  }

  private func saveLibrary(_ updated: StoreLibrary) {
    do {
      try LocalStore.write(updated, to: LocalStore.directory.appending(path: "library.json"))
      library = updated
    } catch { problem = error.localizedDescription }
  }

  func refreshWatchlist() async {
    let region = country
    let ids = library.watchlist.map(\.id)
    guard !ids.isEmpty else { return }
    // Batch public lookups to observe saved apps at current Store prices.
    for offset in stride(from: 0, to: ids.count, by: 100) {
      guard !Task.isCancelled, region == country else { return }
      let batch = Array(ids[offset..<min(offset + 100, ids.count)])
      if let apps = try? await Catalog.lookup(
        ids: batch, country: region, language: InterfaceLanguage.current), !Task.isCancelled
      {
        observe(apps, region: region)
      }
    }
  }

  func storeVersions(_ item: StoreApp) async throws -> [StoreVersion] {
    if let cached = versionsCache[item.id] { return cached }
    let rows = try await StoreVersions.load(storeID: item.id)
    versionsCache[item.id] = rows
    return rows
  }

  func restoreQueue() {
    do {
      queue = try LocalStore.read([TransferJob].self, from: queueFile) ?? []
      let completed = queue.filter {
        TransferJournal.published($0.id, directory: $0.destination) != nil
      }
      for job in completed {
        if let app = job.app, let url = TransferJournal.published(job.id, directory: job.destination),
          let file = ArchiveFile(url) { archiveLibrary.remember(app, for: file) }
      }
      queue.removeAll { job in completed.contains { $0.id == job.id } }
      for index in queue.indices where queue[index].state == .running {
        queue[index].state = .waiting
      }
      if saveQueue() { for job in completed { TransferJournal.clear(job.id) } }
      queuePaused = queue.contains { $0.state == .waiting }
    } catch { problem = error.localizedDescription }
  }

  private var queueFile: URL { LocalStore.directory.appending(path: "transfer-queue.json") }
  @discardableResult private func saveQueue() -> Bool {
    do {
      try LocalStore.write(queue, to: queueFile)
      return true
    } catch {
      problem = error.localizedDescription
      return false
    }
  }

  func start(_ item: StoreApp, platform: ExportPlatform = .automatic, version: StoreVersion? = nil)
  {
    guard !toolBusy else { return }
    if platform.requiresFile {
      importIPAs(platform: platform)
      return
    }
    guard FileManager.default.isExecutableFile(atPath: Tool.installed.path) else {
      showWizard(.tool)
      return
    }
    setup = Setup.read()
    guard setup == .ready, let account = AccountProfile.read() else {
      showWizard(setup == .accountMissing ? .account : .credential)
      return
    }
    enqueue(
      TransferJob(
        id: UUID(), app: item, source: nil, destination: directory, storefront: country,
        account: account.ledgerKey, platform: platform, version: version))
  }

  func importIPAs(platform: ExportPlatform = .automatic) {
    let picker = NSOpenPanel()
    picker.allowedContentTypes = [UTType(filenameExtension: "ipa") ?? .archive]
    picker.allowsMultipleSelection = true
    picker.prompt = L("Import IPAs")
    guard picker.runModal() == .OK else { return }
    addLocalFiles(picker.urls, platform: platform)
  }

  func addLocalFiles(_ urls: [URL], platform: ExportPlatform = .automatic) {
    for url in urls where url.isFileURL && url.pathExtension.lowercased() == "ipa" {
      enqueue(
        TransferJob(
          id: UUID(), app: nil, source: url, destination: directory, storefront: country,
          account: nil, platform: platform, version: nil))
    }
  }

  private func enqueue(_ job: TransferJob) {
    queue.append(job)
    guard saveQueue() else {
      queue.removeLast()
      return
    }
    problem = nil
    select(.downloads)
    runNext()
  }

  func stopForTermination() {
    closing = true
    queuePaused = true
    for worker in workers.values { worker.cancel() }
    for index in queue.indices where queue[index].state == .running { queue[index].state = .waiting }
    if !workers.isEmpty { saveQueue() }
    clearIPAPreview()
    cancelSignIn()
  }

  func toggleQueue() {
    queuePaused.toggle()
    if !queuePaused { runNext() }
  }

  func removeJob(_ id: UUID) {
    if let worker = workers[id] {
      worker.cancel()
      return
    }
    queue.removeAll { $0.id == id }
    saveQueue()
  }

  func retryJob(_ id: UUID) {
    guard let index = queue.firstIndex(where: { $0.id == id && $0.state == .failed }) else {
      return
    }
    queue[index].state = .waiting
    queue[index].error = nil
    saveQueue()
    runNext()
  }

  func runNext() {
    guard !closing, !queuePaused, !toolBusy else { return }
    let occupied = Set(queue.filter { workers[$0.id] != nil }.map(\.lane))
    let waiting = queue.filter { $0.state == .waiting }.map { (id: $0.id, lane: $0.lane) }
    for id in TransferLane.next(waiting: waiting, active: occupied) {
      guard !queuePaused, let index = queue.firstIndex(where: { $0.id == id }) else { return }
      runJob(at: index)
    }
  }

  private func runJob(at index: Int) {
    let job = queue[index]
    queue[index].state = .running
    guard saveQueue() else {
      queue[index].state = .waiting
      queuePaused = true
      return
    }
    activities[job.id] = TransferActivity(stage: job.lane == .store ? .preparing : .inspecting)
    workers[job.id] = Task {
      do {
        guard FileManager.default.isExecutableFile(atPath: Tool.installed.path) else {
          throw AppError(L("Install ipadecrypt to run this job."))
        }
        if job.lane == .store {
          guard let account = AccountProfile.read(requiringSession: true), account.ledgerKey == job.account else {
            throw AppError(L("This job belongs to another Apple Account."))
          }
        }
        let url = try await Transfer.export(
          id: job.app?.id ?? 0, name: job.title, directory: job.destination,
          country: job.storefront, platform: job.platform, source: job.source, version: job.version,
          expectedBytes: job.expectedBytes, jobID: job.id, runner: Runner()
        ) { [self] line in
          Task { @MainActor in
            self.activities[job.id]?.receive(line, local: job.source != nil)
          }
        }
        if let app = job.app, let file = ArchiveFile(url) { archiveLibrary.remember(app, for: file) }
        queue.removeAll { $0.id == job.id }
        if directory == job.destination {
          refreshFiles()
          selectedExport = url
        }
      } catch is CancellationError {
        if closing { return }
        queue.removeAll { $0.id == job.id }
      } catch {
        if let index = queue.firstIndex(where: { $0.id == job.id }) {
          queue[index].state = .failed
          queue[index].error = error.localizedDescription
        }
      }
      if saveQueue() { TransferJournal.clear(job.id) } else { queuePaused = true }
      workers[job.id] = nil
      activities[job.id] = nil
      runNext()
    }
  }
}
