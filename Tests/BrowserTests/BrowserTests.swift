import AppKit
import Foundation
import Testing
import WebKit
@testable import Browser

private func temporaryProfile() throws -> Profile {
  try Profile(directory: FileManager.default.temporaryDirectory
    .appendingPathComponent("broder-test-\(UUID().uuidString)", isDirectory: true))
}

struct AddressTests {
  @Test func addressesAndSearch() {
    #expect(Address.resolve("  example.com/path  ")?.absoluteString == "https://example.com/path")
    #expect(Address.resolve("localhost:8080/test")?.absoluteString == "http://localhost:8080/test")
    #expect(Address.resolve("127.0.0.1:8000")?.scheme == "http")
    #expect(Address.resolve("[::1]:8000")?.host == "::1")
    #expect(Address.resolve("https://example.com/a?x=1&y=2")?.query == "x=1&y=2")
    let search = Address.resolve("swift & webkit")!
    #expect(URLComponents(url: search, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "swift & webkit")
    #expect(Address.resolve("/tmp/test.html")?.isFileURL == true)
    #expect(Address.resolve("about:blank")?.absoluteString == "about:blank")
    #expect(Address.resolve("  ") == nil)
    #expect(Address.resolve("javascript:alert(1)")?.scheme == "https")
  }

  @Test func safariUserAgent() {
    #expect(SafariUserAgent.current.contains("Version/"))
    #expect(SafariUserAgent.current.hasSuffix("Safari/605.1.15"))
    #expect(!SafariUserAgent.current.contains("Broder"))
  }
}

struct HistoryTests {
  @Test func diskPersistenceAndOrdering() throws {
    let profile = try temporaryProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    do {
      let history = try HistoryStore(url: profile.databaseURL)
      try history.record(url: URL(string: "https://example.com/first")!, title: "First", at: Date(timeIntervalSince1970: 100))
      try history.record(url: URL(string: "https://example.com/second")!, title: "Second", at: Date(timeIntervalSince1970: 200))
      #expect(try history.record(url: URL(string: "about:blank")!, title: "Blank") == nil)
    }
    let restored = try HistoryStore(url: profile.databaseURL)
    #expect(try restored.entries().map(\.title) == ["Second", "First"])
    #expect(try restored.entries(limit: 1, offset: 1).first?.title == "First")
  }

  @Test func literalSearchTitleUpdatesAndDeletion() throws {
    let profile = try temporaryProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let history = try HistoryStore(url: profile.databaseURL)
    let visit = try #require(try history.record(url: URL(string: "https://example.com/a")!, title: "100% Swift's Browser"))
    try history.record(url: URL(string: "https://other.test/b")!, title: "Other")
    #expect(try history.entries(matching: "%").count == 1)
    #expect(try history.entries(matching: "SWIFT'S").count == 1)
    #expect(try history.entries(matching: "' OR 1=1 --").isEmpty)
    try history.updateTitle("New Title", visitID: visit)
    #expect(try history.entries(matching: "new title").first?.id == visit)
    try history.remove(id: visit)
    #expect(try history.entries().count == 1)
    try history.clear()
    #expect(try history.entries().isEmpty)
  }

  @Test func simultaneousConnections() throws {
    let profile = try temporaryProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let writer = try HistoryStore(url: profile.databaseURL)
    let reader = try HistoryStore(url: profile.databaseURL)
    try writer.record(url: URL(string: "https://example.com/")!, title: "Shared")
    #expect(try reader.entries().first?.title == "Shared")
  }

  @Test func autocompleteUsesLatestVisitAndSearchesLiterally() throws {
    let profile = try temporaryProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let history = try HistoryStore(url: profile.databaseURL)
    let url = URL(string: "https://example.com/a")!
    try history.record(url: url, title: "Old title", at: Date(timeIntervalSince1970: 10))
    try history.record(url: url, title: "100% Swift", at: Date(timeIntervalSince1970: 20))
    try history.record(url: URL(string: "https://other.test")!, title: "Other", at: Date(timeIntervalSince1970: 30))
    #expect(try history.suggestions(matching: "").map(\.title) == ["Other", "100% Swift"])
    #expect(try history.suggestions(matching: "%").map(\.url) == [url.absoluteString])
    #expect(try history.suggestions(matching: "old").isEmpty)
    #expect(try history.suggestions(matching: "' OR 1=1 --").isEmpty)
  }

