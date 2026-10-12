import Combine
import Foundation
import WebKit

@MainActor
public final class BrowserStore: ObservableObject {
  /// These arrays are query results for SwiftUI. SQLite owns tab membership,
  /// order, metadata, selection and the closed-tab list.
  @Published public private(set) var tabs: [BrowserTab] = []
  @Published public private(set) var attachedWebTabs: [BrowserTab] = []
  @Published public private(set) var selectedID: UUID?
  @Published public var historyQuery = "" { didSet { refreshHistory() } }
  @Published public private(set) var historyEntries: [HistoryEntry] = []
  @Published public private(set) var hasMoreHistory = false
  @Published public private(set) var isCommandPalettePresented = false
  @Published public private(set) var paletteInitialText = ""
  @Published public private(set) var paletteOpensNewTab = false
  @Published public private(set) var paletteRequest = UUID()
  @Published public private(set) var findRequest = UUID()
  @Published public private(set) var findNextRequest = UUID()
  public private(set) var findBackwards = false
  public let dialogs = BrowserDialogStore()
  public var isDialogPresented: Bool { dialogs.current != nil || selectedTab?.dialogs.current != nil }
  @Published public var errorMessage: String? {
    didSet {
      guard let errorMessage, errorMessage != oldValue else { return }
      dialogs.present(.init(title: "Broder", message: errorMessage, symbol: "exclamationmark.triangle", cancelAction: "accept")) {
        [weak self] _ in
        if self?.errorMessage == errorMessage { self?.errorMessage = nil }
      }
    }
  }
  public let context: BrowserContext
  public let windowID: UUID
  public var profile: Profile { context.profile }
  public var permissions: PermissionStore { context.permissions }
  public var downloads: DownloadStore { context.downloads }
  public var blocker: AdBlockStore { context.blocker }
  public var zoom: ZoomStore { context.zoom }
  public var linkHandlers: LinkHandlerStore { context.linkHandlers }
  public var passkeys: PasskeyAccess { context.passkeys }
  private var database: BrowserDatabase { context.database }
  private var history: HistoryStore { context.history }
  public var onNewWindow: ((URL?) -> Void)?
  /// A nil destination creates a new window; a window ID targets an existing one.
  public var onMoveTabToWindow: ((UUID, UUID?) -> Void)?
  public var tabWindowDestinations: (() -> [TabWindowDestination])?
  public var onSelectTabInWindow: ((UUID, UUID) -> Void)?
  private var subscriptions: Set<AnyCancellable> = []
  private var liveTabs: [UUID: BrowserTab] = [:]
  private var historyLimit = 100
  public static let attachedTabLimit = 10
  public static let attachedTabIdleTimeout: TimeInterval = 60
  private let now: () -> Date
  private var attachmentExpiryTask: Task<Void, Never>?
  private var attachmentDeadline: TimeInterval?

  public var selectedTab: BrowserTab? { tabs.first { $0.id == selectedID } }
  public var selectedWebTab: BrowserTab? { selectedTab?.kind == .web ? selectedTab : nil }

  public convenience init(profile: Profile) throws { try self.init(context: BrowserContext(profile: profile)) }

  public init(context: BrowserContext, windowID: UUID? = nil, restoreSession: Bool = true, createInitialTab: Bool = true,
    now: @escaping () -> Date = Date.init
  ) {
    self.context = context
    self.now = now
    self.windowID = windowID ?? (restoreSession ? context.windowIDs.first : nil) ?? UUID()
    dialogs.onChange = { [weak self] in self?.dialogDidChange() }
    do {
      try database.execute("INSERT OR IGNORE INTO windows(id, position) VALUES (?, (SELECT COALESCE(MAX(position), -1)+1 FROM windows))",
        [.text(self.windowID.uuidString)])
      try reloadTabs()
      if let selectedID { try recordFocus(selectedID) }
    } catch { errorMessage = "Couldn't restore tabs: \(error.localizedDescription)" }
    context.register(self)
    context.historyChanges.sink { [weak self] in self?.refreshHistory(reset: false) }.store(in: &subscriptions)
    context.blockerChanges.sink { [weak self] in
      guard let self else { return }
      for tab in self.tabs where tab.kind == .web { self.blocker.apply(to: tab.webView.configuration.userContentController) }
    }.store(in: &subscriptions)
    context.zoomChanges.sink { [weak self] origin in
      guard let self else { return }
      for tab in self.tabs where tab.kind == .web {
        if origin == nil || ZoomStore.origin(for: tab.sessionURL) == origin {
          tab.webView.pageZoom = self.zoom.level(for: tab.sessionURL)
        }
      }
    }.store(in: &subscriptions)
    context.permissionChanges.sink { [weak self] kind in
      guard let self else { return }
      for tab in self.tabs where tab.kind == .web {
        switch kind {
        case .camera: tab.webView.setCameraCaptureState(.none, completionHandler: nil)
        case .microphone: tab.webView.setMicrophoneCaptureState(.none, completionHandler: nil)
        case .location: break
        }
      }
    }.store(in: &subscriptions)
    if tabs.isEmpty && createInitialTab { addTab() }
    refreshHistory()
    if selectedWebTab?.urlString.isEmpty == true { presentCommandPalette() }
  }

