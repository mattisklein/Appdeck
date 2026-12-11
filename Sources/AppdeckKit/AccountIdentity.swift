import Contacts
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Optional presentation metadata for one account. The Store session contains no contact image.
public struct AccountIdentity: Codable, Equatable, Sendable {
  public let name: String
  public let portrait: Data?
  private var storeName: String? = nil
  public var displayName: String { storeName ?? name }

  public static func remember(storeName: String, for profile: AccountProfile, base: URL? = nil)
    throws
  {
    var saved = read(for: profile, base: base) ?? Self(name: "", portrait: nil)
    guard saved.storeName != storeName else { return }
    saved.storeName = storeName
    try saved.save(for: profile, base: base)
  }

  /// The Mac contact is resolved for display only. An authenticated Store name takes precedence.
  public static func resolved(saved: Self?, personalCard: Self?) -> Self? {
    guard let personalCard else { return saved }
    return Self(
      name: personalCard.name.isEmpty ? saved?.name ?? "" : personalCard.name,
      portrait: personalCard.portrait ?? saved?.portrait, storeName: saved?.storeName)
  }

  @concurrent public static func personalCard(email: String, requestAccess: Bool) async -> Self? {
    guard !email.isEmpty else { return nil }
    let store = CNContactStore()
    switch CNContactStore.authorizationStatus(for: .contacts) {
    case .notDetermined:
      guard requestAccess, (try? await store.requestAccess(for: .contacts)) == true else {
        return nil
      }
    case .authorized, .limited: break
    default: return nil
    }
    guard !Task.isCancelled else { return nil }
    let keys: [CNKeyDescriptor] = [
      CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
      CNContactEmailAddressesKey as CNKeyDescriptor,
      CNContactThumbnailImageDataKey as CNKeyDescriptor,
      CNContactImageDataKey as CNKeyDescriptor,
    ]
    guard let card = try? store.unifiedMeContactWithKeys(toFetch: keys) else { return nil }
    return try? matching([card], email: email)
  }

  public static func matching(_ contacts: [CNContact], email: String) throws -> Self {
    let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
    let matches = contacts.filter { contact in
      !address.isEmpty && contact.isKeyAvailable(CNContactEmailAddressesKey)
        && contact.emailAddresses.contains {
          ($0.value as String).trimmingCharacters(in: .whitespacesAndNewlines)
            .caseInsensitiveCompare(address) == .orderedSame
        }
    }
    guard matches.count == 1, let contact = matches.first else {
      throw AppError(L("Choose a contact card with the email address of this Apple Account."))
    }
    let formatter = CNContactFormatter.descriptorForRequiredKeys(for: .fullName)
    let name =
      contact.areKeysAvailable([formatter])
      ? CNContactFormatter.string(from: contact, style: .fullName) : nil
    let parts = [
      contact.isKeyAvailable(CNContactGivenNameKey) ? contact.givenName : "",
      contact.isKeyAvailable(CNContactFamilyNameKey) ? contact.familyName : "",
    ]
    let fullName = name ?? parts.filter { !$0.isEmpty }.joined(separator: " ")
    let thumbnail =
      contact.isKeyAvailable(CNContactThumbnailImageDataKey) ? contact.thumbnailImageData : nil
    let data =
      thumbnail ?? (contact.isKeyAvailable(CNContactImageDataKey) ? contact.imageData : nil)
    let portrait = data.flatMap(Self.thumbnail)
    guard !fullName.isEmpty || portrait != nil else {
      throw AppError(L("This contact has no name or photo."))
    }
    return Self(name: fullName, portrait: portrait)
  }

  private static func thumbnail(_ data: Data) -> Data? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: 256,
        ] as CFDictionary)
    else { return nil }
    let result = NSMutableData()
    guard
      let writer = CGImageDestinationCreateWithData(
        result, UTType.png.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(writer, image, nil)
    return CGImageDestinationFinalize(writer) ? result as Data : nil
  }

  private static func file(_ profile: AccountProfile, base: URL?) -> URL {
    let base =
      base
      ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appending(path: "Appdeck/Profiles")
    return base.appending(path: profile.ledgerKey + ".json")
  }
  public static func read(for profile: AccountProfile, base: URL? = nil) -> Self? {
    guard let data = try? Data(contentsOf: file(profile, base: base)) else { return nil }
    return try? JSONDecoder().decode(Self.self, from: data)
  }

  public func save(for profile: AccountProfile, base: URL? = nil) throws {
    let url = Self.file(profile, base: base)
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    try JSONEncoder().encode(self).write(to: url, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }
}
