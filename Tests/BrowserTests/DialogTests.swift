import AppKit
import Foundation
import Testing
import WebKit
@testable import Browser

@MainActor
struct DialogTests {
  @Test func responsesAreOrderedAndCallbacksAreResolvedOnlyOnce() {
    let dialogs = BrowserDialogStore()
    let first = BrowserDialogRequest(title: "First", message: "Confirm")
    let second = BrowserDialogRequest(title: "Second", message: "Prompt")
    var answers: [String] = []
    dialogs.present(first) { answers.append("first-\($0.action)") }
    dialogs.present(second) { answers.append("second-\($0.action)") }
    dialogs.respond(to: second.id, with: .init(action: "accept"))
    dialogs.respond(to: first.id, with: .init(action: "unknown"))
    #expect(answers.isEmpty && dialogs.current?.id == first.id)
    dialogs.respond(to: first.id, with: .init(action: "accept"))
    dialogs.respond(to: first.id, with: .init(action: "accept"))
    #expect(answers == ["first-accept"] && dialogs.current?.id == second.id)
    dialogs.cancelAll()
    dialogs.cancelAll()
    #expect(answers == ["first-accept", "second-cancel"] && dialogs.current == nil)
  }

  @Test func cancelledTasksAndClosedTabsReleasePendingCallbacks() async throws {
    let dialogs = BrowserDialogStore()
    let request = BrowserDialogRequest(title: "Prompt", message: "Enter text")
    let answer = Task { await dialogs.ask(request) }
    for _ in 0..<20 where dialogs.current == nil { await Task.yield() }
    #expect(dialogs.current?.id == request.id)
    answer.cancel()
    #expect(await answer.value.action == "cancel")
    #expect(dialogs.current == nil)

    _ = NSApplication.shared
    let profile = try Profile(directory: FileManager.default.temporaryDirectory.appendingPathComponent("broder-dialog-\(UUID())"))
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let browser = try BrowserStore(profile: profile)
    defer { for tab in browser.tabs { tab.dispose() } }
    let tab = try #require(browser.selectedTab)
    var calls = 0
    tab.dialogs.present(request) { response in #expect(response.action == "cancel"); calls += 1 }
    #expect(browser.isDialogPresented && !browser.isCommandPalettePresented)
    browser.presentCommandPalette()
    #expect(!browser.isCommandPalettePresented)
    browser.closeTab(tab.id)
    #expect(calls == 1 && tab.dialogs.current == nil)
    tab.dialogs.present(request) { response in #expect(response.action == "cancel"); calls += 1 }
    #expect(calls == 2 && tab.dialogs.current == nil)
  }

  @Test func dialogsFollowTheirTabBetweenWindowsAndNavigationCancelsThem() throws {
    _ = NSApplication.shared
    let profile = try Profile(directory: FileManager.default.temporaryDirectory.appendingPathComponent("broder-dialog-\(UUID())"))
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let browser = try BrowserStore(profile: profile)
    let destination = BrowserStore(context: browser.context, restoreSession: false)
    defer { for tab in browser.tabs + destination.tabs { tab.dispose() } }
    let tab = try #require(browser.selectedTab)
    let request = BrowserDialogRequest(title: "Confirm", message: "Continue?")
    var answer: String?
    tab.dialogs.present(request) { answer = $0.action }
    #expect(browser.moveTab(tab.id, to: destination))
    #expect(destination.isDialogPresented && tab.dialogs.current?.id == request.id && answer == nil)
    tab.load(URL(string: "about:blank")!)
    #expect(answer == "cancel" && tab.dialogs.current == nil)
  }

  @Test func permissionDecisionsUseTheOverlayAndRespectSavedPolicies() async throws {
    let profile = try Profile(directory: FileManager.default.temporaryDirectory.appendingPathComponent("broder-dialog-\(UUID())"))
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let permissions = try PermissionStore(url: profile.databaseURL)
    let dialogs = BrowserDialogStore()
    let origin = SiteOrigin(scheme: "https", host: "example.test")
    let decline = Task { await permissions.request([.camera], origin: origin, dialogs: dialogs) }
    for _ in 0..<20 where dialogs.current == nil { await Task.yield() }
    let first = try #require(dialogs.current)
    #expect(first.origin == origin.key)
    dialogs.respond(to: first.id, with: .init(action: "cancel"))
    #expect(await decline.value == false && permissions.decision(for: .camera, origin: origin.key) == .ask)
    let allow = Task { await permissions.request([.camera, .microphone], origin: origin, dialogs: dialogs) }
    for _ in 0..<20 where dialogs.current == nil { await Task.yield() }
    dialogs.respond(to: try #require(dialogs.current).id, with: .init(action: "allow"))
    #expect(await allow.value)
    #expect(await permissions.request([.camera, .microphone], origin: origin, dialogs: dialogs))
    #expect(dialogs.current == nil)
    #expect(await permissions.request([.camera], origin: SiteOrigin(scheme: "http", host: "insecure.test"), dialogs: dialogs) == false)
    #expect(dialogs.current == nil)
  }

  @Test func selectionMenusRemoveExternalWebSearchIncludingLocalizedAndLateItems() {
    let proposed = NSMenu()
    let copy = NSMenuItem(title: "Copy", action: NSSelectorFromString("copy:"), keyEquivalent: "c")
    copy.tag = 8
    proposed.addItem(copy)
    let search = NSMenuItem(title: "Search with Google", action: nil, keyEquivalent: "")
    search.identifier = NSUserInterfaceItemIdentifier("WKMenuItemIdentifierSearchWeb")
    search.tag = 21
    proposed.addItem(search)
    // WebKit's identifiers and action tags survive localization and changes
    // to the system's search provider; neither check should rely on its title.
    let localized = NSMenuItem(title: "Szukaj w Google", action: nil, keyEquivalent: "")
    localized.identifier = search.identifier
    proposed.addItem(localized)
    let tagged = NSMenuItem(title: "Rechercher avec un autre moteur", action: nil, keyEquivalent: "")
    tagged.tag = search.tag
    proposed.addItem(tagged)

    let filtered = EditingContextMenu.simplify(proposed)
    #expect(filtered.items.map(\.title) == ["Copy"])
    #expect(filtered.items.first === copy)
    #expect(!filtered.allowsContextMenuPlugIns)
    filtered.insertItem(NSMenuItem(title: "Search with Google", action: nil, keyEquivalent: ""), at: 0)
    let late = NSMenuItem(title: "Localized web search", action: nil, keyEquivalent: "")
    late.identifier = search.identifier
    filtered.addItem(late)
    #expect(filtered.items.map(\.title) == ["Copy"])
  }

  @Test func editingMenusKeepNativeTargetsAndPasswordRestrictions() throws {
    let menu = NSMenu()
    let target = NSObject()
    let copy = NSMenuItem(title: "Localized Copy", action: NSSelectorFromString("copy:"), keyEquivalent: "c")
    copy.tag = 8; copy.target = target; copy.isEnabled = false
    let paste = NSMenuItem(title: "Localized Paste", action: NSSelectorFromString("paste:"), keyEquivalent: "v")
    paste.tag = 14; paste.target = target
    menu.addItem(copy); menu.addItem(.separator()); menu.addItem(paste)
    for title in ["Translate", "Writing Tools", "Proofread", "Rewrite", "Spelling", "Share", "Take Photo"] {
      let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
      item.submenu = NSMenu()
      menu.addItem(item)
    }
    let passwords = NSMenuItem(title: "Passwords", action: nil, keyEquivalent: "")
    passwords.submenu = NSMenu()
    menu.addItem(passwords)
    let simplified = EditingContextMenu.simplify(menu)
    #expect(simplified.items.map(\.title) == ["Localized Copy", "Localized Paste", "Passwords", "Select All"])
    #expect(simplified.items.first === copy && copy.target === target && !copy.isEnabled && paste.target === target)
    #expect(simplified.allowsContextMenuPlugIns)
    if #available(macOS 15.2, *) { #expect(!simplified.automaticallyInsertsWritingToolsItems) }
    let late = NSMenuItem(title: "Take Photo", action: NSSelectorFromString("importFromDevice:"), keyEquivalent: "")
    simplified.addItem(late)
    simplified.insertItem(NSMenuItem(title: "AutoFill", action: nil, keyEquivalent: ""), at: 0)
    #expect(simplified.items.map(\.title) == ["AutoFill", "Localized Copy", "Localized Paste", "Passwords", "Select All"])
    let imageMenu = NSMenu()
    imageMenu.addItem(NSMenuItem(title: "Copy Image", action: nil, keyEquivalent: ""))
    #expect(EditingContextMenu.simplify(imageMenu).items.count == 1)
    let selection = NSMenu()
    selection.addItem(NSMenuItem(title: "Copy", action: NSSelectorFromString("copy:"), keyEquivalent: "c"))
    for title in ["Show Writing Tools", "Summarize"] {
      let item = NSMenuItem(title: title, action: title == "Show Writing Tools" ? NSSelectorFromString("showWritingTools:") : nil, keyEquivalent: "")
      selection.addItem(item)
    }
    #expect(EditingContextMenu.simplify(selection).items.map(\.title) == ["Copy"])
    #expect(EditingContextMenu.fieldMenu(secure: true).items.map(\.title) == ["Paste", "Select All"])
  }

  @Test func pageAndEditableMenusRetainNativeInspectionAndNavigation() {
    let view = WKWebView()
    let nativeTarget = NSObject()
    for editing in [false, true] {
      let proposed = NSMenu()
      if editing {
        let paste = NSMenuItem(title: "Paste", action: NSSelectorFromString("paste:"), keyEquivalent: "v")
        paste.tag = 14
        proposed.addItem(paste)
      }
      let inspect = NSMenuItem(title: "Localized Inspect Element", action: NSSelectorFromString("nativeInspect:"), keyEquivalent: "")
      inspect.identifier = NSUserInterfaceItemIdentifier("WKMenuItemIdentifierInspectElement")
      inspect.target = nativeTarget
      proposed.addItem(inspect)

      let menu = EditingContextMenu.pageMenu(proposed, for: view)
      #expect(menu.items.prefix(2).map(\.title) == ["Back", "Forward"])
      #expect(!menu.items[0].isHidden && !menu.items[1].isHidden)
      #expect(!menu.items[0].isEnabled && !menu.items[1].isEnabled)
      #expect(menu.items.first(where: EditingContextMenu.isInspectElement) === inspect)
      #expect(inspect.target === nativeTarget && inspect.action == NSSelectorFromString("nativeInspect:"))
    }
  }
}
