INSERT INTO commands(id, title, shortcut, symbol) VALUES
  ('newTab', 'New Tab', '⌘T', 'plus'),
  ('newPrivateWindow', 'New Private Window', '⇧⌘N', 'lock.shield'),
  ('newWindow', 'New Window', '⌘N', 'macwindow.badge.plus'),
  ('history', 'Show History', '⌘Y', 'clock'),
  ('downloads', 'Show Downloads', '⌥⌘L', 'arrow.down.circle'),
  ('settings', 'Settings', '⌘,', 'gearshape'),
  ('extensions', 'Extensions', '', 'puzzlepiece.extension'),
  ('reload', 'Reload Page', '⌘R', 'arrow.clockwise'),
  ('back', 'Go Back', '⌘[', 'chevron.left'),
  ('forward', 'Go Forward', '⌘]', 'chevron.right'),
  ('reopen', 'Reopen Last Closed', '⇧⌘T', 'arrow.uturn.backward'),
  ('reopenTab', 'Reopen Closed Tab', '', 'plus.square.on.square'),
  ('reopenWindow', 'Reopen Closed Window', '', 'macwindow'),
  ('find', 'Find on Page', '⌘F', 'doc.text.magnifyingglass'),
  ('inspector', 'Show Web Inspector', '⌥⌘I', 'hammer'),
  ('openFile', 'Open File', '⌘O', 'folder'),
  ('savePage', 'Save Page As', '⌘S', 'square.and.arrow.down'),
  ('print', 'Print Page', '⌘P', 'printer'),
  ('fullscreen', 'Toggle Full Screen', '⌃⌘F', 'arrow.up.left.and.arrow.down.right'),
  ('minimize', 'Minimize Window', '⌘M', 'minus'),
  ('quit', 'Quit Broder', '⌘Q', 'power')
ON CONFLICT(id) DO UPDATE SET title=excluded.title, shortcut=excluded.shortcut, symbol=excluded.symbol;