  deinit { attachmentExpiryTask?.cancel() }

  private func makeTab(id: UUID = UUID(), kind: TabKind, title: String? = nil, configuration: WKWebViewConfiguration? = nil) -> BrowserTab {
    let tab = BrowserTab(id: id, kind: kind, title: title, history: history, permissions: permissions,
      downloads: downloads, blocker: blocker, visitedLinks: context.visitedLinks, zoom: zoom,
      linkHandlers: context.linkHandlers, pageAssets: context.pageAssets, configuration: configuration)
    configure(tab)
    return tab
  }

  private func configure(_ tab: BrowserTab) {
    tab.dialogs.onChange = { [weak self] in self?.dialogDidChange() }
    tab.onOpenTab = { [weak self] url, configuration, select in self?.addTab(url: url, select: select, configuration: configuration) }
    tab.onOpenWindow = { [weak self] url in self?.onNewWindow?(url) }
    tab.onClose = { [weak self, weak tab] in if let tab { self?.closeTab(tab.id) } }
    tab.onURLChange = { [weak self, weak tab] in if let tab { self?.updateMetadata(tab) } }
    tab.onHistoryChange = { [weak context] in context?.historyChanges.send() }
    tab.onError = { [weak self] error in self?.errorMessage = error.localizedDescription }
    tab.onPreviewSize = { [weak self] in
      let size = self?.selectedWebTab?.webView.bounds.size ?? .zero
      return size.width > 0 && size.height > 0 ? size : NSSize(width: 1024, height: 768)
    }
  }

  private func dialogDidChange() {
    if isDialogPresented { dismissCommandPalette() }
    objectWillChange.send()
  }

  private func updateMetadata(_ tab: BrowserTab) {
    do {
      try database.execute("UPDATE tabs SET url=?, title=? WHERE id=?",
        [SQLValue(tab.sessionURL?.absoluteString), .text(tab.title), .text(tab.id.uuidString)])
    } catch { errorMessage = "Couldn't save tab: \(error.localizedDescription)" }
  }

  private func reloadTabs() throws {
    let rows = try database.query("SELECT id, kind, url, title FROM tabs WHERE window_id=? ORDER BY position",
      [.text(windowID.uuidString)]) { (UUID(uuidString: $0.text(0)!)!, TabKind(rawValue: $0.text(1)!)!, $0.text(2), $0.text(3)!) }
    var projection: [BrowserTab] = []
    for (id, kind, address, title) in rows {
      if let tab = liveTabs[id] { projection.append(tab); continue }
      let tab = makeTab(id: id, kind: kind, title: title)
      liveTabs[id] = tab
      projection.append(tab)
      if let address, let url = URL(string: address) { tab.load(url) }
    }
    tabs = projection
    selectedID = try database.query("SELECT selected_tab_id FROM windows WHERE id=?", [.text(windowID.uuidString)]) {
      $0.text(0).flatMap(UUID.init(uuidString:))
    }.first ?? nil
    if !tabs.contains(where: { $0.id == selectedID }), let first = tabs.first {
      try database.execute("UPDATE windows SET selected_tab_id=? WHERE id=?", [.text(first.id.uuidString), .text(windowID.uuidString)])
      selectedID = first.id
    }
    try refreshAttachedTabs()
  }

