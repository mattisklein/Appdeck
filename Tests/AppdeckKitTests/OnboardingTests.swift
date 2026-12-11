import Contacts
import Foundation
import Testing

@testable import AppdeckKit

@Suite struct OnboardingTests {
  @Test func fieldsAppendAndDiscardSubmittedSecrets() {
    var fields = SignInFields()
    fields.receive(.email)
    fields.email = " fixture@example.invalid "
    #expect(fields.takeAnswer(for: .email) == "fixture@example.invalid")
    fields.receive(.working)
    fields.receive(.password)
    #expect(fields.email == "fixture@example.invalid" && fields.showsPassword)
    fields.password = "fixture-only"
    #expect(fields.takeAnswer(for: .password) == "fixture-only")
    #expect(fields.password.isEmpty && fields.sentPassword)
    fields.receive(.working)
    fields.receive(.code)
    #expect(fields.showsPassword && fields.showsCode)
    fields.code = "12345x"
    #expect(!fields.canSubmit(.code))
    fields.code = "123456"
    #expect(fields.takeAnswer(for: .code) == "123456" && fields.code.isEmpty)
    fields.receive(.email)
    #expect(!fields.showsPassword && !fields.showsCode)
  }

  @Test func keyFormatsReplacementAndAccountScope() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appending(path: "config.json")
    try Data(#"{"apple":{"directoryServicesIdentifier":"123","email":"a@example.invalid"}}"#.utf8)
      .write(to: file)
    let account = try #require(AccountProfile.read(root: dir))
    let bytes = Data(0..<16)
    #expect(try AccountProfile.credentialBytes("000102030405060708090A0B0C0D0E0F") == bytes)
    #expect(try AccountProfile.credentialBytes(bytes.base64EncodedString()) == bytes)
    for invalid in [
      "fixture", "0x00010203", String(repeating: "G", count: 32), "AAAAAAAAAAAAAAAAAAAAAB==",
    ] {
      #expect(throws: AppError.self) { try AccountProfile.credentialBytes(invalid) }
    }
    try account.saveCredential(bytes, root: dir)
    try account.saveCredential(bytes, root: dir)
    let other = Data(repeating: 42, count: 16)
    #expect(throws: AppError.self) { try account.saveCredential(other, root: dir) }
    let key = dir.appending(path: "credentials/123.bin")
    #expect(try Data(contentsOf: key) == bytes)
    try account.saveCredential(other, root: dir, replace: true)
    #expect(try Data(contentsOf: key) == other)
    let mode =
      try FileManager.default.attributesOfItem(atPath: key.path)[.posixPermissions] as? NSNumber
    #expect(mode?.intValue == 0o600)
    try Data(#"{"apple":{"directoryServicesIdentifier":"124"}}"#.utf8).write(to: file)
    #expect(throws: AppError.self) { try account.saveCredential(bytes, root: dir, replace: true) }
    #expect(try Data(contentsOf: key) == other)
  }

  @Test func contactIdentityMustMatchAndIsScopedToTheAccount() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let card = """
      BEGIN:VCARD
      VERSION:3.0
      FN:Alex Example
      N:Example;Alex;;;
      EMAIL:Alex@example.invalid
      END:VCARD
      """
    let contacts = try CNContactVCardSerialization.contacts(with: Data(card.utf8))
    #expect(throws: AppError.self) {
      try AccountIdentity.matching(contacts, email: "someone-else@example.invalid")
    }
    let identity = try AccountIdentity.matching(contacts, email: "alex@example.invalid")
    #expect(identity.name.contains("Alex"))
    let pictured = try #require(contacts.first?.mutableCopy() as? CNMutableContact)
    pictured.imageData = Data(
      base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGPQ8b0OAAH5AVHal6gBAAAAAElFTkSuQmCC"
    )
    let withPhoto = try AccountIdentity.matching([pictured], email: "alex@example.invalid")
    #expect(withPhoto.portrait != nil)
    #expect(throws: AppError.self) {
      try AccountIdentity.matching([pictured, pictured], email: "alex@example.invalid")
    }
    let a = AccountProfile(id: "123", email: "alex@example.invalid")
    let b = AccountProfile(id: "124", email: "someone-else@example.invalid")
    try identity.save(for: a, base: root)
    #expect(AccountIdentity.read(for: a, base: root) == identity)
    try AccountIdentity.remember(storeName: "Store Name", for: a, base: root)
    let stored = try #require(AccountIdentity.read(for: a, base: root))
    let automatic = AccountIdentity.resolved(saved: stored, personalCard: withPhoto)
    #expect(automatic?.displayName == "Store Name")
    #expect(automatic?.portrait == withPhoto.portrait)
    #expect(stored.portrait == nil)
    #expect(
      AccountIdentity.resolved(saved: nil, personalCard: withPhoto)?.displayName == identity.name)
    #expect(AccountIdentity.resolved(saved: nil, personalCard: nil) == nil)
    #expect(AccountIdentity.read(for: b, base: root) == nil)
  }
}
