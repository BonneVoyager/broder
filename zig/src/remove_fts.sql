-- Version 4 was an experimental FTS build. These are derived indexes only.
DROP TRIGGER IF EXISTS tabs_search_insert;
DROP TRIGGER IF EXISTS tabs_search_delete;
DROP TRIGGER IF EXISTS tabs_search_update;
DROP TRIGGER IF EXISTS visits_search_insert;
DROP TRIGGER IF EXISTS visits_search_delete;
DROP TRIGGER IF EXISTS visits_search_update;
DROP TRIGGER IF EXISTS commands_search_insert;
DROP TRIGGER IF EXISTS commands_search_delete;
DROP TRIGGER IF EXISTS commands_search_update;
DROP TABLE IF EXISTS tabs_search;
DROP TABLE IF EXISTS visits_search;
DROP TABLE IF EXISTS commands_search;
-- The covering latest-visit index also supports lookups by URL.
DROP INDEX IF EXISTS visits_by_url;
