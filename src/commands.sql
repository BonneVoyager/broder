INSERT INTO commands(id, title, shortcut, symbol) VALUES
  ('newTab', 'New Tab', '⌘T', 'plus'),
  ('newPrivateWindow', 'New Private Window', '⇧⌘N', 'lock.shield'),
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