  /// SQLite supplies the recent-view projection; the container retains only
  /// those live views. The selected page is pinned even after a long read.
  func refreshAttachedTabs() throws {
    let cutoff = now().timeIntervalSince1970 - Self.attachedTabIdleTimeout
    let rows = try database.query("""
      SELECT tabs.id, tab_focus.last_active_at + ?
      FROM tabs JOIN windows ON tabs.window_id=windows.id
        LEFT JOIN tab_focus ON tab_focus.tab_id=tabs.id
      WHERE tabs.window_id=? AND tabs.kind='web'
        AND (tabs.id=windows.selected_tab_id OR tab_focus.last_active_at > ?)
      ORDER BY (tabs.id=windows.selected_tab_id) DESC, tab_focus.sequence DESC
      LIMIT ?
      """, [.real(Self.attachedTabIdleTimeout), .text(windowID.uuidString), .real(cutoff),
        .integer(Int64(Self.attachedTabLimit))]) { (UUID(uuidString: $0.text(0)!)!, $0.real(1)) }
    let projection = rows.compactMap { liveTabs[$0.0] }
    if projection.map(\.id) != attachedWebTabs.map(\.id) { attachedWebTabs = projection }
    scheduleAttachmentExpiry(at: rows.filter { $0.0 != selectedID }.map(\.1).min())
  }

  private func scheduleAttachmentExpiry(at deadline: TimeInterval?) {
    guard deadline != attachmentDeadline else { return }
    attachmentExpiryTask?.cancel()
    attachmentExpiryTask = nil
    attachmentDeadline = deadline
    guard let deadline else { return }
    let delay = max(0.01, deadline - now().timeIntervalSince1970)
    attachmentExpiryTask = Task { @MainActor [weak self] in
      do { try await Task.sleep(for: .seconds(delay)) } catch { return }
      guard let self, self.attachmentDeadline == deadline else { return }
      self.attachmentDeadline = nil
      self.attachmentExpiryTask = nil
      do { try self.refreshAttachedTabs() }
      catch { self.errorMessage = "Couldn't update attached tabs: \(error.localizedDescription)" }
    }
  }

  func releaseAttachedTabs() {
    attachmentExpiryTask?.cancel()
    attachmentExpiryTask = nil
    attachmentDeadline = nil
    attachedWebTabs = []
  }

  private func recordLeavingSelectedTab() throws {
    guard let selectedID else { return }
    try database.execute("UPDATE tab_focus SET last_active_at=? WHERE tab_id=?",
      [.real(now().timeIntervalSince1970), .text(selectedID.uuidString)])
  }

  @discardableResult
  public func addTab(url: URL? = nil, select: Bool = true, configuration: WKWebViewConfiguration? = nil, kind: TabKind = .web) -> BrowserTab {
    if select { selectedWebTab?.cachePreview() }
    let tab = makeTab(kind: kind, configuration: configuration)
    do {
      try database.transaction {
        try database.execute("""
          INSERT INTO tabs(id, window_id, position, kind, url, title)
          VALUES (?, ?, (SELECT COALESCE(MAX(position), -1)+1 FROM tabs WHERE window_id=?), ?, ?, ?)
          """, [.text(tab.id.uuidString), .text(windowID.uuidString), .text(windowID.uuidString), .text(kind.rawValue),
            SQLValue(url?.absoluteString), .text(kind.title)])
        if select || selectedID == nil {
          try recordLeavingSelectedTab()
          try database.execute("UPDATE windows SET selected_tab_id=? WHERE id=?", [.text(tab.id.uuidString), .text(windowID.uuidString)])
          try recordFocus(tab.id)
        }
      }
      liveTabs[tab.id] = tab
      try reloadTabs()
      if select || selectedID == tab.id { dismissCommandPalette() }
      if let url { tab.load(url) }
      if select && url == nil && configuration == nil && kind == .web { presentCommandPalette() }
    } catch { errorMessage = error.localizedDescription; tab.dispose() }
    return tab
  }

  public func activate() {
    context.activeBrowser = self
    do { try database.setSetting("active_window", windowID.uuidString) }
    catch { errorMessage = error.localizedDescription }
  }

  public var windowFrame: String? {
    (try? database.query("SELECT frame FROM windows WHERE id=?", [.text(windowID.uuidString)]) { $0.text(0) }.first) ?? nil
  }
  public func setWindowFrame(_ frame: String) {
    do { try database.execute("UPDATE windows SET frame=? WHERE id=?", [.text(frame), .text(windowID.uuidString)]) }
    catch { errorMessage = error.localizedDescription }
  }
  public func setPageZoom(_ zoom: Double) {
    guard let tab = selectedWebTab else { return }
    context.zoom.setLevel(zoom, for: tab.sessionURL)
  }

