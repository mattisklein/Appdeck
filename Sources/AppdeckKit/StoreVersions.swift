import Foundation

public struct StoreVersion: Identifiable, Hashable, Codable, Sendable {
  public let id: String
  public let version: String?
  public var title: String { version ?? id }
}

public enum StoreVersions {
  private struct Row: Decodable {
    let external_identifier: String
    let bundle_version: String?
    enum CodingKeys: String, CodingKey { case external_identifier, bundle_version }
    init(from decoder: Decoder) throws {
      let box = try decoder.container(keyedBy: CodingKeys.self)
      external_identifier =
        (try? box.decode(String.self, forKey: .external_identifier))
        ?? (try? box.decode(UInt64.self, forKey: .external_identifier)).map(String.init) ?? ""
      bundle_version = try? box.decode(String.self, forKey: .bundle_version)
    }
  }
  private struct List: Decodable { let data: [Row] }

  public static func parse(_ bytes: Data) throws -> [StoreVersion] {
    guard bytes.count <= 4 * 1024 * 1024 else {
      throw AppError(L("Version history is unavailable."))
    }
    let decoder = JSONDecoder()
    let rows =
      try (try? decoder.decode([Row].self, from: bytes))
      ?? decoder.decode(List.self, from: bytes).data
    return rows.compactMap { row in
      guard let number = UInt64(row.external_identifier), number > 0 else { return nil }
      let title = row.bundle_version?.trimmingCharacters(in: .whitespacesAndNewlines)
      return StoreVersion(id: String(number), version: title?.isEmpty == false ? title : nil)
    }
  }

  public static func load(storeID: Int) async throws -> [StoreVersion] {
    guard storeID > 0 else { throw AppError(L("Invalid Store request.")) }
    let endpoints = [
      URL(string: "https://api.timbrd.com/apple/app-version/index.php?id=\(storeID)")!,
      URL(string: "https://apis.bilin.eu.org/history/\(storeID)")!,
    ]
    return try await withThrowingTaskGroup(of: [StoreVersion]?.self) { group in
      for url in endpoints {
        group.addTask { try? parse(await Catalog.fetch(url)) }
      }
      var indexed = [String: StoreVersion]()
      var responded = false
      for try await rows in group {
        if let rows {
          responded = true
          for row in rows where indexed[row.id]?.version == nil { indexed[row.id] = row }
        }
      }
      try Task.checkCancellation()
      guard responded else { throw AppError(L("Version history is unavailable.")) }
      return indexed.values.sorted { $0.id.compare($1.id, options: .numeric) == .orderedDescending }
    }
  }
}
