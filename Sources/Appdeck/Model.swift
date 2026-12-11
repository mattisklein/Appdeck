import AppKit
import AppdeckKit
import Contacts
import SwiftUI
import UniformTypeIdentifiers

enum Page: String, CaseIterable, Identifiable {
  case discover = "Discover"
  case charts = "Top Charts"
  case downloads = "Downloads"
  case watchlist = "Watchlist"
  var id: Self { self }
  var symbol: String {
    switch self {
    case .discover: "safari.fill"
    case .charts: "chart.bar.fill"
    case .watchlist: "bookmark"
    case .downloads: "arrow.down.circle.fill"
    }
  }
}
enum Destination: Hashable {
  case product(StoreApp)
  case studio
}
enum Panel: String, Identifiable {
  case setup, account
  var id: Self { self }
}
enum WizardStep: Int, CaseIterable { case welcome, tool, account, credential, finish }

@Observable @MainActor
final class Model {
  var page = Page.discover
  var path = [Destination]()
  var previewIndex: Int?
  var productOrigin = CGRect.zero
  var collectionOrigin = CGRect.zero
  var spotlight: StoreApp?
  var panel: Panel?
  var wizard = WizardStep.welcome
  var query = ""
  var paid = false
  var results = [StoreApp]()
  var studio = [StoreApp]()
  var loading = true
  var storeError: String?
  var showingSavedChart = false
  var studioError: String?
  var studioLoading = true
  var release: Release?
  var localVersion: String?
  var toolBusy = false
  var toolError: String?
  var setup = Setup.read()
  var profile = AccountProfile.read(requiringSession: true)
  var identity: AccountIdentity?
  private var personalCard: AccountIdentity?
  private var personalCardTask: Task<Void, Never>?
  var accountDisplayName: String {
    if let name = identity?.displayName, !name.isEmpty { return name }
    return L("Apple Account")
  }
  var library = StoreLibrary()
  var accountMessage: String?
  var signEvent: StoreSignIn.Event?
  var devices = [USBDevice]()
  var deviceName: String?
  var deviceSSHService: USBSSHService?
  var suggestedDeviceUser: String { deviceSSHService?.suggestedUser ?? "mobile" }
  var deviceProgress: String?
  var connectionRequest: DeviceConnection.Request?
  var connectionMessage: String?
  var bootstrapUser = "root"
  var deviceSessionActive: Bool { login.isDeviceSetup }
  var queue = [TransferJob]()
  var queuePaused = false
  var activities = [UUID: TransferActivity]()
  let archiveLibrary = ArchiveLibrary()
  var current: TransferJob? { queue.first { $0.state == .running } }
  var selectedExport: URL?
  var quickLookURL: URL?
  var inspectionTask: Task<Void, Never>?
  var previewDirectory: URL?
  var versionsCache = [Int: [StoreVersion]]()
  var downloadFolder: URL? = UserDefaults.standard.url(forKey: "downloadDirectory")
  var problem: String?
  var exports = [ArchiveFile]()
  var language = UserDefaults.standard.string(forKey: "interfaceLanguage") ?? "system" {
    didSet { UserDefaults.standard.set(language, forKey: "interfaceLanguage") }
  }
  var country = UserDefaults.standard.string(forKey: "storeCountry") ?? "de" {
    didSet { UserDefaults.standard.set(country, forKey: "storeCountry") }
  }
  var directory: URL {
    downloadFolder ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].appending(
      path: "Appdeck")
  }
  var catalogKey: [String] { [query, String(paid), country, language] }
  var closing = false
  @ObservationIgnored var workers = [UUID: Task<Void, Never>]()
  private struct SavedChart: Codable {
    let date: Date
    let apps: [StoreApp]
  }
  private let chartDirectory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[
    0
  ].appending(path: "Appdeck/Charts")
  private var studioCache = [String: [StoreApp]]()
  private let login = StoreSignIn()
  private let connection = DeviceConnection()
  private var deviceTask: Task<Void, Never>?
  private var devicePort: Int?
  private var deviceRun = UUID()
  private var request = UUID()
  private var presentedIntro = false

  func launch() async {
    await inspect()
    refreshFiles()
    guard !presentedIntro else { return }
    presentedIntro = true
    restoreLibrary()
    restoreQueue()
    if ProcessInfo.processInfo.arguments.contains("--show-account-setup") {
      showWizard(localVersion == nil ? .tool : .account)
      return
    }
    if !UserDefaults.standard.bool(forKey: "seenWelcomeV2") { showWizard(.welcome) }
  }
  func select(_ page: Page) {
    previewIndex = nil
    self.page = page
    path.removeAll()
    query = ""
  }
  func detail(_ item: StoreApp, from origin: CGRect) {
    previewIndex = nil
    productOrigin = origin
    path.append(.product(item))
  }
  func openCollection(from origin: CGRect) {
    collectionOrigin = origin
    path.append(.studio)
  }
  var product: StoreApp? {
    if case .product(let app) = path.last { return app }
    return nil
  }
  func back() {
    if previewIndex != nil { previewIndex = nil } else if !path.isEmpty { path.removeLast() }
  }
  func charts(paid: Bool) {
    select(.charts)
    self.paid = paid
  }

  func load(force: Bool = false) async {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let fullChart = page == .charts
    let paidChart = fullChart && paid
    let region = country
    let lang = InterfaceLanguage.current
    let cacheFile: URL? =
      term.isEmpty && region.count == 2 && region.utf8.allSatisfy({ (97...122).contains($0) })
      ? chartDirectory.appending(
        path: "\(region)-\(lang)-\(paidChart ? "paid" : "free")\(fullChart ? "-100" : "").json")
      : nil
    let token = UUID()
    request = token
    storeError = nil
    showingSavedChart = false
    var cached: SavedChart?
    if let cacheFile, let bytes = try? Data(contentsOf: cacheFile),
      let chart = try? JSONDecoder().decode(SavedChart.self, from: bytes),
      !chart.apps.isEmpty, Date().timeIntervalSince(chart.date) < 48 * 3600
    {
      cached = chart
    }
    results = cached?.apps ?? []
    loading = cached == nil
    if !force, let cached, Date().timeIntervalSince(cached.date) < 900 { return }
    do {
      if !term.isEmpty { try await Task.sleep(for: .milliseconds(280)) }
      let items = try await Catalog.apps(
        query: term, paid: paidChart, country: region, language: lang, fullChart: fullChart)
      try Task.checkCancellation()
      guard token == request else { return }
      if let cacheFile, !items.isEmpty {
        try? FileManager.default.createDirectory(
          at: chartDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(SavedChart(date: Date(), apps: items)).write(
          to: cacheFile, options: .atomic)
      }
      results = items
      loading = false
    } catch {
      guard !Task.isCancelled, token == request else { return }
      if cached != nil {
        showingSavedChart = true
      } else {
        results = []
        storeError = error.localizedDescription
      }
      loading = false
    }
  }

  func loadStudio() async {
    let key = country + InterfaceLanguage.current
    studioError = nil
    studioLoading = true
    defer { if key == country + InterfaceLanguage.current { studioLoading = false } }
    if let cached = studioCache[key] {
      spotlight = cached.first { $0.id == Catalog.spotlightID }
      studio = cached.filter { $0.id != Catalog.spotlightID }
      return
    }
    studio = []
    spotlight = nil
    do {
      let items = try await Catalog.lookup(
        ids: [Catalog.spotlightID] + Catalog.studioIDs, country: country,
        language: InterfaceLanguage.current)
      try Task.checkCancellation()
      guard key == country + InterfaceLanguage.current else { return }
      spotlight = items.first { $0.id == Catalog.spotlightID }
      studio = items.filter { $0.id != Catalog.spotlightID }
      studioCache[key] = items
    } catch {
      if !Task.isCancelled, key == country + InterfaceLanguage.current {
        studioError = error.localizedDescription
      }
    }
  }
  func inspect() async {
    setup = Setup.read()
    let currentProfile = AccountProfile.read(requiringSession: true)
    if currentProfile != profile {
      personalCardTask?.cancel()
      personalCardTask = nil
      personalCard = nil
    }
    profile = currentProfile
    updateIdentity()
    refreshPersonalCard(requestAccess: false)
    localVersion = try? await Tool.version()
  }
  func checkRelease() async {
    guard !toolBusy else { return }
    toolBusy = true
    defer { toolBusy = false; runNext() }
    toolError = nil
    await inspect()
    do { release = try await Tool.latest() } catch {
      release = nil
      toolError = error.localizedDescription
    }
  }
  var hasUpdate: Bool {
    guard let release else { return false }
    guard let localVersion else { return true }
    let stable = localVersion.split(separator: "-").first.map(String.init) ?? localVersion
    return release.tag_name.compare(stable, options: .numeric) == .orderedDescending
      || (release.tag_name == stable && stable != localVersion)
  }
  func install() async {
    guard let release, hasUpdate, !toolBusy, current == nil else { return }
    toolBusy = true
    defer { toolBusy = false; runNext() }
    toolError = nil
    do {
      try await Tool.install(release)
      await inspect()
    } catch { toolError = error.localizedDescription }
  }
  func showWizard(_ step: WizardStep) {
    cancelSignIn()
    wizard = step
    accountMessage = nil
    panel = .setup
  }
  func cancelSignIn() {
    deviceRun = UUID()
    deviceTask?.cancel()
    deviceTask = nil
    connection.cancel()
    connectionRequest = nil
    connectionMessage = nil
    bootstrapUser = "root"
    devicePort = nil
    deviceProgress = nil
    deviceName = nil
    deviceSSHService = nil
    devices = []
    login.cancel()
    signEvent = nil
  }
  func closePanel() {
    if panel == .setup { UserDefaults.standard.set(true, forKey: "seenWelcomeV2") }
    cancelSignIn()
    panel = nil
  }
  func beginSignIn() {
    cancelSignIn()
    accountMessage = nil
    signEvent = .working
    do {
      let port = setup == .ready ? nil : try USBTunnel.availablePort()
      devicePort = port
      try login.begin(devicePort: port) { [weak self] event in
        guard let self else { return }
        self.signEvent = event
        switch event {
        case .complete:
          self.setup = Setup.read()
          self.profile = AccountProfile.read(requiringSession: true)
          self.updateIdentity()
          self.refreshPersonalCard(requestAccess: true)
          self.signEvent = nil
          if self.panel == .setup {
            self.wizard = self.setup == .ready ? .finish : .credential
          }
        case .device(.identifier):
          self.wizard = .credential
          self.findDevice()
        case .device:
          self.deviceProgress = nil
        case .minting:
          self.deviceProgress = L("Creating your account key… Keep the device connected.")
        case .ready:
          self.setup = Setup.read()
          self.connection.cancel()
          self.deviceProgress = nil
          if self.setup == .ready && self.panel == .setup { self.wizard = .finish }
        case .failed:
          self.deviceTask?.cancel()
          self.deviceTask = nil
          self.connection.cancel()
          self.connectionRequest = nil
          self.connectionMessage = nil
          self.deviceProgress = nil
        default: break
        }
      }
    } catch { signEvent = .failed(error.localizedDescription) }
  }
  func submit(_ value: String) {
    do { try login.send(value) } catch {
      cancelSignIn()
      signEvent = .failed(error.localizedDescription)
    }
  }

  func beginDeviceSetup() {
    wizard = .account
    beginSignIn()
  }

  private func findDevice() {
    deviceTask?.cancel()
    let run = deviceRun
    deviceTask = Task { [weak self] in
      guard let self else { return }
      do {
        if !USBTools.installed {
          self.deviceProgress = L("Installing USB connection tools…")
          try await USBTools.install()
        }
        try Task.checkCancellation()
        guard self.deviceRun == run else { return }
        self.deviceProgress = L("Connect and unlock your iPhone or iPad. Waiting for USB…")
        while !Task.isCancelled, self.deviceRun == run {
          let found = try await USBTools.connected()
          try Task.checkCancellation()
          guard self.deviceRun == run else { return }
          self.devices = found
          if let only = found.first, found.count == 1 {
            self.connectDevice(only, run: run)
            return
          }
          if found.count > 1 {
            self.deviceProgress = L("Choose the device to use for setup.")
          } else {
            self.deviceProgress = L("Connect and unlock your iPhone or iPad. Waiting for USB…")
          }
          try await Task.sleep(for: .seconds(2))
        }
      } catch is CancellationError {} catch {
        guard self.deviceRun == run else { return }
        self.cancelSignIn()
        self.signEvent = .failed(error.localizedDescription)
      }
    }
  }

  func chooseDevice(_ device: USBDevice) {
    guard devices.contains(device), signEvent == .device(.identifier) else { return }
    deviceTask?.cancel()
    connectDevice(device, run: deviceRun)
  }

  func submitDeviceConnection(_ answer: String) {
    switch connectionRequest {
    case .bootstrapLogin:
      connection.submitBootstrap(
        user: bootstrapUser.trimmingCharacters(in: .whitespacesAndNewlines), password: answer)
    case .port:
      if let port = Int(answer), (1...65535).contains(port) { connection.submitPort(port) }
    case nil: break
    }
  }

  func specifyDevicePort() { connection.requestPort() }

  private func connectDevice(_ device: USBDevice, run: UUID) {
    guard let devicePort, run == deviceRun else { return }
    devices = []
    deviceName = device.name
    connection.begin(device: device, localPort: devicePort) { [weak self] event in
      guard let self, self.deviceRun == run else { return }
      self.connectionRequest = nil
      self.connectionMessage = nil
      switch event {
      case .connecting:
        self.deviceProgress = L("Opening the USB SSH tunnel…")
      case .checkingConfiguration:
        self.deviceProgress = L("Checking the device’s OpenSSH configuration…")
      case .needs(let request, let message):
        self.connectionRequest = request
        self.connectionMessage = message
        self.deviceProgress = nil
      case .ready(let service):
        self.deviceSSHService = service
        self.deviceProgress = L("Connecting to your device…")
        self.submit(device.id)
      case .failed(let reason):
        self.cancelSignIn()
        self.signEvent = .failed(reason)
      }
    }
  }
  private func updateIdentity() {
    identity = profile.flatMap {
      AccountIdentity.resolved(saved: .read(for: $0), personalCard: personalCard)
    }
  }

  func refreshPersonalCard(requestAccess: Bool) {
    guard let profile, !profile.email.isEmpty, personalCardTask == nil else { return }
    let status = CNContactStore.authorizationStatus(for: .contacts)
    if status == .notDetermined && !requestAccess { return }
    personalCardTask = Task { [weak self] in
      let card = await AccountIdentity.personalCard(
        email: profile.email, requestAccess: requestAccess)
      guard let self, !Task.isCancelled, self.profile == profile else { return }
      self.personalCard = card
      self.updateIdentity()
      self.personalCardTask = nil
    }
  }

  func savePastedKey(_ text: String, replace: Bool) -> Bool {
    guard let profile else { return false }
    do {
      try profile.saveCredential(AccountProfile.credentialBytes(text), replace: replace)
      setup = Setup.read()
      guard setup == .ready else { throw AppError(L("Could not import the credential.")) }
      accountMessage = nil
      wizard = .finish
      return true
    } catch {
      accountMessage = error.localizedDescription
      return false
    }
  }

  func importKey(replace: Bool = false) async {
    guard let profile else { return }
    let picker = NSOpenPanel()
    picker.canChooseDirectories = true
    picker.canChooseFiles = false
    picker.showsHiddenFiles = true
    picker.prompt = L("Import")
    picker.message = L(
      "Select the ipadecrypt backup folder containing config.json and credentials.")
    guard picker.runModal() == .OK, let url = picker.url else { return }
    do {
      try profile.importCredential(url, replace: replace)
      await inspect()
      if setup == .ready { wizard = .finish }
      accountMessage = nil
    } catch { accountMessage = error.localizedDescription }
  }
  func refreshFiles() {
    let urls = (try? FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
    exports = urls.compactMap(ArchiveFile.init).sorted {
      if $0.modified != $1.modified { return $0.modified > $1.modified }
      return $0.url.lastPathComponent < $1.url.lastPathComponent
    }
    if let selectedExport, !exports.contains(where: { $0.url == selectedExport }) {
      self.selectedExport = nil
    }
  }

  func trash(_ file: ArchiveFile) {
    do {
      guard exports.contains(file) else { return }
      try file.moveToTrash(in: directory)
      if selectedExport == file.url { clearIPAPreview() }
      archiveLibrary.forget(file)
    } catch { problem = error.localizedDescription }
    refreshFiles()
  }
}
