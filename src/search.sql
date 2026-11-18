-- Categories: commands (-1, typed queries only), current-window tabs (0),
-- other-window tabs (1), the tab the user just left (2), history (3),
-- commands (4, empty query). ?5 caps the matches. The caller places its search
-- suggestion after any leading commands, so a typed query searches before
-- switching tabs.
WITH previous_tab AS (
  -- While typing, the tab the user just left is the one they least need found.
  SELECT tab_id AS id FROM tab_focus
  WHERE ?2 != '' AND window_id=?1 AND tab_id IS NOT ?3
  ORDER BY sequence DESC LIMIT 1
), tab_matches AS (
  SELECT 'tab-' || id AS result_id, title,
    'Switch to tab · ' || COALESCE(url, title) AS subtitle,
    'square.on.square' AS symbol, 'tab' AS action, url, id AS tab_id, window_id,
    CASE WHEN id IN (SELECT id FROM previous_tab) THEN 2
      WHEN window_id=?1 THEN 0 ELSE 1 END AS category, position, 0 AS recency
  FROM tabs
  WHERE broder_matches(?2,title,url) AND id IS NOT ?3
  ORDER BY category, position LIMIT ?5
), recent_visits AS MATERIALIZED (
  SELECT * FROM visits ORDER BY visited_at DESC,id DESC LIMIT 256
), recent_matches AS MATERIALIZED (
  SELECT 'history-' || v.id AS result_id, v.title, v.url AS subtitle,
    'clock' AS symbol, 'history' AS action, v.url, NULL AS tab_id, NULL AS window_id,
    3 AS category, 0 AS position, v.visited_at AS recency
  FROM recent_visits AS v
  WHERE broder_matches(?2,v.title,v.url)
    AND v.id=(SELECT newest.id FROM visits AS newest WHERE newest.url=v.url
      ORDER BY newest.visited_at DESC, newest.id DESC LIMIT 1)
    AND NOT EXISTS (SELECT 1 FROM tabs WHERE tabs.url=v.url)
  ORDER BY v.visited_at DESC, v.id DESC
  LIMIT max(0, ?5 - (SELECT count(*) FROM tab_matches))
), history_matches AS (
  SELECT * FROM recent_matches
  WHERE (SELECT count(*) FROM recent_matches) >= max(0,?5-(SELECT count(*) FROM tab_matches))
  UNION ALL
  SELECT * FROM (
  SELECT 'history-' || v.id AS result_id, v.title, v.url AS subtitle,
    'clock' AS symbol, 'history' AS action, v.url, NULL AS tab_id, NULL AS window_id,
    3 AS category, 0 AS position, v.visited_at AS recency
  FROM visits AS v NOT INDEXED
  WHERE (SELECT count(*) FROM recent_matches) < max(0,?5-(SELECT count(*) FROM tab_matches))
    AND broder_matches(?2,v.title,v.url)
    AND v.id=(SELECT newest.id FROM visits AS newest WHERE newest.url=v.url
      ORDER BY newest.visited_at DESC, newest.id DESC LIMIT 1)
    AND NOT EXISTS (SELECT 1 FROM tabs WHERE tabs.url=v.url)
  ORDER BY v.visited_at DESC, v.id DESC
  LIMIT CASE WHEN (SELECT count(*) FROM recent_matches) < max(0,?5-(SELECT count(*) FROM tab_matches))
    THEN max(0,?5-(SELECT count(*) FROM tab_matches)) ELSE 0 END
)
), command_labels AS (
  SELECT id, CASE WHEN id='toggleTabOrientation' AND ?4
    THEN 'Switch to Horizontal Tabs' ELSE title END AS title,
    shortcut, symbol, rowid AS position
  FROM commands
), results AS (
  SELECT * FROM tab_matches
  UNION ALL
  SELECT * FROM history_matches
  UNION ALL
  SELECT 'command-' || id, title, shortcut, symbol, id, NULL, NULL, NULL,
    CASE WHEN ?2 = '' THEN 4 ELSE -1 END, position, 0
  FROM command_labels
  WHERE broder_matches(?2,title,NULL)
)
SELECT result_id, title, subtitle, symbol, action, url, tab_id, window_id
FROM results ORDER BY category, recency DESC, position LIMIT ?5
