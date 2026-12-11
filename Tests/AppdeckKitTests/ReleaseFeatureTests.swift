import Foundation
import Testing

@testable import AppdeckKit

@Suite struct ReleaseFeatureTests {
  private func folder() throws -> URL {
    let path = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false)
    return path
  }

  private func archive(in root: URL) async throws -> URL {
    let app = root.appending(path: "Payload/Archive.app")
    try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
    let info: [String: Any] = [
      "CFBundleIdentifier": "example.archive", "CFBundleName": "Archive",
      "CFBundleShortVersionString": "1.2", "CFBundleVersion": "23", "UIDeviceFamily": [1, 2],
    ]
    let metadata: [String: Any] = ["softwareVersionExternalIdentifier": 44, "itemId": 999]
    for (values, file) in [
      (info, app.appending(path: "Info.plist")),
      (metadata, root.appending(path: "iTunesMetadata.plist")),
    ] {
      try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        .write(to: file)
    }
    let file = root.appending(path: "Source.ipa")
    let process = Process()
    process.currentDirectoryURL = root
    process.executableURL = URL(filePath: "/usr/bin/zip")
    process.arguments = ["-q", "-r", file.path, "Payload", "iTunesMetadata.plist"]
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
    return file
  }

  @Test func inspectImportAndVerifyHistoricalBuild() async throws {
    let root = try folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let input = try await archive(in: root)
    let details = try await IPAInspector.inspect(input)
    #expect(details.name == "Archive" && details.bundleID == "example.archive")
    #expect(details.platforms == ["iPhone", "iPad"] && details.expandedSize > 0)
    let tool = root.appending(path: "offline-fixture")
    let script = #"""
      #!/bin/sh
      set -eu
      test -d "$HOME" && test -d "$TMPDIR" && test "$1" = decrypt && test "$5" = --no-on-device
      if test "$2" = 999; then
        test -t 2 && test "$9" = --external-version-id && test "$#" -eq 10
        printf 'downloading IPA from App Store (1 MB / 2 MB)\r' >&2
        /bin/cp "$(dirname "$0")/Source.ipa" "$8"
      else
        test ! -t 2 && test -f "$2" && /bin/cp "$2" "$8"
      fi
      """#
    try Data(script.utf8).write(to: tool)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
    let destination = root.appending(path: "exports")
    let local = try await Transfer.export(
      id: 0, name: "Archive", directory: destination, tool: tool,
      source: input, runner: Runner()
    ) { _ in }
    #expect(local.lastPathComponent == "Source.ipa")
    let version = StoreVersion(id: "44", version: "1.2")
    let output = try await Transfer.export(
      id: 999, name: "Archive", directory: destination, tool: tool,
      version: version, runner: Runner()
    ) { _ in }
    #expect(output.lastPathComponent.contains("build-44"))
    for wrong in [StoreVersion(id: "45", version: "1.2"), StoreVersion(id: "44", version: "2.0")] {
      await #expect(throws: AppError.self) {
        try await Transfer.export(
          id: 999, name: "Archive", directory: destination, tool: tool,
          version: wrong, runner: Runner()
        ) { _ in }
      }
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: destination.path).count == 2)
  }

  @Test func importedArchivesHaveAnIndependentSlot() {
    let queue: [(id: Int, lane: TransferLane)] = [(1, .store), (2, .store), (3, .local), (4, .local)]
    #expect(TransferLane.next(waiting: queue, active: []) == [1, 3])
    #expect(TransferLane.next(waiting: queue, active: [.store]) == [3])
    #expect(TransferLane.next(waiting: queue, active: [.local]) == [1])
    #expect(TransferLane.next(waiting: queue, active: [.store, .local]).isEmpty)
  }

  @Test func trashRequiresTheSelectedFolderAndOriginalFile() throws {
    let root = try folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appending(path: "Example.ipa")
    try Data("old".utf8).write(to: file)
    let selected = try #require(ArchiveFile(file))
    #expect(throws: AppError.self) { try selected.moveToTrash(in: root.deletingLastPathComponent()) }
    try Data("replacement".utf8).write(to: file, options: .atomic)
    #expect(throws: AppError.self) { try selected.moveToTrash(in: root) }
    #expect(try Data(contentsOf: file) == Data("replacement".utf8))
  }

  @Test func recognisesDeclaredIPadArtworkAndArchiveIdentity() async throws {
    let root = try folder()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = try await archive(in: root)
    let app = root.appending(path: "Payload/Archive.app")
    let info: [String: Any] = ["CFBundleIdentifier": "example.archive", "CFBundleDisplayName": "Archive",
      "CFBundleIcons~ipad": ["CFBundlePrimaryIcon": ["CFBundleIconFiles": ["TabletIcon"]]]]
    try PropertyListSerialization.data(fromPropertyList: info, format: .binary, options: 0)
      .write(to: app.appending(path: "Info.plist"))
    let png = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jWTkAAAAASUVORK5CYII="))
    try png.write(to: app.appending(path: "TabletIcon@2x~ipad.png"))
    try FileManager.default.removeItem(at: file)
    let process = Process()
    process.currentDirectoryURL = root
    process.executableURL = URL(filePath: "/usr/bin/zip")
    process.arguments = ["-q", "-r", file.path, "Payload", "iTunesMetadata.plist"]
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
    let details = try await IPAInspector.inspect(file)
    #expect(details.name == "Archive")
    #expect(details.icon?.isEmpty == false)
  }

  @Test func processErrorsPreserveStandardCausesWithoutPublishingOutput() async throws {
    let cases: [(String, POSIXErrorCode)] = [
      ("Permission denied", .EACCES), ("No space left on device", .ENOSPC),
    ]
    for (message, code) in cases {
      do {
        _ = try await Runner().run(URL(filePath: "/bin/sh"),
          ["-c", #"echo "$1" >&2; exit 1"#, "test", message + " at private-marker"])
        Issue.record("The command unexpectedly succeeded")
      } catch let error as POSIXError {
        #expect(error.code == code)
        #expect(!error.localizedDescription.contains("private-marker"))
      }
    }
  }

  @Test func progressUsesMeasuredBytesAndResetsBetweenTotals() throws {
    var values = DownloadMeasurements()
    let observation1 = !values.receive("preparing archive", at: 0)
    #expect(observation1)
    let observation2 = values.receive("downloading IPA from App Store (1 MB / 4 MB)", at: 1)
    #expect(observation2)
    #expect(values.total == 4 * 1_048_576 && values.bytesPerSecond == nil)
    let observation3 = values.receive("downloading IPA from App Store (2 MB / 4 MB)", at: 2)
    #expect(observation3)
    #expect(values.received == 2 * 1_048_576 && values.bytesPerSecond == 1_048_576)
    let observation4 = values.receive("downloading IPA from App Store (0 B / 2 KB)", at: 3)
    #expect(observation4)
    #expect(values.bytesPerSecond == nil && values.total == 2048)
    let observation5 = !values.receive("downloading IPA from App Store (12 MB / 0 B)", at: 4)
    #expect(observation5)
    #expect(throws: AppError.self) {
      try StorageCheck.verify(destination: FileManager.default.temporaryDirectory, input: Int64.max)
    }
  }

  @Test func versionSchemasNormalizePositiveBuildIDs() throws {
    let raw = Data(
      #"[{"external_identifier":4,"bundle_version":"1.0"},{"external_identifier":"0005"},{"external_identifier":-1},{"external_identifier":""}]"#
        .utf8)
    let rows = try StoreVersions.parse(raw)
    #expect(rows.map(\.id) == ["4", "5"])
    #expect(rows.map(\.title) == ["1.0", "5"])
    #expect(
      try StoreVersions.parse(Data(#"{"data":[{"external_identifier":"5"}]}"#.utf8)).first?.id
        == "5")
  }

  @Test func watchlistAndObservedPricesPersistPrivately() throws {
    let base = try folder()
    defer { try? FileManager.default.removeItem(at: base) }
    let app = try JSONDecoder().decode(
      StoreApp.self,
      from: Data(
        #"{"trackId":1,"trackName":"Archive","artistName":"Publisher","artworkUrl100":"https://is1-ssl.mzstatic.com/image.jpg","price":3,"currency":"EUR"}"#
          .utf8))
    var library = StoreLibrary()
    library.toggle(app)
    let then = Date(timeIntervalSince1970: 1_700_000_000)
    let observation6 = library.observe(app, region: "de", date: then)
    #expect(observation6)
    let observation7 = !library.observe(app, region: "de", date: then)
    #expect(observation7)
    let observation8 = library.observe(app, region: "at", date: then)
    #expect(observation8)
    let observation9 = library.observe(app, region: "de", date: then.addingTimeInterval(86_400))
    #expect(observation9)
    let file = base.appending(path: "library.json")
    try LocalStore.write(library, to: file)
    let read = try #require(try LocalStore.read(StoreLibrary.self, from: file))
    #expect(read.watchlist.map(\.id) == [1] && read.prices[1]?.count == 3)
    let mode =
      try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
    #expect(mode?.intValue == 0o600)
    library.toggle(app)
    #expect(library.watchlist.isEmpty)
  }

  @Test func publicRequestsStayWithinTheirService() {
    #expect(
      PublicHTTP.Endpoint.artwork.allows(URL(string: "https://is1-ssl.mzstatic.com/image.jpg")))
    #expect(!PublicHTTP.Endpoint.artwork.allows(URL(string: "https://example.org/image.jpg")))
    #expect(
      !PublicHTTP.Endpoint.metadata("api.timbrd.com").allows(
        URL(string: "https://itunes.apple.com/lookup")))
    #expect(!PublicHTTP.Endpoint.release.allows(URL(fileURLWithPath: "/tmp/example")))
  }
}
