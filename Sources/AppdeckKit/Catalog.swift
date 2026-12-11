import Foundation

public struct StoreApp: Codable, Identifiable, Hashable, Sendable {
  public let trackId: Int
  public let trackName: String
  public let artistName: String
  public let artworkUrl100: URL
  public let artworkUrl512: URL?
  public let primaryGenreName: String?
  public let formattedPrice: String?
  public let currency: String?
  public let primaryGenreId: Int?
  public let price: Double?
  public let averageUserRating: Double?
  public let version: String?
  public let description: String?
  public let supportedDevices: [String]?
  public let screenshotUrls: [URL]?
  public let ipadScreenshotUrls: [URL]?
  public let releaseNotes: String?
  public let currentVersionReleaseDate: String?
  public let contentAdvisoryRating: String?
  public let minimumOsVersion: String?
  public let userRatingCount: Int?
  public let fileSizeBytes: String?
  public let bundleId: String?
  public fileprivate(set) var chartRank: Int?
  public var id: Int { trackId }
  public var artwork: URL { artworkUrl512 ?? artworkUrl100 }
}

public enum Catalog {
  private struct Matches: Decodable { let results: [StoreApp] }
  private struct Chart: Decodable {
    struct Feed: Decodable {
      struct Entry: Decodable { let id: String }
      let results: [Entry]
    }
    let feed: Feed
  }

  public static func fetch(_ url: URL) async throws -> Data {
    var request = URLRequest(url: url, timeoutInterval: 25)
    request.setValue("Appdeck/1.0.0", forHTTPHeaderField: "User-Agent")
    for attempt in 0...1 {
      do {
        let (data, code) = try await PublicHTTP.read(request, endpoint: .metadata(url.host ?? ""), limit: 4 * 1024 * 1024)
        if code == 200 { return data }
        if attempt == 1 || ![502, 503, 504].contains(code) {
          throw AppError(L("Service unavailable.") + " (HTTP \(code))")
        }
      } catch let error as URLError
        where attempt == 0 && [.timedOut, .networkConnectionLost].contains(error.code)
      {
        try Task.checkCancellation()
      }
      try await Task.sleep(for: .milliseconds(450))
      request.cachePolicy = .reloadIgnoringLocalCacheData
    }
    throw AppError(L("Service unavailable."))
  }

  private static func apple(_ endpoint: String, _ items: [String: String]) async throws
    -> [StoreApp]
  {
    var parts = URLComponents()
    parts.scheme = "https"
    parts.host = "itunes.apple.com"
    parts.path = "/" + endpoint
    parts.queryItems = items.sorted { $0.key < $1.key }.map {
      URLQueryItem(name: $0.key, value: $0.value)
    }
    guard let url = parts.url else { throw AppError(L("Invalid Store request.")) }
    return try JSONDecoder().decode(Matches.self, from: await fetch(url)).results
  }

  public static func apps(
    query: String, paid: Bool, country: String = "de", language: String = InterfaceLanguage.current,
    fullChart: Bool = false, genre: Int? = nil
  ) async throws -> [StoreApp] {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    if !term.isEmpty {
      let parameters = [
        "country": country, "lang": language == "de" ? "de_de" : "en_us", "media": "software",
        "limit": "30", "term": term,
      ]
      async let phones = apple(
        "search", parameters.merging(["entity": "software"]) { _, last in last })
      async let tablets = apple(
        "search", parameters.merging(["entity": "iPadSoftware"]) { _, last in last })
      var first = [StoreApp]()
      var second = [StoreApp]()
      do { first = try await phones } catch {
        try Task.checkCancellation()
        return try await tablets
      }
      do { second = try await tablets } catch { try Task.checkCancellation() }
      var seen = Set<Int>()
      var combined = [StoreApp]()
      for rank in 0..<max(first.count, second.count) {
        for list in [first, second] where rank < list.count && seen.insert(list[rank].id).inserted {
          combined.append(list[rank])
        }
      }
      let matches = { (app: StoreApp) in
        app.trackName.localizedCaseInsensitiveCompare(term) == .orderedSame
      }
      return combined.filter(matches) + combined.filter { !matches($0) }
    }
    guard country.count == 2, country.utf8.allSatisfy({ (97...122).contains($0) }) else {
      throw AppError(L("Invalid Store request."))
    }
    let limit = fullChart ? 100 : 25
    let chart = paid ? "toppaidapplications" : "topfreeapplications"
    let category = genre.map { "/genre=\($0)" } ?? ""
    let primary = URL(
      string: "https://itunes.apple.com/\(country)/rss/\(chart)/limit=\(limit)\(category)/json")!
    let ids: [Int]
    do {
      struct StoreChart: Decodable {
        struct Feed: Decodable {
          struct Entry: Decodable {
            struct Identifier: Decodable { let attributes: [String: String] }
            let id: Identifier
          }
          let entry: [Entry]
        }
        let feed: Feed
      }
      ids = try JSONDecoder().decode(StoreChart.self, from: await fetch(primary)).feed.entry
        .compactMap { $0.id.attributes["im:id"].flatMap(Int.init) }
    } catch {
      try Task.checkCancellation()
      if genre != nil { throw error }
      let fallback = paid ? "top-paid" : "top-free"
      let url = URL(
        string:
          "https://rss.marketingtools.apple.com/api/v2/\(country)/apps/\(fallback)/\(limit)/apps.json"
      )!
      ids = try JSONDecoder().decode(Chart.self, from: await fetch(url)).feed.results.compactMap {
        Int($0.id)
      }
    }
    guard !ids.isEmpty else { return [] }
    let ranks = Dictionary(
      ids.enumerated().map { ($0.element, $0.offset + 1) }, uniquingKeysWith: min)
    return try await lookup(ids: ids, country: country, language: language).map { app in
      var ranked = app
      ranked.chartRank = ranks[app.id]
      return ranked
    }
  }

  public static let spotlightID = 1_462_117_269
  public static let studioIDs = [425_073_498, 953_286_746, 916_366_645, 331_975_235, 1_444_383_602]
  public static func lookup(ids: [Int], country: String, language: String) async throws
    -> [StoreApp]
  {
    let matches = try await apple(
      "lookup",
      [
        "country": country, "lang": language == "de" ? "de_de" : "en_us",
        "id": ids.map(String.init).joined(separator: ","),
      ])
    let indexed = Dictionary(matches.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    return ids.compactMap { indexed[$0] }
  }
}

public struct AppError: LocalizedError, Sendable {
  public let message: String
  public init(_ message: String) { self.message = message }
  public var errorDescription: String? { message }
}
