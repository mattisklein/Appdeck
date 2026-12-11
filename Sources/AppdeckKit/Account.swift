import CryptoKit
import Darwin
import Foundation

public struct AccountProfile: Equatable, Sendable {
  public static let root = FileManager.default.homeDirectoryForCurrentUser.appending(
    path: ".ipadecrypt")
  public let id: String
  public let email: String
  public var ledgerKey: String {
    SHA256.hash(data: Data(id.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
  }

  /// Backups may identify an account without carrying an active Store session.
  public static func read(root: URL = root, requiringSession: Bool = false) -> Self? {
    struct Fields: Decodable {
      let email: String?
      let directoryServicesIdentifier: String?
      let passwordToken: String?
    }
    struct Apple: Decodable {
      let fields: Fields
      let account: Fields?
      enum CodingKeys: String, CodingKey { case account }
      init(from decoder: Decoder) throws {
        fields = try Fields(from: decoder)
        account = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(Fields.self, forKey: .account)
      }
    }
    struct Config: Decodable { let apple: Apple }
    let file = root.appending(path: "config.json")
    guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
      info.isRegularFile == true, let size = info.fileSize, size <= 1_048_576,
      let data = try? Data(contentsOf: file),
      let apple = try? JSONDecoder().decode(Config.self, from: data).apple else { return nil }
    func nonempty(_ value: String?) -> String? { value?.isEmpty == false ? value : nil }
    let flatID = nonempty(apple.fields.directoryServicesIdentifier)
    let legacyID = nonempty(apple.account?.directoryServicesIdentifier)
    guard let id = flatID ?? legacyID, id.utf8.count <= 32,
      id.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
    let flat = flatID == id ? apple.fields : nil
    let legacy = legacyID == id ? apple.account : nil
    guard !requiringSession || nonempty(flat?.passwordToken) != nil
      || nonempty(legacy?.passwordToken) != nil else { return nil }
    return Self(id: id, email: nonempty(flat?.email) ?? legacy?.email ?? "")
  }

  public func hasCredentialFile(root: URL = root) -> Bool {
    FileManager.default.fileExists(
      atPath: root.appending(path: "credentials").appending(path: id + ".bin").path)
  }

  public func importCredential(
    _ source: URL, root: URL = root, replace: Bool = false, arcade: Bool = false
  ) throws {
    // Match the source account before copying any opaque credential.
    guard Self.read(root: root)?.id == id, Self.read(root: source)?.id == id else {
      throw AppError(L("Select an ipadecrypt backup folder for this Apple Account."))
    }
    let name = id + (arcade ? ".arcade.bin" : ".bin")
    let file = source.appending(path: "credentials").appending(path: name)
    let info = try file.resourceValues(forKeys: [
      .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
    ])
    guard info.isRegularFile == true, info.isSymbolicLink != true, info.fileSize == 16 else {
      throw AppError(L("This backup has no usable credential for the signed-in account."))
    }
    try saveCredential(Data(contentsOf: file), root: root, replace: replace, arcade: arcade)
  }

  /// Accept only the account credential, never a password or a session token.
  public static func credentialBytes(_ text: String) throws -> Data {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let chars = Array(value.utf8)
    if chars.count == 32
      && chars.allSatisfy({
        (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
      })
    {
      return Data(
        stride(from: 0, to: chars.count, by: 2).compactMap {
          UInt8(String(decoding: chars[$0..<$0 + 2], as: UTF8.self), radix: 16)
        })
    }
    if value.count == 24, let data = Data(base64Encoded: value), data.count == 16,
      data.base64EncodedString() == value
    {
      return data
    }
    throw AppError(L("Enter a 16-byte account key in hex or Base64."))
  }

  public func saveCredential(
    _ data: Data, root: URL = root, replace: Bool = false, arcade: Bool = false
  ) throws {
    guard data.count == 16, Self.read(root: root)?.id == id else {
      throw AppError(L("The account or key does not match the current setup."))
    }
    let fm = FileManager.default
    let folder = root.appending(path: "credentials")
    try fm.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let flags = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
    guard flags.isDirectory == true, flags.isSymbolicLink != true else {
      throw AppError(L("Could not import the credential."))
    }
    let target = folder.appending(path: id + (arcade ? ".arcade.bin" : ".bin"))
    let stage = folder.appending(path: "." + UUID().uuidString)
    defer { try? fm.removeItem(at: stage) }
    guard fm.createFile(atPath: stage.path, contents: data, attributes: [.posixPermissions: 0o600])
    else {
      throw AppError(L("Could not import the credential."))
    }
    if replace {
      guard rename(stage.path, target.path) == 0 else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
      }
    } else if link(stage.path, target.path) != 0 {
      guard errno == EEXIST else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
      let info = try target.resourceValues(forKeys: [
        .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
      ])
      if info.isRegularFile == true, info.isSymbolicLink != true, info.fileSize == 16,
        try Data(contentsOf: target) == data
      {
        return
      }
      throw AppError(L("An account key already exists on this Mac."))
    }
  }
}
