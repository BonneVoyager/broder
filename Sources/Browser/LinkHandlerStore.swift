import AppKit
import Combine
import WebKit

struct RegisteredLinkApp: Equatable {
  let bundleIdentifier: String
  let url: URL
  let name: String
}

public enum LinkDecision: String, CaseIterable, Identifiable {
  case open, browser
  public var id: String { rawValue }
  public var title: String { self == .open ? "Open app" : "Stay in Broder" }
}

public struct LinkPreference: Identifiable {
  public let scope: String
  public let appName: String
  public let decision: LinkDecision
  let bundleIdentifier: String
  let sampleURL: URL
  public var id: String { scope }
}

@MainActor
protocol LinkAppResolving {
  func application(for url: URL) -> RegisteredLinkApp?
}

/// Read the same Launch Services associations WebKit uses, without opening an
/// application. The private lookup is isolated and checked before calling it.
@MainActor
struct LaunchServicesLinkResolver: LinkAppResolving {
  func application(for url: URL) -> RegisteredLinkApp? {
    if ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
      let selector = NSSelectorFromString("appLinksWithURL:limit:error:")
      guard let cls = NSClassFromString("LSAppLink"), let method = class_getClassMethod(cls, selector) else { return nil }
      typealias Lookup = @convention(c) (AnyClass, Selector, NSURL, UInt, UnsafeMutableRawPointer?) -> Unmanaged<AnyObject>?
      let lookup = unsafeBitCast(method_getImplementation(method), to: Lookup.self)
      let links = lookup(cls, selector, url as NSURL, 10, nil)?.takeUnretainedValue() as? [NSObject] ?? []
      for link in links {
        let enabledSelector = NSSelectorFromString("isEnabled")
        if let method = class_getInstanceMethod(type(of: link), enabledSelector) {
          typealias Enabled = @convention(c) (AnyObject, Selector) -> Bool
          if !unsafeBitCast(method_getImplementation(method), to: Enabled.self)(link, enabledSelector) { continue }
        }
        let proxySelector = NSSelectorFromString("targetApplicationProxy")
        guard link.responds(to: proxySelector),
          let proxy = link.perform(proxySelector)?.takeUnretainedValue() as? NSObject else { continue }
        let idSelector = NSSelectorFromString("bundleIdentifier")
        guard proxy.responds(to: idSelector),
          let id = proxy.perform(idSelector)?.takeUnretainedValue() as? String,
          let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
          let app = installedApplication(at: appURL), app.bundleIdentifier == id else { continue }
        return app
      }
      return nil
    }
    guard let appURL = NSWorkspace.shared.urlForApplication(toOpen: url),
      let app = installedApplication(at: appURL), let bundle = Bundle(url: appURL),
      let types = bundle.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]],
      types.contains(where: { ($0["CFBundleURLSchemes"] as? [String] ?? []).contains { $0.lowercased() == url.scheme?.lowercased() } })
      else { return nil }
    return app
  }

  private func installedApplication(at url: URL) -> RegisteredLinkApp? {
    guard FileManager.default.fileExists(atPath: url.appendingPathComponent("Contents/Info.plist").path),
      let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return nil }
    let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
      ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
      ?? url.deletingPathExtension().lastPathComponent
    return RegisteredLinkApp(bundleIdentifier: id, url: url, name: name)
  }
}

/// Avoid WebKit's automatic application launch even when a link is opened in a
/// new tab. WebKit has shipped this policy since macOS 10.11; it remains SPI.
enum InBrowserNavigation {
  static var policy: WKNavigationActionPolicy { WKNavigationActionPolicy(rawValue: 3)! }

  @MainActor static func isRedirect(_ action: WKNavigationAction) -> Bool {
    let selector = NSSelectorFromString("_isRedirect")
    guard let method = class_getInstanceMethod(type(of: action), selector) else { return false }
    typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
    return unsafeBitCast(method_getImplementation(method), to: Getter.self)(action, selector)
  }
}

@MainActor
public final class LinkHandlerStore: ObservableObject {
  @Published public private(set) var errorMessage: String?
  private let database: BrowserDatabase
  private let resolver: any LinkAppResolving
  // Live interactions are injectable for tests; preferences live only in SQLite.
  var prompt: (URL, RegisteredLinkApp, NSWindow?) async -> (LinkDecision, Bool)
  var openApplication: (URL, RegisteredLinkApp) async throws -> Void

  init(database: BrowserDatabase, resolver: any LinkAppResolving = LaunchServicesLinkResolver()) {
    self.database = database
    self.resolver = resolver
    prompt = { _, _, _ in (.browser, false) }
    openApplication = Self.open
    removeUnavailablePreferences()
  }

