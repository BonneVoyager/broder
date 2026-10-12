import Foundation

public enum Address {
  public static func resolve(_ input: String) -> URL? {
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    if text == "about:blank" { return URL(string: text) }
    if text.hasPrefix("/") || text.hasPrefix("~/") {
      return URL(fileURLWithPath: (text as NSString).expandingTildeInPath)
    }
    if text.contains("://"), let url = URL(string: text),
      ["http", "https", "file"].contains(url.scheme?.lowercased() ?? ""),
      url.isFileURL || url.host?.isEmpty == false
    {
      return url
    }
    // Check the host before looking for a scheme so localhost:8080 works.
    let host = String(text.split(separator: "/", maxSplits: 1).first ?? "")
    if !text.contains(where: \.isWhitespace), !text.contains("://"),
      host.contains(".") || host == "localhost" || host.hasPrefix("localhost:")
        || host.hasPrefix("[")
    {
      let scheme = host == "localhost" || host.hasPrefix("localhost:")
        || host.hasPrefix("127.") || host.hasPrefix("[::1]") ? "http" : "https"
      if let url = URL(string: "\(scheme)://\(text)"), url.host != nil { return url }
    }
    var search = URLComponents(string: "https://duckduckgo.com/")!
    search.queryItems = [URLQueryItem(name: "q", value: text)]
    return search.url
  }
}
