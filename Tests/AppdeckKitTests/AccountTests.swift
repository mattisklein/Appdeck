import Foundation
import Testing

@testable import AppdeckKit

@Suite struct AccountTests {
  private func directory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    return url
  }

  private func config(_ dir: URL, id: String) throws {
    let config = ["apple": ["directoryServicesIdentifier": id, "email": "test@example.invalid", "passwordToken": "test-session"]]
    try JSONEncoder().encode(config).write(to: dir.appending(path: "config.json"))
  }

  @Test func backupIsScopedToOneAccount() throws {
    let local = try directory()
    let backup = try directory()
    defer { for url in [local, backup] { try? FileManager.default.removeItem(at: url) } }
    try config(local, id: "123")
    try config(backup, id: "456")
    let person = try #require(AccountProfile.read(root: local))
    let keys = backup.appending(path: "credentials")
    try FileManager.default.createDirectory(at: keys, withIntermediateDirectories: false)
    let bytes = Data(repeating: 0x42, count: 16)
    try bytes.write(to: keys.appending(path: "123.bin"))
    #expect(throws: AppError.self) { try person.importCredential(backup, root: local) }
    try config(backup, id: "123")
    try person.importCredential(backup, root: local)
    #expect(Setup.read(root: local) == .ready)
  }

  @Test func existingCLISessionsAreRecognisedWithoutAnotherLogin() throws {
    let dir = try directory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appending(path: "config.json")
    let nested = #"{"version":1,"apple":{"account":{"email":"earlier@example.invalid","directoryServicesIdentifier":"123","passwordToken":"saved"}}}"#
    try Data(nested.utf8).write(to: file)
    #expect(AccountProfile.read(root: dir, requiringSession: true)?.email == "earlier@example.invalid")
    #expect(Setup.read(root: dir) == .credentialMissing)
    let partial = #"{"apple":{"directoryServicesIdentifier":"456","account":{"directoryServicesIdentifier":"123","passwordToken":"old"}}}"#
    try Data(partial.utf8).write(to: file)
    #expect(AccountProfile.read(root: dir)?.id == "456")
    #expect(AccountProfile.read(root: dir, requiringSession: true) == nil)
    #expect(Setup.read(root: dir) == .accountMissing)
    let unbound = #"{"apple":{"passwordToken":"unbound","account":{"directoryServicesIdentifier":"123"}}}"#
    try Data(unbound.utf8).write(to: file)
    #expect(AccountProfile.read(root: dir)?.id == "123")
    #expect(AccountProfile.read(root: dir, requiringSession: true) == nil)
  }

  @MainActor @Test func onlyAcceptsNamesFromTheAccountSummary() {
    #expect(StoreSignIn.accountName(in: "Name: Other\n[err] Login failed") == nil)
    #expect(StoreSignIn.accountName(in: "Apple ID: ***\nStorefront: ***\n") == nil)
    #expect(StoreSignIn.accountName(in: "Apple ID: ***\nName: \nStorefront: ***") == nil)
    #expect(StoreSignIn.accountName(in: "Apple ID: ***\nName: 李 明\nStorefront: ***") == "李 明")
  }

  @MainActor @Test func graphicalLoginHandlesFragmentedPromptsAndKeepsOnlySession() async throws {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let tool = root.appending(path: "mock")
    let script = #"""
      #!/bin/sh
      set -eu
      test "$1" = --root-dir && test "$3" = --redact && test "$4" = bootstrap
      printf 'Apple ID em'; sleep 0.03; printf 'ail: '
      read -r email; test "$email" = test@example.invalid
      printf 'Apple ID password: '; read -r secret; test "$secret" = fixture-only
      printf 'Apple sent a 6-digit code - enter it: '; read -r code; test "$code" = 123456
      printf '%s' '{"apple":{"email":"test@example.invalid","directoryServicesIdentifier":"123","password":"fixture-only","passwordToken":"test-session"}}' > "$2/config.json"
      printf '    Apple ID:    ***\n    Name:        Zo\303'; sleep 0.03; printf '\253 Rivera\n    Storefront:  ***\n'
      printf 'Step 2/3'; read -r unused
      """#
    try Data(script.utf8).write(to: tool)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
    let profiles = root.appending(path: "profiles")
    let login = StoreSignIn(destination: root, profileDirectory: profiles)
    var events = [StoreSignIn.Event]()
    try login.begin(tool: tool) { event in
      events.append(event)
      switch event {
      case .email: try? login.send("test@example.invalid")
      case .password: try? login.send("fixture-only")
      case .code: try? login.send("123456")
      default: break
      }
    }
    let clock = ContinuousClock()
    let deadline = clock.now + .seconds(5)
    while events.last != .complete && clock.now < deadline {
      try await Task.sleep(for: .milliseconds(20))
    }
    login.cancel()
    #expect(events == [.email, .working, .password, .working, .code, .working, .complete])
    let config = try Data(contentsOf: root.appending(path: "config.json"))
    let account = try #require(
      (JSONSerialization.jsonObject(with: config) as? [String: Any])?["apple"] as? [String: Any])
    #expect(account["password"] == nil)
    #expect(account["passwordToken"] as? String == "test-session")
    let saved = try #require(AccountProfile.read(root: root))
    #expect(saved.id == "123")
    #expect(AccountIdentity.read(for: saved, base: profiles)?.displayName == "Zoë Rivera")
  }
}
