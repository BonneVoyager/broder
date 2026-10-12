import Foundation

extension BrowserDatabase {
  /// Import the old files atomically once. Leave the originals available for
  /// recovery, but never read them again after the migration marker commits.
  func importLegacyFiles(from profile: Profile) throws {
    guard try setting("legacy_imported") == nil else { return }
    let directory = profile.directory
    let historyURL = directory.appendingPathComponent("History.sqlite")
    let hasHistory = FileManager.default.fileExists(atPath: historyURL.path)
    if hasHistory { try execute("ATTACH DATABASE ? AS legacy_history", [.text(historyURL.path)]) }
    defer { if hasHistory { try? execute("DETACH DATABASE legacy_history") } }
    try transaction {
      if hasHistory {
        let tables = try query("SELECT name FROM legacy_history.sqlite_master WHERE type='table'") { $0.text(0)! }
        if tables.contains("visits") {
          try execute("INSERT INTO visits(id, url, title, visited_at) SELECT id, url, title, visited_at FROM legacy_history.visits")
        }
        if tables.contains("visit_links") {
          try execute("INSERT INTO visit_links(visit_id, url) SELECT visit_id, url FROM legacy_history.visit_links")
        }
      }
      if let session: LegacySession = try legacyFile("Session.json", in: directory), !session.tabs.isEmpty {
        let windowID = UUID().uuidString
        try execute("INSERT INTO windows(id, position) VALUES (?, 0)", [.text(windowID)])
        for (position, tab) in session.tabs.enumerated() {
          let id = UUID().uuidString
          try execute("INSERT INTO tabs(id, window_id, position, kind, url, title) VALUES (?, ?, ?, ?, ?, ?)",
            [.text(id), .text(windowID), .integer(Int64(position)), .text(tab.kind.rawValue), SQLValue(tab.url), .text(tab.kind.title)])
          if position == min(max(session.selectedIndex, 0), session.tabs.count - 1) {
            try execute("UPDATE windows SET selected_tab_id = ? WHERE id = ?", [.text(id), .text(windowID)])
          }
        }
        try setSetting("active_window", windowID)
      }
      if let permissions: LegacyPermissions = try legacyFile("Permissions.json", in: directory) {
        for (kind, decision) in permissions.defaults { try setSetting("permission.\(kind)", decision) }
        for (origin, decisions) in permissions.sites {
          try execute("INSERT INTO permission_sites(origin) VALUES (?)", [.text(origin)])
          for (kind, decision) in decisions {
            try execute("INSERT INTO permission_overrides(origin, kind, decision) VALUES (?, ?, ?)",
              [.text(origin), .text(kind), .text(decision)])
          }
        }
      }
      if let downloads: LegacyDownloads = try legacyFile("Downloads.json", in: directory) {
        try setSetting("downloads.directory", downloads.directory.absoluteString)
        for item in downloads.items {
          try execute("""
            INSERT INTO downloads(id, source, destination, name, status, started_at, fraction)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """, [.text(item.id.uuidString), SQLValue(item.source?.absoluteString), SQLValue(item.destination?.absoluteString),
              .text(item.name), .text(item.status == "downloading" ? "interrupted" : item.status),
              .real(item.startedAt.timeIntervalSince1970), .real(item.status == "completed" ? 1 : 0)])
        }
      }
      if let blocker: LegacyAdBlock = try legacyFile("AdBlock.json", in: directory) {
        try setSetting("adblock.enabled", blocker.enabled ? "1" : "0")
        try setSetting("adblock.identifier", blocker.identifier)
        try setSetting("adblock.updated_at", blocker.updatedAt.map { String($0.timeIntervalSince1970) })
        try setSetting("adblock.rule_count", String(blocker.ruleCount))
      }
      try setSetting("legacy_imported", "1")
    }
  }

  private func legacyFile<T: Decodable>(_ name: String, in directory: URL) throws -> T? {
    let url = directory.appendingPathComponent(name)
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
  }
}

// These types exist solely to read the previous format, never to store state.
private struct LegacySession: Decodable {
  let tabs: [LegacyTab]
  let selectedIndex: Int
}
private struct LegacyTab: Decodable { let kind: TabKind; let url: String? }
private struct LegacyPermissions: Decodable {
  let defaults: [String: String]
  let sites: [String: [String: String]]
}
private struct LegacyDownloads: Decodable { let directory: URL; let items: [LegacyDownload] }
private struct LegacyDownload: Decodable {
  let id: UUID
  let source: URL?
  let destination: URL?
  let name: String
  let status: String
  let startedAt: Date
}
private struct LegacyAdBlock: Decodable {
  let enabled: Bool
  let identifier: String?
  let updatedAt: Date?
  let ruleCount: Int
}
