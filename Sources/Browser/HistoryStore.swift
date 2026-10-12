import Foundation

/// Read-only projection of a visits row; SQLite owns the persisted history.
public struct HistoryEntry: Identifiable, Sendable {
  public let id: Int64
  public let url: String
  public let title: String
  public let visitedAt: Date
}

public final class HistoryStore {
  private let database: BrowserDatabase
  public convenience init(url: URL) throws { try self.init(database: BrowserDatabase(url: url)) }
  init(database: BrowserDatabase) { self.database = database }

  @discardableResult
  public func record(url: URL, title: String, at date: Date = Date(), aliases: [URL] = []) throws -> Int64? {
    guard ["http", "https", "file"].contains(url.scheme?.lowercased() ?? "") else { return nil }
    return try database.transaction {
      try database.execute("INSERT INTO visits(url, title, visited_at) VALUES (?, ?, ?)",
        [.text(url.absoluteString), .text(title.isEmpty ? url.absoluteString : title), .real(date.timeIntervalSince1970)])
      let id = database.lastInsertID
      for alias in aliases where alias != url && ["http", "https", "file"].contains(alias.scheme ?? "") {
        try database.execute("INSERT OR IGNORE INTO visit_links(visit_id, url) VALUES (?, ?)",
          [.integer(id), .text(alias.absoluteString)])
      }
      return id
    }
  }

  public func visitedURLs() throws -> [URL] {
    try database.query("SELECT url FROM visits UNION SELECT url FROM visit_links") {
      $0.text(0).flatMap(URL.init(string:))
    }.compactMap { $0 }
  }

  public func suggestions(matching query: String, limit: Int = 8) throws -> [HistoryEntry] {
    try database.query("""
      SELECT id, url, title, visited_at FROM (
        SELECT id, url, title, visited_at,
          ROW_NUMBER() OVER (PARTITION BY url ORDER BY visited_at DESC, id DESC) AS rank
        FROM visits
      ) WHERE rank = 1 AND broder_matches(?, title || ' ' || url)
      ORDER BY visited_at DESC, id DESC LIMIT ?
      """, [.text(query), .integer(Int64(max(1, limit)))], row: entry)
  }

  public func updateTitle(_ title: String, visitID: Int64) throws {
    guard !title.isEmpty else { return }
    try database.execute("UPDATE visits SET title = ? WHERE id = ?", [.text(title), .integer(visitID)])
  }

  public func entries(matching query: String = "", limit: Int = 100, offset: Int = 0) throws -> [HistoryEntry] {
    try database.query("""
      SELECT id, url, title, visited_at FROM visits WHERE broder_matches(?, title || ' ' || url)
      ORDER BY visited_at DESC, id DESC LIMIT ? OFFSET ?
      """, [.text(query), .integer(Int64(max(1, limit))), .integer(Int64(max(0, offset)))], row: entry)
  }

  public func remove(id: Int64) throws {
    try database.execute("DELETE FROM visits WHERE id = ?", [.integer(id)])
  }
  public func clear() throws { try database.execute("DELETE FROM visits") }

  private func entry(_ row: SQLRow) -> HistoryEntry {
    HistoryEntry(id: row.integer(0), url: row.text(1)!, title: row.text(2)!,
      visitedAt: Date(timeIntervalSince1970: row.real(3)))
  }
}
