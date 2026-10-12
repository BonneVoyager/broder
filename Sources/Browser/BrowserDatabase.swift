import CSQLite
import Foundation

/// One on-disk database. Stores query rows for display; mutations are committed
/// here before their observable projections change. No session serialization.
public final class BrowserDatabase {
  public let url: URL
  private var connection: OpaquePointer?
  private let lock = NSRecursiveLock()
  private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

  public init(url: URL) throws {
    self.url = url
    guard sqlite3_open_v2(url.path, &connection,
      SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
      let error = failure()
      sqlite3_close(connection)
      throw error
    }
    do {
      sqlite3_busy_timeout(connection, 2_000)
      try execute("PRAGMA journal_mode = WAL")
      try execute("PRAGMA foreign_keys = ON")
      let version = try query("PRAGMA user_version") { $0.integer(0) }.first ?? 0
      guard version <= 3 else {
        throw NSError(domain: "Broder.Database", code: 1, userInfo: [NSLocalizedDescriptionKey: "This profile was created by a newer version of Broder."])
      }
      guard sqlite3_create_function_v2(connection, "broder_matches", 2,
        SQLITE_UTF8 | SQLITE_DETERMINISTIC, nil, { context, _, arguments in
          guard let arguments, let query = sqlite3_value_text(arguments[0]),
            let text = sqlite3_value_text(arguments[1]) else { sqlite3_result_int(context, 0); return }
          sqlite3_result_int(context, SearchText.matches(String(cString: query), in: String(cString: text)) ? 1 : 0)
        }, nil, nil, nil) == SQLITE_OK else { throw failure() }
      try transaction {
        try execute(Self.schema)
        if version == 1 {
          let columns = try query("PRAGMA table_info(tabs)") { $0.text(1)! }
          if columns.contains("zoom") {
            let previous = try query("SELECT url, zoom FROM tabs WHERE url IS NOT NULL AND zoom != 1 ORDER BY position") { ($0.text(0)!, $0.real(1)) }
            for (address, level) in previous {
              if let origin = ZoomStore.origin(for: URL(string: address)) {
                try execute("INSERT OR IGNORE INTO site_zoom(origin, level) VALUES (?, ?)", [.text(origin), .real(level)])
              }
            }
            try execute("ALTER TABLE tabs DROP COLUMN zoom")
          }
        }
        if version < 3 {
          let columns = try query("PRAGMA table_info(tab_focus)") { $0.text(1)! }
          if !columns.contains("last_active_at") {
            try execute("ALTER TABLE tab_focus ADD COLUMN last_active_at REAL NOT NULL DEFAULT 0")
          }
        }
        try execute(Self.commands)
        try execute("PRAGMA user_version = 3")
      }
    } catch {
      sqlite3_close(connection)
      connection = nil
      throw error
    }
  }

  deinit { sqlite3_close(connection) }

  func execute(_ sql: String, _ bindings: [SQLValue] = []) throws {
    lock.lock(); defer { lock.unlock() }
    if bindings.isEmpty {
      guard sqlite3_exec(connection, sql, nil, nil, nil) == SQLITE_OK else { throw failure() }
      return
    }
    let statement = try prepare(sql, bindings)
    defer { sqlite3_finalize(statement) }
    guard sqlite3_step(statement) == SQLITE_DONE else { throw failure() }
  }

  func query<T>(_ sql: String, _ bindings: [SQLValue] = [], row: (SQLRow) throws -> T) throws -> [T] {
    lock.lock(); defer { lock.unlock() }
    let statement = try prepare(sql, bindings)
    defer { sqlite3_finalize(statement) }
    var rows: [T] = []
    while true {
      switch sqlite3_step(statement) {
      case SQLITE_ROW: rows.append(try row(SQLRow(statement: statement)))
      case SQLITE_DONE: return rows
      default: throw failure()
      }
    }
  }

  @discardableResult
  func transaction<T>(_ body: () throws -> T) throws -> T {
    lock.lock(); defer { lock.unlock() }
    try execute("BEGIN IMMEDIATE")
    do {
      let result = try body()
      try execute("COMMIT")
      return result
    } catch { try? execute("ROLLBACK"); throw error }
  }

  var lastInsertID: Int64 { sqlite3_last_insert_rowid(connection) }

  func setting(_ key: String) throws -> String? {
    try query("SELECT value FROM settings WHERE key = ?", [.text(key)]) { $0.text(0) }.first ?? nil
  }

  func setSetting(_ key: String, _ value: String?) throws {
    if let value {
      try execute("INSERT INTO settings(key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value=excluded.value",
        [.text(key), .text(value)])
    } else { try execute("DELETE FROM settings WHERE key = ?", [.text(key)]) }
  }

  private func prepare(_ sql: String, _ bindings: [SQLValue]) throws -> OpaquePointer {
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(connection, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw failure() }
    do {
      for (offset, value) in bindings.enumerated() {
        let index = Int32(offset + 1)
        let status: Int32
        switch value {
        case .text(let text): status = sqlite3_bind_text(statement, index, text, -1, transient)
        case .integer(let number): status = sqlite3_bind_int64(statement, index, number)
        case .real(let number): status = sqlite3_bind_double(statement, index, number)
        case .blob(let data):
          status = data.withUnsafeBytes { sqlite3_bind_blob(statement, index, $0.baseAddress, Int32(data.count), transient) }
        case .null: status = sqlite3_bind_null(statement, index)
        }
        guard status == SQLITE_OK else { throw failure() }
      }
      return statement
    } catch { sqlite3_finalize(statement); throw error }
  }