  public func selectTab(_ id: UUID) {
    guard tabs.contains(where: { $0.id == id }) else { return }
    if selectedID != id { selectedWebTab?.cachePreview() }
    do {
      try database.transaction {
        if selectedID != id { try recordLeavingSelectedTab() }
        try database.execute("UPDATE windows SET selected_tab_id=? WHERE id=?", [.text(id.uuidString), .text(windowID.uuidString)])
        try recordFocus(id)
      }
      try reloadTabs()
      activate()
      dismissCommandPalette()
      if selectedWebTab?.urlString.isEmpty == true { presentCommandPalette() }
    } catch { errorMessage = error.localizedDescription }
  }
  public func selectTab(at index: Int) { if tabs.indices.contains(index) { selectTab(tabs[index].id) } }
  public func cycleTab(by delta: Int) {
    guard let index = tabs.firstIndex(where: { $0.id == selectedID }) else { return }
    selectTab(at: (index + delta + tabs.count) % tabs.count)
  }

  public func closeTab(_ id: UUID) {
    guard tabs.contains(where: { $0.id == id }) else { return }
    do {
      try database.transaction {
        try database.execute("INSERT INTO closed_tabs(kind, url, title) SELECT kind, url, title FROM tabs WHERE id=?", [.text(id.uuidString)])
        try database.execute("DELETE FROM tabs WHERE id=?", [.text(id.uuidString)])
        try database.execute("DELETE FROM closed_tabs WHERE sequence NOT IN (SELECT sequence FROM closed_tabs ORDER BY sequence DESC LIMIT 20)")
        try selectAfterRemoving(id)
      }
      liveTabs.removeValue(forKey: id)?.dispose()
      try reloadTabs()
      dismissCommandPalette()
      if tabs.isEmpty { addTab() }
      else if selectedWebTab?.urlString.isEmpty == true { presentCommandPalette() }
    } catch { errorMessage = error.localizedDescription }
  }

  private func selectAfterRemoving(_ id: UUID) throws {
    guard selectedID == id else { return }
    let previous = try database.query("""
      SELECT tabs.id FROM tabs LEFT JOIN tab_focus ON tabs.id=tab_focus.tab_id
      WHERE tabs.window_id=? ORDER BY tab_focus.sequence DESC, tabs.position LIMIT 1
      """, [.text(windowID.uuidString)]) { $0.text(0)! }.first
    try database.execute("UPDATE windows SET selected_tab_id=? WHERE id=?",
      [SQLValue(previous), .text(windowID.uuidString)])
    if let previous, let id = UUID(uuidString: previous) { try recordFocus(id) }
  }

  private func recordFocus(_ id: UUID, in windowID: UUID? = nil) throws {
    try database.execute("""
      INSERT INTO tab_focus(tab_id, window_id, sequence, last_active_at)
      VALUES (?, ?, (SELECT COALESCE(MAX(sequence), 0)+1 FROM tab_focus), ?)
      ON CONFLICT(tab_id) DO UPDATE SET window_id=excluded.window_id, sequence=excluded.sequence,
        last_active_at=excluded.last_active_at
      """, [.text(id.uuidString), .text((windowID ?? self.windowID).uuidString), .real(now().timeIntervalSince1970)])
  }

  public func closeOtherTabs(keeping id: UUID) {
    guard tabs.contains(where: { $0.id == id }) else { return }
    for tab in tabs where tab.id != id { closeTab(tab.id) }
    selectTab(id)
  }

  /// Move the database row and selection atomically, then transfer its live view.
  @discardableResult
  public func moveTab(_ id: UUID, to destination: BrowserStore) -> Bool {
    guard destination.context === context, destination !== self,
      tabs.contains(where: { $0.id == id }), let tab = liveTabs[id] else { return false }
    do {
      try database.transaction {
        try destination.recordLeavingSelectedTab()
        try database.execute("""
          UPDATE tabs SET window_id=?, position=(SELECT COALESCE(MAX(position), -1)+1 FROM tabs WHERE window_id=?) WHERE id=?
          """, [.text(destination.windowID.uuidString), .text(destination.windowID.uuidString), .text(id.uuidString)])
        try selectAfterRemoving(id)
        try database.execute("UPDATE windows SET selected_tab_id=? WHERE id=?",
          [.text(id.uuidString), .text(destination.windowID.uuidString)])
        try recordFocus(id, in: destination.windowID)
      }
      liveTabs.removeValue(forKey: id)
      destination.configure(tab)
      destination.liveTabs[id] = tab
      try reloadTabs()
      try destination.reloadTabs()
      dismissCommandPalette()
      if tabs.isEmpty { addTab() }
      destination.activate()
      return true
    } catch { errorMessage = error.localizedDescription; return false }
  }

