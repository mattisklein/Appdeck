import Darwin
import Foundation

public struct PriceObservation: Codable, Equatable, Identifiable, Sendable {
  public let date: Date
  public let region: String
  public let currency: String
  public let amount: Double
  public var id: Date { date }
}

public struct StoreLibrary: Codable, Sendable {
  public private(set) var watchlist = [StoreApp]()
  public private(set) var prices = [Int: [PriceObservation]]()
  public init() {}

  public mutating func toggle(_ app: StoreApp) {
    if watchlist.contains(where: { $0.id == app.id }) {
      watchlist.removeAll { $0.id == app.id }
    } else {
      watchlist.insert(app, at: 0)
    }
  }

  @discardableResult public mutating func updateBookmark(_ app: StoreApp) -> Bool {
    guard let index = watchlist.firstIndex(where: { $0.id == app.id }), watchlist[index] != app
    else { return false }
    watchlist[index] = app
    return true
  }

  @discardableResult public mutating func observe(
    _ app: StoreApp, region: String, date: Date = Date()
  ) -> Bool {
    guard let amount = app.price, amount.isFinite, amount >= 0, let currency = app.currency,
      currency.utf8.count == 3
    else { return false }
    var samples = prices[app.id, default: []]
    if let prior = samples.last(where: { $0.region == region }),
      prior.currency == currency, prior.amount == amount,
      Calendar.current.isDate(prior.date, inSameDayAs: date)
    {
      return false
    }
    samples.append(PriceObservation(date: date, region: region, currency: currency, amount: amount))
    prices[app.id] = samples
    return true
  }
}

public enum LocalStore {
  public static var directory: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(
      path: "Appdeck")
  }

  public static func read<Value: Decodable>(_ type: Value.Type, from file: URL) throws -> Value? {
    do { return try JSONDecoder().decode(type, from: Data(contentsOf: file)) } catch let error
      as CocoaError where error.code == .fileReadNoSuchFile
    { return nil }
  }

  public static func write<Value: Encodable>(_ value: Value, to file: URL) throws {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    let folder = file.deletingLastPathComponent()
    let temp = folder.appending(path: ".appdeck-state-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: temp) }
    guard
      FileManager.default.createFile(
        atPath: temp.path, contents: try JSONEncoder().encode(value),
        attributes: [.posixPermissions: 0o600]), rename(temp.path, file.path) == 0
    else {
      throw AppError(L("Could not save changes on this Mac."))
    }
  }
}