  private func failure() -> NSError {
    NSError(domain: "Broder.Database", code: Int(sqlite3_errcode(connection)), userInfo: [
      NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(connection)),
    ])
  }

  private static let schema = """
    CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS windows (
      id TEXT PRIMARY KEY, position INTEGER NOT NULL, selected_tab_id TEXT, frame TEXT
    );
    CREATE TABLE IF NOT EXISTS tabs (
      id TEXT PRIMARY KEY, window_id TEXT NOT NULL REFERENCES windows(id) ON DELETE CASCADE,
      position INTEGER NOT NULL, kind TEXT NOT NULL, url TEXT, title TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS tabs_by_window ON tabs(window_id, position);
    CREATE TABLE IF NOT EXISTS tab_focus (
      tab_id TEXT PRIMARY KEY REFERENCES tabs(id) ON DELETE CASCADE,
      window_id TEXT NOT NULL REFERENCES windows(id) ON DELETE CASCADE,
      sequence INTEGER NOT NULL, last_active_at REAL NOT NULL DEFAULT 0
    );
    CREATE TABLE IF NOT EXISTS closed_tabs (
      sequence INTEGER PRIMARY KEY, kind TEXT NOT NULL, url TEXT, title TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS permission_sites (origin TEXT PRIMARY KEY);
    CREATE TABLE IF NOT EXISTS permission_overrides (
      origin TEXT NOT NULL REFERENCES permission_sites(origin) ON DELETE CASCADE,
      kind TEXT NOT NULL, decision TEXT NOT NULL, PRIMARY KEY(origin, kind)
    );
    CREATE TABLE IF NOT EXISTS downloads (
      id TEXT PRIMARY KEY, source TEXT, destination TEXT, name TEXT NOT NULL,
      status TEXT NOT NULL, started_at REAL NOT NULL, received_bytes INTEGER NOT NULL DEFAULT 0,
      total_bytes INTEGER NOT NULL DEFAULT 0, fraction REAL NOT NULL DEFAULT 0,
      error TEXT, resume_data BLOB
    );
    CREATE TABLE IF NOT EXISTS visits (
      id INTEGER PRIMARY KEY, url TEXT NOT NULL, title TEXT NOT NULL, visited_at REAL NOT NULL
    );
    CREATE INDEX IF NOT EXISTS visits_by_date ON visits(visited_at DESC, id DESC);
    CREATE INDEX IF NOT EXISTS visits_by_url ON visits(url);
    CREATE TABLE IF NOT EXISTS visit_links (
      visit_id INTEGER NOT NULL REFERENCES visits(id) ON DELETE CASCADE,
      url TEXT NOT NULL, PRIMARY KEY(visit_id, url)
    );
    CREATE TABLE IF NOT EXISTS commands (
      id TEXT PRIMARY KEY, title TEXT NOT NULL, shortcut TEXT NOT NULL, symbol TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS filters (name TEXT PRIMARY KEY, source TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS site_zoom (origin TEXT PRIMARY KEY, level REAL NOT NULL CHECK(level BETWEEN 0.5 AND 3));
    CREATE TABLE IF NOT EXISTS link_preferences (
      scope TEXT PRIMARY KEY, bundle_id TEXT NOT NULL, app_name TEXT NOT NULL,
      decision TEXT NOT NULL CHECK(decision IN ('open', 'browser')), sample_url TEXT NOT NULL
    );
    """

  private static let commands = """
    INSERT INTO commands(id, title, shortcut, symbol) VALUES
      ('newTab', 'New Tab', '⌘T', 'plus'),
      ('newWindow', 'New Window', '⌘N', 'macwindow.badge.plus'),
      ('history', 'Show History', '⌘Y', 'clock'),
      ('downloads', 'Show Downloads', '⌥⌘L', 'arrow.down.circle'),
      ('settings', 'Settings', '⌘,', 'gearshape'),
      ('reload', 'Reload Page', '⌘R', 'arrow.clockwise'),
      ('back', 'Go Back', '⌘[', 'chevron.left'),
      ('forward', 'Go Forward', '⌘]', 'chevron.right'),
      ('reopen', 'Reopen Closed Tab', '⇧⌘T', 'arrow.uturn.backward'),
      ('find', 'Find on Page', '⌘F', 'doc.text.magnifyingglass'),
      ('inspector', 'Show Web Inspector', '⌥⌘I', 'hammer'),
      ('quit', 'Quit Broder', '⌘Q', 'power')
    ON CONFLICT(id) DO UPDATE SET title=excluded.title, shortcut=excluded.shortcut, symbol=excluded.symbol;
    """
}

enum SQLValue {
  case text(String), integer(Int64), real(Double), blob(Data), null
  init(_ value: String?) { self = value.map(Self.text) ?? .null }
  init(_ value: Data?) { self = value.map(Self.blob) ?? .null }
}

/// A view onto a SQLite result row, valid only inside a query callback.
struct SQLRow {
  let statement: OpaquePointer
  func text(_ column: Int32) -> String? { sqlite3_column_text(statement, column).map { String(cString: $0) } }
  func integer(_ column: Int32) -> Int64 { sqlite3_column_int64(statement, column) }
  func real(_ column: Int32) -> Double { sqlite3_column_double(statement, column) }
  func data(_ column: Int32) -> Data? {
    guard let pointer = sqlite3_column_blob(statement, column) else { return nil }
    return Data(bytes: pointer, count: Int(sqlite3_column_bytes(statement, column)))
  }
}

enum SearchText {
  static func normalize(_ text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
      .map { "-_‐‑‒–—".contains($0) ? " " : String($0) }.joined()
  }
  static func matches(_ query: String, in text: String) -> Bool {
    let text = normalize(text)
    return normalize(query).split(whereSeparator: \.isWhitespace).allSatisfy { text.contains($0) }
  }
}
