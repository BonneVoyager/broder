import AppKit
import Foundation
import Testing
@testable import Browser

private func databaseProfile() throws -> Profile {
  try Profile(directory: FileManager.default.temporaryDirectory.appendingPathComponent("broder-database-\(UUID())"))
}

private func writeLegacy(_ object: Any, named name: String, in profile: Profile) throws {
  try JSONSerialization.data(withJSONObject: object).write(to: profile.directory.appendingPathComponent(name))
}

struct DatabaseTests {
  @Test @MainActor func titleBarDragSurfacePassesTabsAndControlsThrough() {
    let parent = FlippedView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    let drag = WindowDragView(frame: NSRect(x: 13, y: 7, width: 680, height: 32))
    parent.addSubview(drag)
    drag.exclusions = [NSRect(x: 0, y: 0, width: 76, height: 32),
      NSRect(x: 84, y: 4, width: 154, height: 24), NSRect(x: 644, y: 4, width: 24, height: 24)]
    #expect(drag.hitTest(NSPoint(x: 393, y: 23)) === drag)
    #expect(drag.hitTest(NSPoint(x: 113, y: 23)) == nil)
    #expect(drag.hitTest(NSPoint(x: 43, y: 23)) == nil)
    #expect(drag.hitTest(NSPoint(x: 663, y: 23)) == nil)
    #expect(drag.hitTest(NSPoint(x: 393, y: 60)) == nil)
    drag.enabled = false
    #expect(drag.hitTest(NSPoint(x: 393, y: 23)) == nil)
  }

  @Test @MainActor func sessionImageCachesEnforceEntryAndByteLimits() {
    let entries = SessionImageCache(countLimit: 3, costLimit: 100)
    for index in 0..<20 { entries.insert(nil, for: String(index), cost: 1) }
    #expect(entries.count == 3 && entries.cost == 3)
    #expect(entries.value(for: "16") == nil)
    #expect(entries.value(for: "17") != nil)
    entries.insert(nil, for: "20", cost: 1)
    #expect(entries.value(for: "18") == nil) // 17 was used more recently.
    let bytes = SessionImageCache(countLimit: 10, costLimit: 100)
    bytes.insert(nil, for: "a", cost: 60)
    bytes.insert(nil, for: "b", cost: 60)
    #expect(bytes.cost == 60 && bytes.value(for: "a") == nil)
    bytes.insert(nil, for: "too-big", cost: 101)
    #expect(bytes.cost == 60 && bytes.value(for: "too-big") == nil)
    var now = Date(timeIntervalSince1970: 0)
    let retry = SessionImageCache(countLimit: 3, costLimit: 100, now: { now })
    retry.insert(nil, for: "offline", cost: 1, lifetime: 60)
    #expect(retry.value(for: "offline") != nil)
    now = now.addingTimeInterval(61)
    #expect(retry.value(for: "offline") == nil && retry.count == 0)
  }
  @Test @MainActor func newTabPaletteCreatesATabOnlyWhenAnAddressIsSubmitted() throws {
    _ = NSApplication.shared
    let profile = try databaseProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let store = try BrowserStore(profile: profile)
    defer { for tab in store.tabs { tab.dispose() } }
    store.navigate("https://example.test/original")
    let original = try #require(store.selectedWebTab)
    let id = store.selectedID
    store.presentNewTabPalette()
    #expect(store.isCommandPalettePresented && store.paletteOpensNewTab)
    #expect(store.tabs.count == 1 && store.selectedID == id)
    store.dismissCommandPalette()
    #expect(store.tabs.count == 1)
    store.presentNewTabPalette()
    let url = URL(string: "https://example.test/new")!
    store.navigateFromPalette(url)
    #expect(store.tabs.count == 2 && store.selectedID != id)
    #expect(original.sessionURL?.absoluteString == "https://example.test/original")
    #expect(store.selectedWebTab?.sessionURL == url)
    store.focusAddress()
    #expect(!store.paletteOpensNewTab)
    #expect(store.paletteInitialText == url.absoluteString)
    store.navigateFromPalette(URL(string: "https://example.test/edited")!)
    #expect(store.tabs.count == 2)
    #expect(store.selectedWebTab?.sessionURL?.path == "/edited")
  }

