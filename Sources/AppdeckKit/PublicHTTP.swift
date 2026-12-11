import Foundation

/// Public Store metadata and artwork never need account cookies.
public enum PublicHTTP {
  public enum Endpoint: Sendable {
    case metadata(String), artwork, release
    func allows(_ url: URL?) -> Bool {
      guard let url, url.scheme == "https", url.user == nil, url.password == nil,
        url.port == nil || url.port == 443, let host = url.host?.lowercased()
      else { return false }
      switch self {
      case .metadata(let original):
        return host == original
          && [
            "itunes.apple.com", "rss.marketingtools.apple.com",
            "api.github.com", "api.timbrd.com", "apis.bilin.eu.org",
          ].contains(host)
      case .artwork: return host == "mzstatic.com" || host.hasSuffix(".mzstatic.com")
      case .release:
        return [
          "github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com",
          "github-releases.githubusercontent.com",
        ].contains(host)
      }
    }
  }

  private final class Redirects: NSObject, URLSessionTaskDelegate {
    let endpoint: Endpoint
    init(_ endpoint: Endpoint) { self.endpoint = endpoint }
    func urlSession(
      _ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
      completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
      completionHandler(endpoint.allows(request.url) ? request : nil)
    }
  }

  private static let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.httpShouldSetCookies = false
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.timeoutIntervalForResource = 90
    return URLSession(configuration: config)
  }()

  public static func read(_ request: URLRequest, endpoint: Endpoint, limit: Int) async throws -> (
    Data, Int
  ) {
    guard endpoint.allows(request.url), limit > 0 else { throw URLError(.unsupportedURL) }
    let (stream, response) = try await session.bytes(for: request, delegate: Redirects(endpoint))
    defer { stream.task.cancel() }
    guard let http = response as? HTTPURLResponse, endpoint.allows(http.url) else {
      throw URLError(.badServerResponse)
    }
    guard http.statusCode == 200 else { return (Data(), http.statusCode) }
    guard http.expectedContentLength <= limit else { throw URLError(.dataLengthExceedsMaximum) }
    var data = Data()
    if http.expectedContentLength > 0 { data.reserveCapacity(Int(http.expectedContentLength)) }
    for try await byte in stream {
      guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
      data.append(byte)
    }
    return (data, http.statusCode)
  }
}
