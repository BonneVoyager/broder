import AppKit
import Foundation
import Testing
@testable import Browser

@MainActor
private final class TestLinkResolver: LinkAppResolving {
  var app: RegisteredLinkApp?
  func application(for url: URL) -> RegisteredLinkApp? { app }
}

@MainActor
struct LinkHandlerTests {
  @Test func rememberedChoicesSurviveRestartAndNewTabsBypassThem() async throws {
    let profile = try Profile(directory: FileManager.default.temporaryDirectory.appendingPathComponent("broder-link-\(UUID())"))
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let database = try BrowserDatabase(url: profile.databaseURL)
    let resolver = TestLinkResolver()
    resolver.app = RegisteredLinkApp(bundleIdentifier: "test.mail", url: URL(fileURLWithPath: "/test/Mail.app"), name: "Mail")
    let links = LinkHandlerStore(database: database, resolver: resolver)
    var prompts = 0
    var launches = 0
    links.prompt = { _, _, _ in prompts += 1; return (.open, true) }
    links.openApplication = { _, _ in launches += 1 }
    let url = URL(string: "https://mail.test/inbox")!
    #expect(await links.policy(for: url, userInitiated: true, window: nil) == .cancel)
    #expect(prompts == 1 && launches == 1)
    #expect(links.preferences.first?.decision == .open)
    #expect(await links.policy(for: url, userInitiated: false, window: nil) == InBrowserNavigation.policy)
    #expect(prompts == 1 && launches == 1)
    let reopened = LinkHandlerStore(database: try BrowserDatabase(url: profile.databaseURL), resolver: resolver)
    reopened.prompt = { _, _, _ in Issue.record("Remembered choice should not prompt"); return (.browser, false) }
    reopened.openApplication = { _, _ in launches += 1 }
    #expect(await reopened.policy(for: URL(string: "https://mail.test/compose")!, userInitiated: true, window: nil) == .cancel)
    #expect(launches == 2)
    reopened.reset(scope: "https://mail.test")
    #expect(links.preferences.isEmpty)
  }

  @Test func missingChangedOrFailedHandlersLoseTheirSavedPreferences() async throws {
    let profile = try Profile(directory: FileManager.default.temporaryDirectory.appendingPathComponent("broder-link-\(UUID())"))
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let database = try BrowserDatabase(url: profile.databaseURL)
    let resolver = TestLinkResolver()
    let app = RegisteredLinkApp(bundleIdentifier: "test.mail", url: URL(fileURLWithPath: "/test/Mail.app"), name: "Mail")
    resolver.app = app
    let links = LinkHandlerStore(database: database, resolver: resolver)
    let url = URL(string: "https://mail.test/inbox")!
    links.prompt = { _, _, _ in (.browser, true) }
    #expect(await links.policy(for: url, userInitiated: true, window: nil) == InBrowserNavigation.policy)
    #expect(links.preferences.count == 1)
    resolver.app = nil
    // Startup cleanup also covers deleted apps and removed registrations.
    let reopened = LinkHandlerStore(database: database, resolver: resolver)
    #expect(reopened.preferences.isEmpty)
    resolver.app = app
    _ = await links.policy(for: url, userInitiated: true, window: nil)
    resolver.app = RegisteredLinkApp(bundleIdentifier: "test.other", url: URL(fileURLWithPath: "/test/Other.app"), name: "Other")
    var prompts = 0
    links.prompt = { _, _, _ in prompts += 1; return (.open, true) }
    links.openApplication = { _, _ in throw NSError(domain: "test", code: 1) }
    #expect(await links.policy(for: url, userInitiated: true, window: nil) == InBrowserNavigation.policy)
    #expect(prompts == 1)
    #expect(links.preferences.isEmpty)
    // Uninstalling while the prompt is visible also falls back gracefully.
    links.prompt = { _, _, _ in resolver.app = nil; return (.open, true) }
    resolver.app = app
    #expect(await links.policy(for: url, userInitiated: true, window: nil) == InBrowserNavigation.policy)
    #expect(links.preferences.isEmpty)
  }

  @Test func customProtocolsAskAndNeverLaunchWithoutAUserAction() async throws {
    let profile = try Profile(directory: FileManager.default.temporaryDirectory.appendingPathComponent("broder-link-\(UUID())"))
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let resolver = TestLinkResolver()
    resolver.app = RegisteredLinkApp(bundleIdentifier: "test.mail", url: URL(fileURLWithPath: "/test/Mail.app"), name: "Mail")
    let links = LinkHandlerStore(database: try BrowserDatabase(url: profile.databaseURL), resolver: resolver)
    var prompts = 0
    var launches = 0
    links.prompt = { _, _, _ in prompts += 1; return (.browser, true) }
    links.openApplication = { _, _ in launches += 1 }
    let url = URL(string: "mailto:example@example.com")!
    #expect(await links.policy(for: url, userInitiated: false, window: nil) == .cancel)
    #expect(prompts == 0 && launches == 0)
    #expect(await links.policy(for: url, userInitiated: true, window: nil) == .cancel)
    #expect(prompts == 1 && launches == 0)
    #expect(links.preferences.first?.scope == "mailto:")
    resolver.app = nil
    links.removeUnavailablePreferences()
    #expect(links.preferences.isEmpty)
    #expect(await links.policy(for: url, userInitiated: true, window: nil) == .cancel)
    #expect(links.errorMessage != nil)
  }
}
