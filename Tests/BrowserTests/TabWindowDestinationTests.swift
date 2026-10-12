import AppKit
import Testing
@testable import Browser

@Suite(.serialized) @MainActor
struct TabWindowDestinationTests {
  @Test func destinationsFollowDesktopOrderAndRefreshTitlesAndClosedWindows() throws {
    _ = NSApplication.shared
    let profile = try Profile(directory: FileManager.default.temporaryDirectory.appendingPathComponent("broder-window-menu-\(UUID())"))
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let context = try BrowserContext(profile: profile)
    let stores = (0..<4).map { _ in BrowserStore(context: context, restoreSession: false) }
    let windows = (0..<5).map { _ in DestinationTestWindow(contentRect: .zero,
      styleMask: .borderless, backing: .buffered, defer: false) }
    for window in windows { window.isReleasedWhenClosed = false }
    defer {
      for store in stores { for tab in store.tabs { tab.dispose() } }
      for window in windows { window.close() }
    }
    stores[1].openNativeTab(.history)
    stores[2].openNativeTab(.settings)
    windows[3].minimized = true
    var registry = Dictionary(uniqueKeysWithValues: zip(windows, stores))
    let order = [windows[0], windows[3], windows[2], windows[4], windows[1]]
    var destinations = TabWindowDestination.ordered(in: registry, excluding: stores[0].windowID, frontToBack: order)
    #expect(destinations.map(\.id) == [stores[2].windowID, stores[1].windowID, stores[3].windowID])
    #expect(destinations.map(\.title) == ["Settings", "History", "New Tab"])
    #expect(destinations.map(\.tabCount) == [2, 2, 1])
    #expect(destinations.map(\.isMiniaturized) == [false, false, true])

    stores[1].openNativeTab(.downloads)
    registry.removeValue(forKey: windows[2])
    destinations = TabWindowDestination.ordered(in: registry, excluding: stores[0].windowID,
      frontToBack: [windows[1], windows[0], windows[2]])
    #expect(destinations.map(\.id) == [stores[1].windowID, stores[3].windowID])
    #expect(destinations.first?.title == "Downloads" && destinations.first?.tabCount == 3)
    #expect(TabWindowDestination.ordered(in: [windows[0]: stores[0]], excluding: stores[0].windowID,
      frontToBack: [windows[0]]).isEmpty)
  }

  @Test func movingToPopulatedWindowAppendsAndSelectsTheSameLiveTab() throws {
    _ = NSApplication.shared
    let profile = try Profile(directory: FileManager.default.temporaryDirectory.appendingPathComponent("broder-window-transfer-\(UUID())"))
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let context = try BrowserContext(profile: profile)
    let source = BrowserStore(context: context)
    let destination = BrowserStore(context: context, restoreSession: false)
    let existing = try #require(destination.selectedTab)
    let moved = try #require(source.selectedTab)
    let webView = moved.webView
    defer { for tab in source.tabs + destination.tabs { tab.dispose() } }
    #expect(source.moveTab(moved.id, to: destination))
    #expect(destination.tabs.map(\.id) == [existing.id, moved.id])
    #expect(destination.selectedTab === moved && destination.selectedTab?.webView === webView)
    #expect(!source.tabs.contains { $0.id == moved.id })
    #expect(!destination.moveTab(moved.id, to: destination))
  }
}

@MainActor
private final class DestinationTestWindow: NSWindow {
  var minimized = false
  override var isMiniaturized: Bool { minimized }
}