  public var preferences: [LinkPreference] {
    (try? database.query("SELECT scope, bundle_id, app_name, decision, sample_url FROM link_preferences ORDER BY scope") {
      LinkPreference(scope: $0.text(0)!, appName: $0.text(2)!, decision: LinkDecision(rawValue: $0.text(3)!)!,
        bundleIdentifier: $0.text(1)!, sampleURL: URL(string: $0.text(4)!)!)
    }) ?? []
  }

  public func reset(scope: String) {
    do {
      try database.execute("DELETE FROM link_preferences WHERE scope=?", [.text(scope)])
      objectWillChange.send()
    } catch { errorMessage = error.localizedDescription }
  }

  public func removeUnavailablePreferences() {
    for preference in preferences {
      if resolver.application(for: preference.sampleURL)?.bundleIdentifier != preference.bundleIdentifier {
        reset(scope: preference.scope)
      }
    }
  }

  /// A browser fallback is possible for HTTP(S). Unsupported protocols are
  /// cancelled rather than silently launching an app or displaying a dead page.
  func policy(for url: URL, userInitiated: Bool, window: NSWindow?, dialogs: BrowserDialogStore? = nil) async -> WKNavigationActionPolicy {
    errorMessage = nil
    let isWeb = ["http", "https"].contains(url.scheme?.lowercased() ?? "")
    let fallback: WKNavigationActionPolicy = isWeb ? InBrowserNavigation.policy : .cancel
    guard userInitiated, let scope = Self.scope(for: url) else { return fallback }
    guard let app = resolver.application(for: url) else {
      // Only invalidate rules whose originally registered URL no longer resolves.
      removeUnavailablePreferences()
      if !isWeb { errorMessage = "No installed app can open \(url.scheme ?? "this") links." }
      return fallback
    }
    var decision: LinkDecision?
    if let saved = preferences.first(where: { $0.scope == scope }) {
      if saved.bundleIdentifier == app.bundleIdentifier { decision = saved.decision }
      else { reset(scope: scope) }
    }
    if decision == nil {
      let answer: (LinkDecision, Bool)
      if let dialogs { answer = await Self.showPrompt(url: url, app: app, dialogs: dialogs) }
      else { answer = await prompt(url, app, window) }
      decision = answer.0
      if answer.1 { remember(answer.0, for: url, app: app, scope: scope) }
    }
    guard decision == .open else { return fallback }
    // Re-resolve after the sheet: the app or its association may have vanished.
    guard let current = resolver.application(for: url), current.bundleIdentifier == app.bundleIdentifier else {
      reset(scope: scope)
      if !isWeb { errorMessage = "\(app.name) is no longer available to open this link." }
      return fallback
    }
    do {
      try await openApplication(url, current)
      return .cancel
    } catch {
      reset(scope: scope)
      if !isWeb { errorMessage = "Couldn't open \(app.name): \(error.localizedDescription)" }
      return fallback
    }
  }

  private func remember(_ decision: LinkDecision, for url: URL, app: RegisteredLinkApp, scope: String) {
    do {
      try database.execute("""
        INSERT INTO link_preferences(scope, bundle_id, app_name, decision, sample_url) VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(scope) DO UPDATE SET bundle_id=excluded.bundle_id, app_name=excluded.app_name,
          decision=excluded.decision, sample_url=excluded.sample_url
        """, [.text(scope), .text(app.bundleIdentifier), .text(app.name), .text(decision.rawValue), .text(url.absoluteString)])
      objectWillChange.send()
    } catch { errorMessage = error.localizedDescription }
  }

  static func scope(for url: URL) -> String? {
    if ["http", "https"].contains(url.scheme?.lowercased() ?? "") { return ZoomStore.origin(for: url) }
    return url.scheme.map { "\($0.lowercased()):" }
  }

  private static func showPrompt(url: URL, app: RegisteredLinkApp, dialogs: BrowserDialogStore) async -> (LinkDecision, Bool) {
    let isWeb = ["http", "https"].contains(url.scheme?.lowercased() ?? "")
    let message = isWeb
      ? "\(app.name) is registered to open links from \(url.host ?? "this website"). You can also keep browsing here."
      : "This \(url.scheme ?? "") link is registered to open in \(app.name)."
    let request = BrowserDialogRequest(title: "Open in \(app.name)?", message: message,
      origin: Self.scope(for: url), symbol: "arrow.up.forward.app", primary: .init("open", title: "Open App"),
      secondary: [.init("browser", title: isWeb ? "Stay in Broder" : "Cancel")], cancelAction: "dismiss",
      rememberLabel: "Remember for \(isWeb ? url.host ?? "this website" : url.scheme ?? "this type of link")")
    let response = await dialogs.ask(request)
    return (response.action == "open" ? .open : .browser, response.remember && response.action != "dismiss")
  }

  private static func open(url: URL, app: RegisteredLinkApp) async throws {
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.promptsUserIfNeeded = false
    try await NSWorkspace.shared.open([url], withApplicationAt: app.url, configuration: configuration)
  }
}
