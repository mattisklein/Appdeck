import Foundation
import Testing
@testable import AppdeckKit

@Suite struct AppdeckTests {
    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    @Test func incompleteSetupIsVisible() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(Setup.read(root: root) == .accountMissing)
        try Data(#"{"apple":{"directoryServicesIdentifier":"123"}}"#.utf8).write(to: root.appending(path: "config.json"))
        #expect(Setup.read(root: root) == .accountMissing)
        try Data(#"{"apple":{"directoryServicesIdentifier":"123","passwordToken":"test-session"}}"#.utf8).write(to: root.appending(path: "config.json"))
        #expect(Setup.read(root: root) == .credentialMissing)
    }

    @Test func exitZeroWithoutOutputIsAnError() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        await #expect(throws: AppError.self) {
            _ = try await Transfer.export(id: 1, name: "Test", directory: root, tool: URL(filePath: "/usr/bin/true"), runner: Runner()) { _ in }
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }

    @Test func validOutputAndDuplicateNames() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let tool = root.appending(path: "fixture")
        let script = #"""
        #!/bin/sh
        set -eu
        test "$1" = decrypt && test "$3" = --storefront && test "$5" = --no-on-device && test "$6" = --redact && test "$7" = --output
        cd "$(dirname "$8")"
        mkdir -p Payload/Test.app
        echo '<plist/>' > Payload/Test.app/Info.plist
        /usr/bin/zip -qr "$8" Payload
        """#
        try Data(script.utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
        for expected in ["Test-1.ipa","Test-1-2.ipa"] {
            let output = try await Transfer.export(id: 1, name: "Test", directory: root, tool: tool, runner: Runner()) { _ in }
            #expect(output.lastPathComponent == expected)
        }
    }

    @Test func rejectForeignReleaseAsset() throws {
        let json = #"{"tag_name":"v1.0.0","draft":false,"prerelease":false,"assets":[{"name":"ipadecrypt_1.0.0_darwin_arm64","browser_download_url":"https://example.org/tool","size":10,"digest":null}]}"#
        let release = try JSONDecoder().decode(Release.self, from: Data(json.utf8))
        #expect(throws: AppError.self) { try Tool.asset(release) }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["APPDECK_LIVE_TEST"] == "1"))
    func liveStoreAndAtomicUpdate() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let charts = try await Catalog.apps(query: "", paid: false, fullChart: true)
        #expect(charts.count > 25)
        let ranks = try charts.map { try #require($0.chartRank) }
        #expect(ranks == Array(Set(ranks)).sorted())
        #expect(ranks.allSatisfy { (1...100).contains($0) })
        let paid = try await Catalog.apps(query: "", paid: true)
        #expect(!paid.isEmpty)
        let search = try await Catalog.apps(query: "Notizen", paid: false)
        #expect(!search.isEmpty)
        let release = try await Tool.latest()
        let existing = root.appending(path: "ipadecrypt")
        try Data("previous executable".utf8).write(to: existing)
        try await Tool.install(release, to: existing)
        #expect(try await Tool.version(at: existing) == release.tag_name)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["ipadecrypt"])
    }
}
