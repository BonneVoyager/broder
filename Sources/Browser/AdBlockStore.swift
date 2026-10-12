import Combine
import Foundation
import WebKit

@MainActor
public final class AdBlockStore: ObservableObject {
  public static let easyListURL = URL(string: "https://easylist-downloads.adblockplus.org/easylist_content_blocker.json")!
  @Published public private(set) var isUpdating = false
  @Published public private(set) var statusMessage: String?
  @Published public var errorMessage: String?
  public var enabled: Bool { (try? database.setting("adblock.enabled")) == "1" }
  public var isInstalled: Bool { identifier != nil }
  public var updatedAt: Date? { (try? database.setting("adblock.updated_at")).flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) }
  public var ruleCount: Int { (try? database.setting("adblock.rule_count")).flatMap(Int.init) ?? 0 }
  var onChange: (() -> Void)?
  private let database: BrowserDatabase
  private var identifier: String? { try? database.setting("adblock.identifier") }
  private let ruleStore = WKContentRuleListStore.default()!
  private var ruleList: WKContentRuleList?
  private var loadingCache = false
  private var waiting: [() -> Void] = []

  public convenience init(url: URL) throws { try self.init(database: BrowserDatabase(url: url)) }
  public init(database: BrowserDatabase) {
    self.database = database
    loadingCache = identifier != nil
    if let identifier {
      // This is a local disk lookup. Startup never checks or downloads updates.
      ruleStore.lookUpContentRuleList(forIdentifier: identifier) { [weak self] list, error in
        guard let self else { return }
        if let list {
          self.ruleList = list
          self.finishLoadingCache()
        } else if let source = try? self.database.query("SELECT source FROM filters WHERE name='easylist'", row: { $0.text(0)! }).first {
          // Recreate a missing compiled cache from the source saved in SQLite.
          // This is entirely local; startup never downloads filter updates.
          self.ruleStore.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: source) { [weak self] list, error in
            guard let self else { return }
            self.ruleList = list
            if list == nil { self.errorMessage = error?.localizedDescription ?? "Installed filters couldn't be compiled." }
            self.finishLoadingCache()
          }
        } else {
          self.errorMessage = error?.localizedDescription ?? "Installed filters couldn't be loaded. Install EasyList again from Settings."
          self.finishLoadingCache()
        }
      }
    }
  }

  private func finishLoadingCache() {
    loadingCache = false
    onChange?()
    let pending = waiting
    waiting.removeAll()
    for action in pending { action() }
  }

  func whenReady(_ action: @escaping () -> Void) {
    if loadingCache { waiting.append(action) } else { action() }
  }

  public func setEnabled(_ enabled: Bool) {
    do {
      try database.setSetting("adblock.enabled", enabled ? "1" : "0")
      objectWillChange.send()
      onChange?()
    } catch { errorMessage = error.localizedDescription }
  }

  public func apply(to controller: WKUserContentController) {
    controller.removeAllContentRuleLists()
    if enabled, let ruleList { controller.add(ruleList) }
  }

  // Called exclusively by the Settings button. No timers, services, startup
  // downloads, automatic retries, or background URLSession configurations.
  public func updateManually() async {
    guard !isUpdating else { return }
    isUpdating = true
    errorMessage = nil
    statusMessage = "Downloading EasyList…"
    defer { isUpdating = false; statusMessage = nil }
    do {
      var request = URLRequest(url: Self.easyListURL)
      request.cachePolicy = .reloadIgnoringLocalCacheData
      request.timeoutInterval = 60
      let (data, response) = try await URLSession.shared.data(for: request)
      guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
        throw NSError(domain: "Broder.AdBlock", code: 1, userInfo: [NSLocalizedDescriptionKey: "EasyList couldn't be downloaded. Try again."])
      }
      statusMessage = "Preparing filters…"
      try await install(data: data)
    } catch { errorMessage = "Couldn't update EasyList: \(error.localizedDescription)" }
  }

  func install(data: Data) async throws {
    guard data.count < 32 * 1024 * 1024,
      let rules = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
      !rules.isEmpty, let json = String(data: data, encoding: .utf8)
    else {
      throw NSError(domain: "Broder.AdBlock", code: 2, userInfo: [NSLocalizedDescriptionKey: "The filter list is empty, invalid, or too large."])
    }
    let identifier = "Broder-EasyList-\(UUID().uuidString)"
    let compiled: WKContentRuleList = try await withCheckedThrowingContinuation { continuation in
      ruleStore.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: json) { list, error in
        if let list { continuation.resume(returning: list) }
        else { continuation.resume(throwing: error ?? NSError(domain: "Broder.AdBlock", code: 3)) }
      }
    }
    let previous = self.identifier
    let shouldEnable = isInstalled ? enabled : true
    do {
      try database.transaction {
        try database.setSetting("adblock.enabled", shouldEnable ? "1" : "0")
        try database.setSetting("adblock.identifier", identifier)
        try database.setSetting("adblock.updated_at", String(Date().timeIntervalSince1970))
        try database.setSetting("adblock.rule_count", String(rules.count))
        try database.execute("INSERT INTO filters(name, source) VALUES ('easylist', ?) ON CONFLICT(name) DO UPDATE SET source=excluded.source", [.text(json)])
      }
    } catch {
      try? await ruleStore.removeContentRuleList(forIdentifier: identifier)
      throw error
    }
    objectWillChange.send()
    ruleList = compiled
    onChange?()
    if let previous { try? await ruleStore.removeContentRuleList(forIdentifier: previous) }
  }

}