  public func reorderTab(_ id: UUID, to targetID: UUID) {
    guard id != targetID else { return }
    do {
      try database.transaction {
        var ids = try database.query("SELECT id FROM tabs WHERE window_id=? ORDER BY position",
          [.text(windowID.uuidString)]) { $0.text(0)! }
        guard let from = ids.firstIndex(of: id.uuidString), let to = ids.firstIndex(of: targetID.uuidString) else { return }
        ids.insert(ids.remove(at: from), at: to)
        for (position, id) in ids.enumerated() {
          try database.execute("UPDATE tabs SET position=? WHERE id=?", [.integer(Int64(position)), .text(id)])
        }
      }
      try reloadTabs()
    } catch { errorMessage = error.localizedDescription }
  }

  public func reopenClosedTab() {
    do {
      let saved = try database.transaction {
        let row = try database.query("SELECT sequence, kind, url FROM closed_tabs ORDER BY sequence DESC LIMIT 1") {
          ($0.integer(0), TabKind(rawValue: $0.text(1)!)!, $0.text(2))
        }.first
        if let row { try database.execute("DELETE FROM closed_tabs WHERE sequence=?", [.integer(row.0)]) }
        return row
      }
      guard let (_, kind, address) = saved else { return }
      if kind == .web { addTab(url: address.flatMap(URL.init(string:))) }
      else { openNativeTab(kind) }
    } catch { errorMessage = error.localizedDescription }
  }

  public func navigate(_ text: String) {
    guard let url = Address.resolve(text) else { return }
    if let tab = selectedWebTab { tab.load(url) } else { addTab(url: url) }
  }
  public func focusAddress() { presentCommandPalette(editAddress: true) }
  public func presentNewTabPalette() { presentCommandPalette(newTab: true) }
  public func navigateFromPalette(_ url: URL) {
    let newTab = paletteOpensNewTab
    dismissCommandPalette()
    if newTab { addTab(url: url) } else { navigate(url.absoluteString) }
  }
  public func presentCommandPalette(editAddress: Bool = false, newTab: Bool = false) {
    guard !isDialogPresented else { return }
    paletteOpensNewTab = newTab
    paletteInitialText = editAddress ? selectedWebTab?.urlString ?? "" : ""
    paletteRequest = UUID()
    isCommandPalettePresented = true
  }
  public func dismissCommandPalette() { isCommandPalettePresented = false }
  public func showFind() {
    guard selectedWebTab != nil else { return }
    dismissCommandPalette(); findRequest = UUID()
  }
  public func showWebInspector() {
    guard let tab = selectedWebTab, !tab.urlString.isEmpty else {
      errorMessage = "Open a website to inspect it."
      return
    }
    if !tab.showWebInspector() { errorMessage = "Web Inspector isn't available in this version of WebKit." }
  }
  public func findNext(backwards: Bool = false) {
    guard selectedWebTab != nil else { return }
    findBackwards = backwards; findNextRequest = UUID()
  }
  public func openHistoryEntry(_ entry: HistoryEntry) { if let url = URL(string: entry.url) { addTab(url: url) } }
  public func openNativeTab(_ kind: TabKind) {
    guard kind != .web else { addTab(); return }
    if let tab = tabs.first(where: { $0.kind == kind }) { selectTab(tab.id) } else { addTab(kind: kind) }
    if kind == .history { refreshHistory() }
  }
  public func refreshHistory(reset: Bool = true) {
    if reset { historyLimit = 100 }
    do {
      let entries = try history.entries(matching: historyQuery, limit: historyLimit + 1)
      hasMoreHistory = entries.count > historyLimit
      historyEntries = Array(entries.prefix(historyLimit))
    } catch { errorMessage = "Couldn't read history: \(error.localizedDescription)" }
  }
  public func loadMoreHistory() { historyLimit += 100; refreshHistory(reset: false) }
  public func removeHistoryEntry(_ entry: HistoryEntry) {
    do {
      try history.remove(id: entry.id)
      context.visitedLinks.replace(with: try history.visitedURLs())
      context.historyChanges.send()
    } catch { errorMessage = error.localizedDescription }
  }
  public func clearHistory() {
    do { try history.clear(); context.visitedLinks.replace(with: []); context.historyChanges.send() }
    catch { errorMessage = error.localizedDescription }
  }
}
