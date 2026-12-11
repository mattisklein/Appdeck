import Foundation
import Testing

@testable import AppdeckKit

@Suite struct PlatformTests {
  @Test func verifiesDeviceFamilyAndEmbeddedWatchBeforePublishing() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let app = dir.appending(path: "Payload/Sketch.app")
    let watch = app.appending(path: "Watch/Sketch Watch.app")
    try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    func write(_ family: Int, _ platform: String, to app: URL) throws {
      let plist: [String: Any] = [
        "UIDeviceFamily": [family], "CFBundleSupportedPlatforms": [platform],
      ]
      try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        .write(to: app.appending(path: "Info.plist"))
    }
    let archive = dir.appending(path: "source.ipa")
    func zip() throws {
      let p = Process()
      p.currentDirectoryURL = dir
      p.executableURL = URL(filePath: "/usr/bin/zip")
      p.arguments = ["-qr", archive.path, "Payload"]
      try p.run()
      p.waitUntilExit()
      try #require(p.terminationStatus == 0)
    }
    try write(2, "iPhoneOS", to: app)
    try zip()
    try await ExportPlatform.pad.verify(archive: archive)
    await #expect(throws: AppError.self) { try await ExportPlatform.phone.verify(archive: archive) }
    await #expect(throws: AppError.self) { try await ExportPlatform.watch.verify(archive: archive) }
    await #expect(throws: AppError.self) { try await ExportPlatform.tv.verify(archive: archive) }
    try FileManager.default.createDirectory(at: watch, withIntermediateDirectories: true)
    try write(4, "WatchOS", to: watch)
    try zip()
    let tool = dir.appending(path: "fixture")
    let script = #"""
      #!/bin/sh
      set -eu
      test "$9" = --keep-watch
      cp "$(dirname "$0")/source.ipa" "$8"
      """#
    try Data(script.utf8).write(to: tool)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
    let output = try await Transfer.export(
      id: 1, name: "Sketch", directory: dir, tool: tool,
      platform: .watch, runner: Runner()
    ) { _ in }
    #expect(output.lastPathComponent == "Sketch-1-watchOS.ipa")
    await #expect(throws: AppError.self) { try await ExportPlatform.watchFile.verify(archive: archive) }
    try write(3, "AppleTVOS", to: app)
    try FileManager.default.removeItem(at: archive)
    try zip()
    let localFixture = #"""
    #!/bin/sh
    set -eu
    test -f "$2" && test "$7" = --output
    cp "$2" "$8"
    """#
    try Data(localFixture.utf8).write(to: tool)
    let local = try await Transfer.export(id: 1, name: "Unrelated storefront title", directory: dir,
      tool: tool, platform: .tv, source: archive, runner: Runner()) { _ in }
    #expect(local.lastPathComponent == "source-tvOS.ipa")
    #expect(FileManager.default.fileExists(atPath: archive.path))
    try write(4, "WatchOS", to: app)
    try FileManager.default.removeItem(at: archive)
    try zip()
    try await ExportPlatform.watchFile.verify(archive: archive)
    await #expect(throws: AppError.self) {
      _ = try await Transfer.export(id: 1, name: "Mismatch", directory: dir, tool: tool,
        platform: .tv, source: archive, runner: Runner()) { _ in }
    }

  }
}
