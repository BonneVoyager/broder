CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS windows (
  id TEXT PRIMARY KEY, position INTEGER NOT NULL, selected_tab_id TEXT, frame TEXT
);
CREATE TABLE IF NOT EXISTS tabs (
  id TEXT PRIMARY KEY, window_id TEXT NOT NULL REFERENCES windows(id) ON DELETE CASCADE,
  position INTEGER NOT NULL, kind TEXT NOT NULL, url TEXT, title TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS tabs_by_url ON tabs(url);
CREATE INDEX IF NOT EXISTS tabs_by_window ON tabs(window_id, position);
CREATE TABLE IF NOT EXISTS tab_sources (
  tab_id TEXT PRIMARY KEY REFERENCES tabs(id) ON DELETE CASCADE,
  source_tab_id TEXT NOT NULL REFERENCES tabs(id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS tabs_by_source ON tab_sources(source_tab_id);
CREATE TABLE IF NOT EXISTS tab_focus (
  tab_id TEXT PRIMARY KEY REFERENCES tabs(id) ON DELETE CASCADE,
  window_id TEXT NOT NULL REFERENCES windows(id) ON DELETE CASCADE,
  sequence INTEGER NOT NULL, last_active_at REAL NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS closed_tabs (
  sequence INTEGER PRIMARY KEY, kind TEXT NOT NULL, url TEXT, title TEXT NOT NULL,
  closed_at REAL NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS closed_windows (
  sequence INTEGER PRIMARY KEY, frame TEXT, selected_tab_id TEXT,
  closed_at REAL NOT NULL
);
CREATE TABLE IF NOT EXISTS closed_window_tabs (
  window_sequence INTEGER NOT NULL REFERENCES closed_windows(sequence) ON DELETE CASCADE,
  id TEXT NOT NULL, position INTEGER NOT NULL, kind TEXT NOT NULL, url TEXT,
  title TEXT NOT NULL, source_tab_id TEXT,
  PRIMARY KEY(window_sequence,id)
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
CREATE INDEX IF NOT EXISTS visits_palette_latest ON visits(url, visited_at DESC, id DESC);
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

