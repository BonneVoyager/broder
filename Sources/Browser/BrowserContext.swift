import Combine
import Foundation

/// All windows share one database and the live profile services.
@MainActor
public final class BrowserContext {
  public let profile: Profile
  public let database: BrowserDatabase
  public let permissions: PermissionStore
  public let downloads: DownloadStore
  public let blocker: AdBlockStore
  public let zoom: ZoomStore
  public let linkHandlers: LinkHandlerStore
  public let passkeys = PasskeyAccess()
  let history: HistoryStore
  let visitedLinks: VisitedLinks
  let pageAssets = PageAssets()
  let historyChanges = PassthroughSubject<Void, Never>()
  let blockerChanges = PassthroughSubject<Void, Never>()
  let permissionChanges = PassthroughSubject<PermissionKind, Never>()
  let zoomChanges = PassthroughSubject<String?, Never>()
  weak var activeBrowser: BrowserStore?
  private var browsers: [WeakBrowser] = [] // Runtime window resources, not saved metadata.

  public init(profile: Profile) throws {
    self.profile = profile
    database = try BrowserDatabase(url: profile.databaseURL)
    try database.importLegacyFiles(from: profile)
    history = HistoryStore(database: database)
    permissions = PermissionStore(database: database)
    downloads = try DownloadStore(database: database)
    blocker = AdBlockStore(database: database)
    zoom = ZoomStore(database: database)
    linkHandlers = LinkHandlerStore(database: database)
    visitedLinks = VisitedLinks(urls: try history.visitedURLs())
    downloads.onStart = { [weak self] in self?.activeBrowser?.openNativeTab(.downloads) }
    downloads.authenticationDialogs = { [weak self] view in
      guard let self else { return nil }
      if let view, let owner = self.browsers.compactMap(\.value).first(where: { browser in
        browser.tabs.contains { $0.kind == .web && $0.webView === view }
      }) { return owner.dialogs }
      return self.activeBrowser?.dialogs
    }
    blocker.onChange = { [weak self] in self?.blockerChanges.send() }
    permissions.onChange = { [weak self] kind, _ in self?.permissionChanges.send(kind) }
    zoom.onChange = { [weak self] origin in self?.zoomChanges.send(origin) }
  }

  public var windowIDs: [UUID] {
    (try? database.query("SELECT id FROM windows ORDER BY position") { UUID(uuidString: $0.text(0)!)! }) ?? []
  }
  public var activeWindowID: UUID? { (try? database.setting("active_window")).flatMap(UUID.init(uuidString:)) }

  func register(_ browser: BrowserStore) {
    browsers.removeAll { $0.value == nil }
    browsers.append(WeakBrowser(browser))
    activeBrowser = browser
  }

  public func unregister(_ browser: BrowserStore, deleteWindow: Bool = true) {
    browser.dialogs.invalidate()
    browser.releaseAttachedTabs()
    if deleteWindow {
      do {
        try database.transaction {
          try database.execute("""
            INSERT INTO closed_tabs(kind, url, title) SELECT kind, url, title FROM tabs
            WHERE window_id=? ORDER BY position DESC
            """, [.text(browser.windowID.uuidString)])
          try database.execute("DELETE FROM windows WHERE id=?", [.text(browser.windowID.uuidString)])
          try database.execute("DELETE FROM closed_tabs WHERE sequence NOT IN (SELECT sequence FROM closed_tabs ORDER BY sequence DESC LIMIT 20)")
        }
      } catch { browser.errorMessage = error.localizedDescription }
    }
    browsers.removeAll { $0.value == nil || $0.value === browser }
    if activeBrowser === browser { activeBrowser = browsers.compactMap(\.value).last }
    if deleteWindow { try? database.setSetting("active_window", activeBrowser?.windowID.uuidString) }
  }
}

@MainActor
private final class WeakBrowser {
  weak var value: BrowserStore?
  init(_ value: BrowserStore) { self.value = value }
}