  @Test func visitedRedirectAliasesFollowHistoryDeletion() throws {
    let profile = try temporaryProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let history = try HistoryStore(url: profile.databaseURL)
    let source = URL(string: "https://example.com/redirect")!
    let target = URL(string: "https://example.com/final")!
    let first = try #require(try history.record(url: target, title: "Final", aliases: [source]))
    let second = try #require(try history.record(url: target, title: "Final"))
    #expect(Set(try history.visitedURLs()) == [source, target])
    try history.remove(id: first)
    #expect(try history.visitedURLs() == [target])
    try history.remove(id: second)
    #expect(try history.visitedURLs().isEmpty)
  }
}

struct PersistenceTests {
  @Test @MainActor func tabRowsRestoreSelectionAndNativeTabs() throws {
    _ = NSApplication.shared
    let profile = try temporaryProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let store = try BrowserStore(profile: profile)
    store.openNativeTab(.settings)
    store.openNativeTab(.downloads)
    store.openNativeTab(.history)
    let selectedID = store.selectedID
    let restored = try BrowserStore(profile: profile)
    #expect(restored.tabs.map(\.kind) == [.web, .settings, .downloads, .history])
    #expect(restored.selectedID == selectedID)
    #expect(restored.windowID == store.windowID)
    #expect(!FileManager.default.fileExists(atPath: profile.directory.appendingPathComponent("Session.json").path))
    for tab in store.tabs + restored.tabs { tab.dispose() }
  }

  @Test @MainActor func permissionsPersistAndOverrideDefaults() throws {
    let profile = try temporaryProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let store = try PermissionStore(url: profile.databaseURL)
    let site = "https://example.com"
    #expect(store.decision(for: .camera, origin: site) == .ask)
    store.set(.block, for: .camera)
    store.set(.allow, for: .microphone, origin: site)
    store.set(.ask, for: .camera, origin: site)
    let restored = try PermissionStore(url: profile.databaseURL)
    #expect(restored.defaultDecision(for: .camera) == .block)
    #expect(restored.decision(for: .camera, origin: site) == .ask)
    #expect(restored.decision(for: .microphone, origin: site) == .allow)
    #expect(restored.decision(for: .location, origin: site) == .ask)
    restored.remove(origin: site)
    #expect(restored.origins.isEmpty)
    #expect(restored.decision(for: .camera, origin: site) == .block)
  }

  @Test func securityOriginsIncludeSchemeAndNonstandardPort() {
    #expect(SiteOrigin(scheme: "HTTPS", host: "Example.COM", port: 443).key == "https://example.com")
    #expect(SiteOrigin(scheme: "https", host: "example.com", port: 8443).key == "https://example.com:8443")
    #expect(SiteOrigin(scheme: "http", host: "example.com").isSecure == false)
    #expect(SiteOrigin(scheme: "http", host: "localhost", port: 9000).isSecure)
    #expect(SiteOrigin(scheme: "https", host: "").isSecure == false)
    #expect(SiteOrigin(scheme: "http", host: "::1", port: 9000).key == "http://[::1]:9000")
  }

  @Test func downloadsAvoidCollisionsAndPathTraversal() throws {
    let profile = try temporaryProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let first = profile.directory.appendingPathComponent("report.pdf")
    try Data("first".utf8).write(to: first)
    let reserved = profile.directory.appendingPathComponent("report (1).pdf")
    let next = DownloadDestination.uniqueURL(for: "../../report.pdf", in: profile.directory, reserved: [reserved])
    #expect(next.lastPathComponent == "report (2).pdf")
    #expect(next.deletingLastPathComponent() == profile.directory)
    #expect(DownloadDestination.uniqueURL(for: "..", in: profile.directory).lastPathComponent == "Download")
    #expect(try String(contentsOf: first, encoding: .utf8) == "first")
  }

  @Test @MainActor func downloadDirectoryPersists() throws {
    let profile = try temporaryProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let store = try DownloadStore(url: profile.databaseURL)
    let directory = profile.directory.appendingPathComponent("Saved Files", isDirectory: true)
    store.setDirectory(directory)
    let restored = try DownloadStore(url: profile.databaseURL)
    #expect(restored.directory == directory)
    #expect(restored.items.isEmpty)
  }
}

