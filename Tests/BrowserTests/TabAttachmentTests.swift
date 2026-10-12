import AppKit
import Foundation
import Testing
@testable import Browser

@Suite(.serialized)
@MainActor
struct TabAttachmentTests {
  private func profile() throws -> Profile {
    _ = NSApplication.shared
    return try Profile(directory: FileManager.default.temporaryDirectory.appendingPathComponent("broder-attachments-\(UUID())"))
  }

  @Test func pagesExpireOneMinuteAfterLeavingAndSelectedPageStaysAttached() throws {
    let profile = try profile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    var now = Date(timeIntervalSince1970: 1_000)
    let store = BrowserStore(context: try BrowserContext(profile: profile), now: { now })
    defer { for tab in store.tabs { tab.dispose() } }
    let first = try #require(store.selectedWebTab)
    // Reading a page for several minutes must not evict the selected view.
    now = now.addingTimeInterval(300)
    try store.refreshAttachedTabs()
    #expect(store.attachedWebTabs.map(\.id) == [first.id])
    let second = store.addTab()
    #expect(store.attachedWebTabs.map(\.id) == [second.id, first.id])
    now = now.addingTimeInterval(59)
    try store.refreshAttachedTabs()
    #expect(store.attachedWebTabs.count == 2)
    now = now.addingTimeInterval(1)
    try store.refreshAttachedTabs()
    #expect(store.attachedWebTabs.map(\.id) == [second.id])
    #expect(store.tabs.contains { $0 === first })
    now = now.addingTimeInterval(300)
    store.selectTab(first.id)
    #expect(store.attachedWebTabs.map(\.id) == [first.id, second.id])
    now = now.addingTimeInterval(60)
    try store.refreshAttachedTabs()
    #expect(store.attachedWebTabs.map(\.id) == [first.id])
  }

  @Test func tenViewLimitUsesRecentSelectionAndIgnoresBackgroundOpensAndTabOrder() throws {
    let profile = try profile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    var now = Date(timeIntervalSince1970: 1_000)
    let store = BrowserStore(context: try BrowserContext(profile: profile), now: { now })
    defer { for tab in store.tabs { tab.dispose() } }
    var opened = [try #require(store.selectedWebTab)]
    for _ in 0..<12 {
      now = now.addingTimeInterval(1)
      opened.append(store.addTab())
      #expect(store.attachedWebTabs.count <= 10)
    }
    #expect(store.attachedWebTabs.map(\.id) == Array(opened.suffix(10).reversed()).map(\.id))
    let background = store.addTab(select: false)
    #expect(!store.attachedWebTabs.contains { $0.id == background.id })
    let lastViewed = store.attachedWebTabs.map(\.id)
    store.reorderTab(opened.last!.id, to: opened.first!.id)
    #expect(store.attachedWebTabs.map(\.id) == lastViewed)
    now = now.addingTimeInterval(1)
    store.selectTab(opened.first!.id)
    #expect(store.attachedWebTabs.first?.id == opened.first!.id)
    #expect(store.attachedWebTabs.count == 10)
    #expect(!store.attachedWebTabs.contains { $0.id == opened[3].id })
    let closed = store.attachedWebTabs[1]
    store.closeTab(closed.id)
    #expect(store.attachedWebTabs.count == 10) // Backfill from another recent tab.
    #expect(!store.attachedWebTabs.contains { $0.id == closed.id })
  }

  @Test func recentActivityRestoresFromSQLiteAndFollowsTabsBetweenWindows() throws {
    let profile = try profile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    var now = Date(timeIntervalSince1970: 1_000)
    let context = try BrowserContext(profile: profile)
    let source = BrowserStore(context: context, now: { now })
    let original = try #require(source.selectedWebTab)
    now = now.addingTimeInterval(10)
    let moved = source.addTab()
    let destination = BrowserStore(context: context, restoreSession: false, now: { now })
    let destinationOriginal = try #require(destination.selectedWebTab)
    #expect(source.moveTab(moved.id, to: destination))
    #expect(source.attachedWebTabs.map(\.id) == [original.id])
    #expect(destination.attachedWebTabs.map(\.id) == [moved.id, destinationOriginal.id])
    #expect(destination.attachedWebTabs.first === moved)
    let restored = BrowserStore(context: try BrowserContext(profile: profile), windowID: destination.windowID, now: { now })
    defer { for tab in source.tabs + destination.tabs + restored.tabs { tab.dispose() } }
    #expect(restored.attachedWebTabs.map(\.id) == [moved.id, destinationOriginal.id])
    now = now.addingTimeInterval(60)
    try restored.refreshAttachedTabs()
    #expect(restored.attachedWebTabs.map(\.id) == [moved.id])
    context.unregister(destination)
    #expect(destination.attachedWebTabs.isEmpty)
  }

  @Test func timerExpiresInactiveViewsWithoutAnotherSelection() async throws {
    let profile = try profile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let store = try BrowserStore(profile: profile)
    defer { for tab in store.tabs { tab.dispose() } }
    let first = try #require(store.selectedWebTab)
    let selected = store.addTab()
    try store.context.database.execute("UPDATE tab_focus SET last_active_at=? WHERE tab_id=?",
      [.real(Date().timeIntervalSince1970 - 59.5), .text(first.id.uuidString)])
    try store.refreshAttachedTabs()
    #expect(store.attachedWebTabs.count == 2)
    for _ in 0..<100 {
      if store.attachedWebTabs.count == 1 { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(store.attachedWebTabs.map(\.id) == [selected.id])
  }

  @Test func versionTwoProfilesGainActivityTimestampsWithoutLosingFocusHistory() throws {
    let profile = try profile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let store = try BrowserStore(profile: profile)
    defer { for tab in store.tabs { tab.dispose() } }
    let id = try #require(store.selectedID)
    let database = store.context.database
    try database.execute("ALTER TABLE tab_focus DROP COLUMN last_active_at")
    try database.execute("PRAGMA user_version=2")
    let migrated = try BrowserDatabase(url: profile.databaseURL)
    let row = try #require(try migrated.query("SELECT tab_id, sequence, last_active_at FROM tab_focus") {
      ($0.text(0)!, $0.integer(1), $0.real(2))
    }.first)
    #expect(row.0 == id.uuidString && row.1 > 0 && row.2 == 0)
    #expect(try migrated.query("PRAGMA user_version") { $0.integer(0) } == [3])
  }
}
