import Foundation

/// A read-only projection of the palette's SQL query, not a search index.
public struct BrowserSearchResult: Identifiable, Sendable {
  public let id: String
  public let title: String
  public let subtitle: String
  public let symbol: String
  public let action: String
  public let address: String?
  public let tabID: UUID?
  public let windowID: UUID?

  public init(id: String, title: String, subtitle: String, symbol: String, action: String,
    address: String? = nil, tabID: UUID? = nil, windowID: UUID? = nil) {
    self.id = id; self.title = title; self.subtitle = subtitle; self.symbol = symbol
    self.action = action; self.address = address; self.tabID = tabID; self.windowID = windowID
  }
}

extension BrowserStore {
  public func search(_ query: String) -> [BrowserSearchResult] {
    do {
      return try context.database.query("""
        WITH latest_visits AS (
          SELECT id, url, title, visited_at,
            ROW_NUMBER() OVER (PARTITION BY url ORDER BY visited_at DESC, id DESC) AS latest
          FROM visits
        ), results AS (
          SELECT 'tab-' || id AS result_id, title,
            'Switch to tab · ' || COALESCE(url, title) AS subtitle,
            'square.on.square' AS symbol, 'tab' AS action, url, id AS tab_id, window_id,
            CASE WHEN window_id=? THEN 0 ELSE 1 END AS category, position, 0 AS recency
          FROM tabs WHERE broder_matches(?, title || ' ' || COALESCE(url, ''))
            AND (? != '' OR id != ?)
          UNION ALL
          SELECT 'history-' || id, title, url, 'clock', 'history', url, NULL, NULL, 2, 0, visited_at
          FROM latest_visits WHERE latest=1 AND broder_matches(?, title || ' ' || url)
            AND NOT EXISTS (SELECT 1 FROM tabs WHERE tabs.url=latest_visits.url)
          UNION ALL
          SELECT 'command-' || id, title, shortcut, symbol, id, NULL, NULL, NULL, 3, rowid, 0
          FROM commands WHERE broder_matches(?, title)
        )
        SELECT result_id, title, subtitle, symbol, action, url, tab_id, window_id
        FROM results ORDER BY category, recency DESC, position LIMIT 14
        """, [.text(windowID.uuidString), .text(query), .text(query), SQLValue(selectedID?.uuidString), .text(query), .text(query)]) {
          BrowserSearchResult(id: $0.text(0)!, title: $0.text(1)!, subtitle: $0.text(2)!, symbol: $0.text(3)!,
            action: $0.text(4)!, address: $0.text(5), tabID: $0.text(6).flatMap(UUID.init(uuidString:)),
            windowID: $0.text(7).flatMap(UUID.init(uuidString:)))
        }
    } catch { errorMessage = "Couldn't search: \(error.localizedDescription)"; return [] }
  }
}