@Suite(.serialized)
@MainActor
struct WebKitTests {
  @Test func movingTabKeepsLiveViewAndRoutesActionsToDestination() throws {
    _ = NSApplication.shared
    let profile = try temporaryProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let context = try BrowserContext(profile: profile)
    let source = BrowserStore(context: context)
    let tab = try #require(source.selectedWebTab)
    let view = tab.webView
    let destination = BrowserStore(context: context, restoreSession: false, createInitialTab: false)
    #expect(source.moveTab(tab.id, to: destination))
    #expect(destination.selectedWebTab === tab)
    #expect(destination.selectedWebTab?.webView === view)
    #expect(source.tabs.count == 1)
    #expect(source.selectedID != tab.id)
    _ = tab.onOpenTab?(nil, nil, false)
    #expect(destination.tabs.count == 2)
    #expect(destination.selectedID == tab.id)
    #expect(source.tabs.count == 1)
    #expect(try context.database.query("SELECT count(*) FROM tabs") { $0.integer(0) }.first == 3)
    context.unregister(source)
    #expect(try context.database.query("SELECT count(*) FROM tabs") { $0.integer(0) }.first == 2)
    for tab in source.tabs + destination.tabs { tab.dispose() }
  }

  @Test func linkMenuOpensBackgroundTabAndNewWindow() {
    _ = NSApplication.shared
    let url = URL(string: "https://example.com/a")!
    var tabURL: URL?
    var windowURL: URL?
    var selected = true
    let view = WKWebView()
    let bridge = LinkMenuBridge(webView: view,
      openTab: { tabURL = $0; selected = $1 }, openWindow: { windowURL = $0 })
    let menu = bridge.makeMenu(for: url)
    #expect(menu.items.map(\.title) == ["Open Link in New Tab", "Open Link in New Window"])
    menu.performActionForItem(at: 0)
    #expect(tabURL == url)
    #expect(!selected)
    menu.performActionForItem(at: 1)
    #expect(windowURL == url)
  }

  @Test func nativeTabsReuseAndRestore() throws {
    _ = NSApplication.shared
    let profile = try temporaryProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let store = try BrowserStore(profile: profile)
    let original = try #require(store.selectedWebTab)
    #expect(original.webView.isInspectable)
    #expect(original.webView.configuration.websiteDataStore.isPersistent)
    #expect(original.webView.customUserAgent == SafariUserAgent.current)
    store.openNativeTab(.settings)
    let settingsID = store.selectedID
    store.openNativeTab(.settings)
    #expect(store.tabs.count == 2)
    #expect(store.selectedID == settingsID)
    store.openNativeTab(.downloads)
    store.openNativeTab(.history)
    let restored = try BrowserStore(profile: profile)
    #expect(restored.tabs.map(\.kind) == [.web, .settings, .downloads, .history])
    #expect(restored.selectedTab?.kind == .history)
    store.closeTab(try #require(settingsID))
    store.reopenClosedTab()
    #expect(store.selectedTab?.kind == .settings)
    for tab in store.tabs { tab.dispose() }
    for tab in restored.tabs { tab.dispose() }
  }

  @Test func adBlockStartsWithoutDownloading() throws {
    let profile = try temporaryProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let store = try AdBlockStore(url: profile.databaseURL)
    #expect(!store.isInstalled)
    #expect(!store.enabled)
    #expect(!store.isUpdating)
    #expect(try BrowserDatabase(url: profile.databaseURL).setting("adblock.identifier") == nil)
  }

  @Test func invalidAdBlockListDoesNotReplaceConfiguration() async throws {
    let profile = try temporaryProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let store = try AdBlockStore(url: profile.databaseURL)
    await #expect(throws: (any Error).self) { try await store.install(data: Data("[]".utf8)) }
    #expect(!store.isInstalled)
    #expect(!store.enabled)
  }

  @Test func compiledAdBlockListSurvivesFailedUpdateAndRestart() async throws {
    let profile = try temporaryProfile()
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let store = try AdBlockStore(url: profile.databaseURL)
    let valid = #"[{"trigger":{"url-filter":"/broder-test-ad\\.js"},"action":{"type":"block"}}]"#
    try await store.install(data: Data(valid.utf8))
    #expect(store.isInstalled)
    #expect(store.enabled)
    #expect(store.ruleCount == 1)
    let updatedAt = store.updatedAt
    let invalid = #"[{"trigger":{"url-filter":"["},"action":{"type":"block"}}]"#
    await #expect(throws: (any Error).self) { try await store.install(data: Data(invalid.utf8)) }
    #expect(store.ruleCount == 1)
    #expect(store.updatedAt == updatedAt)
    store.setEnabled(false)
    let database = try BrowserDatabase(url: profile.databaseURL)
    let identifier = try #require(try database.setting("adblock.identifier"))
    try await WKContentRuleListStore.default()!.removeContentRuleList(forIdentifier: identifier)
    let restored = try AdBlockStore(url: profile.databaseURL)
    await withCheckedContinuation { continuation in restored.whenReady { continuation.resume() } }
    #expect(restored.isInstalled)
    #expect(!restored.enabled)
    #expect(restored.ruleCount == 1)
    #expect(restored.errorMessage == nil)
  }
}