  @Test func transactionRollsBackAndDataIsVisibleToAnotherConnection() throws {
    let profile = try databaseProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let database = try BrowserDatabase(url: profile.databaseURL)
    #expect(throws: (any Error).self) {
      try database.transaction {
        try database.setSetting("example", "uncommitted")
        try database.execute("INSERT INTO nonexistent_table VALUES (1)")
      }
    }
    #expect(try database.setting("example") == nil)
    try database.setSetting("example", "committed")
    let reader = try BrowserDatabase(url: profile.databaseURL)
    #expect(try reader.setting("example") == "committed")
  }

  @Test func importsAllLegacyFilesOnceAndPreservesVisitedAliases() throws {
    let profile = try databaseProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let history = try HistoryStore(url: profile.directory.appendingPathComponent("History.sqlite"))
    let visit = try #require(try history.record(url: URL(string: "https://example.com/final")!, title: "Type-safe Swift",
      aliases: [URL(string: "https://example.com/redirect")!]))
    try writeLegacy(["tabs": [["kind": "web", "url": "https://example.com/final"], ["kind": "settings"]], "selectedIndex": 1], named: "Session.json", in: profile)
    try writeLegacy(["defaults": ["camera": "block"], "sites": ["https://example.com": ["microphone": "allow"]]], named: "Permissions.json", in: profile)
    let downloadID = UUID()
    try writeLegacy(["directory": profile.directory.absoluteString, "items": [["id": downloadID.uuidString,
      "name": "report.txt", "status": "completed", "startedAt": 0, "source": "https://example.com/report",
      "destination": profile.directory.appendingPathComponent("report.txt").absoluteString]]], named: "Downloads.json", in: profile)
    try writeLegacy(["enabled": false, "identifier": "legacy-filter", "ruleCount": 123, "updatedAt": 0], named: "AdBlock.json", in: profile)
    let database = try BrowserDatabase(url: profile.databaseURL)
    try database.importLegacyFiles(from: profile)
    #expect(try database.query("SELECT id FROM visits") { $0.integer(0) } == [visit])
    #expect(try database.query("SELECT url FROM visit_links") { $0.text(0)! } == ["https://example.com/redirect"])
    #expect(try database.query("SELECT kind FROM tabs ORDER BY position") { $0.text(0)! } == ["web", "settings"])
    #expect(try database.query("SELECT kind FROM tabs JOIN windows ON tabs.id=windows.selected_tab_id") { $0.text(0)! } == ["settings"])
    #expect(try database.setting("permission.camera") == "block")
    #expect(try database.query("SELECT decision FROM permission_overrides") { $0.text(0)! } == ["allow"])
    #expect(try database.query("SELECT id FROM downloads") { $0.text(0)! } == [downloadID.uuidString])
    #expect(try database.setting("adblock.identifier") == "legacy-filter")
    try database.execute("DELETE FROM visits")
    try database.setSetting("permission.camera", "ask")
    try database.importLegacyFiles(from: profile)
    #expect(try database.query("SELECT count(*) FROM visits") { $0.integer(0) } == [0])
    #expect(try database.setting("permission.camera") == "ask")
  }

  @Test func failedLegacyImportIsAtomicAndCanBeRetried() throws {
    let profile = try databaseProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let history = try HistoryStore(url: profile.directory.appendingPathComponent("History.sqlite"))
    try history.record(url: URL(string: "https://example.com")!, title: "Preserved")
    try Data("invalid JSON".utf8).write(to: profile.directory.appendingPathComponent("Permissions.json"))
    let database = try BrowserDatabase(url: profile.databaseURL)
    #expect(throws: (any Error).self) { try database.importLegacyFiles(from: profile) }
    #expect(try database.setting("legacy_imported") == nil)
    #expect(try database.query("SELECT count(*) FROM visits") { $0.integer(0) } == [0])
    try writeLegacy(["defaults": [:], "sites": [:]], named: "Permissions.json", in: profile)
    try database.importLegacyFiles(from: profile)
    #expect(try database.query("SELECT count(*) FROM visits") { $0.integer(0) } == [1])
  }

  @Test @MainActor func zoomDefaultsOverridesAndVersionOneMigrationPersist() throws {
    let profile = try databaseProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let database = try BrowserDatabase(url: profile.databaseURL)
    let zoom = ZoomStore(database: database)
    zoom.setDefaultLevel(1.25)
    zoom.setLevel(1.5, for: URL(string: "https://Example.COM/a")!)
    #expect(zoom.level(for: URL(string: "https://example.com/b")) == 1.5)
    #expect(zoom.level(for: URL(string: "http://example.com/")) == 1.25)
    zoom.setLevel(8, forOrigin: "https://example.com")
    #expect(zoom.level(forOrigin: "https://example.com") == 3)
    zoom.remove(origin: "https://example.com")
    let reopened = ZoomStore(database: try BrowserDatabase(url: profile.databaseURL))
    #expect(reopened.defaultLevel == 1.25)
    #expect(reopened.origins.isEmpty)
    // Recreate the short-lived version-one tab-zoom format.
    try database.execute("ALTER TABLE tabs ADD COLUMN zoom REAL NOT NULL DEFAULT 1")
    try database.execute("INSERT INTO windows(id, position) VALUES ('old-window', 0)")
    try database.execute("INSERT INTO tabs(id, window_id, position, kind, title, url, zoom) VALUES ('old-tab', 'old-window', 0, 'web', 'Old', 'https://legacy.test/a', 1.4)")
    try database.execute("PRAGMA user_version=1")
    let migrated = try BrowserDatabase(url: profile.databaseURL)
    #expect(ZoomStore(database: migrated).level(forOrigin: "https://legacy.test") == 1.4)
    #expect(!(try migrated.query("PRAGMA table_info(tabs)") { $0.text(1)! }).contains("zoom"))
  }

  @Test @MainActor func commandScrollZoomIsHandledByTheWebView() throws {
    _ = NSApplication.shared
    let view = BrowserWebView()
    var received: Double?
    view.onCommandScrollZoom = { received = $0 }
    let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0))
    event.flags = .maskCommand
    view.scrollWheel(with: try #require(NSEvent(cgEvent: event)))
    #expect(received == 1.1)
  }

  @Test @MainActor func searchQueriesSQLiteAndMatchesHyphensWordsAndAccents() throws {
    _ = NSApplication.shared
    let profile = try databaseProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let store = try BrowserStore(profile: profile)
    defer { for tab in store.tabs { tab.dispose() } }
    let tab = try #require(store.selectedTab)
    // Changing the row directly must change search without rebuilding an index.
    try store.context.database.execute("UPDATE tabs SET title=? WHERE id=?", [.text("Café: Type-safe HTML"), .text(tab.id.uuidString)])
    #expect(store.search("type safe").contains { $0.tabID == tab.id })
    #expect(store.search("SAFE cafe typ").contains { $0.tabID == tab.id })
    #expect(!store.search("type unsafe").contains { $0.tabID == tab.id })
    #expect(store.search("find page").contains { $0.action == "find" })
    #expect(store.search("web inspector").contains { $0.action == "inspector" && $0.subtitle == "⌥⌘I" })
    let other = BrowserStore(context: store.context, restoreSession: false)
    defer { for tab in other.tabs { tab.dispose() } }
    #expect(other.search("type safe").first?.windowID == store.windowID)
  }

  @Test @MainActor func closingActiveTabReturnsToPreviousSelectionRegardlessOfTabOrder() throws {
    _ = NSApplication.shared
    let profile = try databaseProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let store = try BrowserStore(profile: profile)
    let original = try #require(store.selectedID)
    store.openNativeTab(.settings)
    let settings = try #require(store.selectedID)
    store.openNativeTab(.history)
    let lastOnBar = try #require(store.selectedID)
    store.selectTab(original)
    let link = store.addTab()
    store.closeTab(link.id)
    #expect(store.selectedID == original)
    store.selectTab(settings)
    store.selectTab(original)
    store.reorderTab(original, to: lastOnBar)
    store.closeTab(original)
    #expect(store.selectedID == settings)
    let restored = try BrowserStore(profile: profile)
    restored.closeTab(settings)
    #expect(restored.selectedID == lastOnBar)
    for tab in store.tabs + restored.tabs { tab.dispose() }
  }

  @Test @MainActor func reorderedTabsWindowsZoomAndClosedTabsRestoreFromSQLite() throws {
    _ = NSApplication.shared
    let profile = try databaseProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let context = try BrowserContext(profile: profile)
    let first = BrowserStore(context: context)
    let web = try #require(first.selectedWebTab)
    context.zoom.setDefaultLevel(1.4)
    first.setWindowFrame("{{100, 100}, {900, 700}}")
    first.openNativeTab(.settings)
    let settings = try #require(first.selectedID)
    first.openNativeTab(.history)
    let selected = first.selectedID
    let views = first.tabs.map { $0.id }
    first.reorderTab(web.id, to: try #require(first.tabs.last?.id))
    #expect(first.tabs.map(\.id) == [views[1], views[2], views[0]])
    #expect(first.selectedID == selected)
    #expect(first.tabs.last?.webView === web.webView)
    first.closeTab(settings)
    let second = BrowserStore(context: context, restoreSession: false)
    second.openNativeTab(.downloads)
    second.activate()
    let restoredContext = try BrowserContext(profile: profile)
    #expect(restoredContext.windowIDs == [first.windowID, second.windowID])
    #expect(restoredContext.activeWindowID == second.windowID)
    let restored = BrowserStore(context: restoredContext, windowID: first.windowID)
    #expect(restored.tabs.map(\.id) == first.tabs.map(\.id))
    #expect(restored.selectedID == selected)
    #expect(restored.windowFrame == first.windowFrame)
    #expect(restored.tabs.first(where: { $0.id == web.id })?.webView.pageZoom == 1.4)
    restored.reopenClosedTab()
    #expect(restored.selectedTab?.kind == .settings)
    let files = try FileManager.default.contentsOfDirectory(atPath: profile.directory.path)
    #expect(!files.contains { $0.hasSuffix(".json") || $0 == "History.sqlite" })
    for tab in first.tabs + second.tabs + restored.tabs { tab.dispose() }
  }
}

@MainActor
private final class FlippedView: NSView {
  override var isFlipped: Bool { true }
}
