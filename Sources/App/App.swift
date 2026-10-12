import AppKit
import Browser
import SwiftUI

@main
@MainActor
enum BroderApp {
  static func main() {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.setActivationPolicy(.regular)
    application.run()
    withExtendedLifetime(delegate) {}
  }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  private var context: BrowserContext?
  private var windows: [NSWindow: BrowserStore] = [:]
  private weak var recentWindow: NSWindow?
  private var terminating = false
  private var window: NSWindow? {
    if let key = NSApp.keyWindow, windows[key] != nil { return key }
    if let recentWindow, windows[recentWindow] != nil { return recentWindow }
    return windows.keys.first
  }
  private var browser: BrowserStore? { window.flatMap { windows[$0] } }
  private var pendingURLs: [URL] = []
  private var startupErrorWindow: NSWindow?

  func applicationDidFinishLaunching(_ notification: Notification) {
    do {
      let directory = ProcessInfo.processInfo.environment["BRODER_PROFILE_DIRECTORY"].map { URL(fileURLWithPath: $0) }
      let context = try BrowserContext(profile: Profile(directory: directory))
      self.context = context
      installMenu()
      let savedWindows = context.windowIDs
      let activeID = context.activeWindowID
      if savedWindows.isEmpty {
        makeWindow(browser: BrowserStore(context: context))
      } else {
        for id in savedWindows {
          makeWindow(browser: BrowserStore(context: context, windowID: id))
        }
        if let active = windows.first(where: { $0.value.windowID == activeID })?.key {
          active.makeKeyAndOrderFront(nil)
        }
      }
      let browser = self.browser!
      NSApp.activate(ignoringOtherApps: true)
      let arguments = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("-") }
      for url in pendingURLs + arguments.compactMap({ Address.resolve($0) }) { browser.addTab(url: url) }
      pendingURLs.removeAll()
    } catch {
      let request = BrowserDialogRequest(title: "Couldn't Start Broder", message: error.localizedDescription,
        symbol: "exclamationmark.triangle", primary: .init("accept", title: "Quit"), cancelAction: "accept")
      let failureWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 420),
        styleMask: [.titled, .closable], backing: .buffered, defer: false)
      failureWindow.title = "Broder"
      failureWindow.isReleasedWhenClosed = false
      failureWindow.contentView = NSHostingView(rootView:
        BrowserDialogView(request: request, maxHeight: 372) { _ in NSApp.terminate(nil) }
          .frame(width: 440).frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Color(nsColor: .windowBackgroundColor)))
      startupErrorWindow = failureWindow
      failureWindow.center()
      failureWindow.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
    }
  }

  func application(_ application: NSApplication, open urls: [URL]) {
    guard context != nil else { pendingURLs.append(contentsOf: urls); return }
    if browser == nil { newWindow(nil) }
    for url in urls { browser?.addTab(url: url) }
    window?.makeKeyAndOrderFront(nil)
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if window == nil, let context {
      makeWindow(browser: BrowserStore(context: context))
    }
    window?.makeKeyAndOrderFront(nil)
    return true
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    terminating = true
    return .terminateNow
  }

  func applicationDidBecomeActive(_ notification: Notification) {
    context?.linkHandlers.removeUnavailablePreferences()
    context?.passkeys.refresh()
  }

  func windowDidBecomeKey(_ notification: Notification) {
    guard let window = notification.object as? NSWindow else { return }
    (window.contentView as? BrowserHostingView<BrowserView>)?.alignWindowControls()
    recentWindow = window
    windows[window]?.activate()
  }

  func windowDidResize(_ notification: Notification) { saveWindowFrame(notification) }
  func windowDidMove(_ notification: Notification) { saveWindowFrame(notification) }
  func windowDidExitFullScreen(_ notification: Notification) { saveWindowFrame(notification) }
  private func saveWindowFrame(_ notification: Notification) {
    guard let window = notification.object as? NSWindow else { return }
    (window.contentView as? BrowserHostingView<BrowserView>)?.alignWindowControls()
    windows[window]?.setWindowFrame(NSStringFromRect(window.frame))
  }

  func windowWillClose(_ notification: Notification) {
    guard let window = notification.object as? NSWindow, let browser = windows[window] else { return }
    windows.removeValue(forKey: window)
    context?.unregister(browser, deleteWindow: !terminating)
    for tab in browser.tabs { tab.dispose() }
  }

  @discardableResult
  private func makeWindow(browser: BrowserStore) -> NSWindow {
    let savedFrame = browser.windowFrame
    let window = BrowserWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1180, height: 800),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false
    )
    window.title = "Broder"
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.backgroundColor = .windowBackgroundColor
    window.isMovableByWindowBackground = false
    window.minSize = NSSize(width: 680, height: 480)
    window.delegate = self
    window.isReleasedWhenClosed = false
    let content = BrowserHostingView(rootView: BrowserView(browser: browser))
    content.titleBarHeight = BrowserView.titleBarHeight
    window.contentView = content
    window.navigationWebView = { [weak browser] in browser?.selectedWebTab?.webView }
    browser.onNewWindow = { [weak self] url in self?.openWindow(url: url) }
    browser.tabWindowDestinations = { [weak self, weak browser] in
      guard let self, let browser else { return [] }
      return TabWindowDestination.ordered(in: self.windows, excluding: browser.windowID,
        frontToBack: NSApp.orderedWindows)
    }
    browser.onMoveTabToWindow = { [weak self, weak browser] id, windowID in
      guard let self, let browser, let context = self.context,
        browser.tabs.contains(where: { $0.id == id }) else { return }
      if let windowID {
        guard let target = self.windows.first(where: { $0.value.windowID == windowID }),
          browser.moveTab(id, to: target.value) else { return }
        if target.key.isMiniaturized { target.key.deminiaturize(nil) }
        target.key.makeKeyAndOrderFront(nil)
        return
      }
      let destination = BrowserStore(context: context, restoreSession: false, createInitialTab: false)
      guard browser.moveTab(id, to: destination) else { context.unregister(destination); return }
      self.makeWindow(browser: destination)
    }
    browser.onSelectTabInWindow = { [weak self] windowID, tabID in
      guard let self, let target = self.windows.first(where: { $0.value.windowID == windowID }) else { return }
      target.value.selectTab(tabID)
      target.key.makeKeyAndOrderFront(nil)
    }
    windows[window] = browser
    window.center()
    if let savedFrame {
      let frame = NSRectFromString(savedFrame)
      if frame.width >= window.minSize.width, frame.height >= window.minSize.height,
        NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }) {
        window.setFrame(frame, display: false)
      }
    } else if let recentWindow {
      window.cascadeTopLeft(from: NSPoint(x: recentWindow.frame.minX + 24, y: recentWindow.frame.maxY - 24))
    }
    browser.setWindowFrame(NSStringFromRect(window.frame))
    recentWindow = window
    window.makeKeyAndOrderFront(nil)
    content.alignWindowControls()
    return window
  }

  private func openWindow(url: URL?) {
    guard let context else { return }
    let browser = BrowserStore(context: context, restoreSession: false)
    if let url { browser.navigate(url.absoluteString) }
    makeWindow(browser: browser)
    if url == nil { browser.presentCommandPalette() }
  }

  private func installMenu() {
    let main = NSMenu()
    NSApp.mainMenu = main
    let app = submenu("Broder", in: main)
    item("About Broder", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), in: app, target: NSApp)
    app.addItem(.separator())
    item("Hide Broder", action: #selector(NSApplication.hide(_:)), key: "h", in: app, target: NSApp)
    item("Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), key: "h",
      modifiers: [.command, .option], in: app, target: NSApp)
    item("Show All", action: #selector(NSApplication.unhideAllApplications(_:)), in: app, target: NSApp)
    app.addItem(.separator())
    item("Quit Broder", action: #selector(NSApplication.terminate(_:)), key: "q", in: app, target: NSApp)

    let file = submenu("File", in: main)
    item("New Window", action: #selector(newWindow(_:)), key: "n", in: file)
    item("New Tab", action: #selector(newTab(_:)), key: "t", in: file)
    item("Open Location…", action: #selector(focusAddress(_:)), key: "l", in: file)
    item("Command Palette…", action: #selector(showCommandPalette(_:)), key: "k", in: file)
    item("Close Tab", action: #selector(closeTab(_:)), key: "w", in: file)
    item("Close Window", action: #selector(closeWindow(_:)), key: "w", modifiers: [.command, .shift], in: file)
    item("Close Other Tabs", action: #selector(closeOtherTabs(_:)), key: "w", modifiers: [.command, .option], in: file)
    item("Reopen Closed Tab", action: #selector(reopenTab(_:)), key: "t", modifiers: [.command, .shift], in: file)

    item("Settings…", action: #selector(showSettings(_:)), key: ",", in: app)

    let edit = submenu("Edit", in: main)
    item("Undo", action: Selector(("undo:")), key: "z", in: edit, target: nil)
    item("Redo", action: Selector(("redo:")), key: "z", modifiers: [.command, .shift], in: edit, target: nil)
    edit.addItem(.separator())
    item("Cut", action: #selector(NSText.cut(_:)), key: "x", in: edit, target: nil)
    item("Copy", action: #selector(NSText.copy(_:)), key: "c", in: edit, target: nil)
    item("Paste", action: #selector(NSText.paste(_:)), key: "v", in: edit, target: nil)
    item("Select All", action: #selector(NSText.selectAll(_:)), key: "a", in: edit, target: nil)
    edit.addItem(.separator())
    item("Find on Page…", action: #selector(showFind(_:)), key: "f", in: edit)
    item("Find Next", action: #selector(findNext(_:)), key: "g", in: edit)
    item("Find Previous", action: #selector(findPrevious(_:)), key: "g", modifiers: [.command, .shift], in: edit)

    let view = submenu("View", in: main)
    item("Reload Page", action: #selector(reload(_:)), key: "r", in: view)
    item("Reload Without Cache", action: #selector(reloadFromOrigin(_:)), key: "r",
      modifiers: [.command, .option], in: view)
    item("Stop Loading", action: #selector(stopLoading(_:)), key: ".", in: view)
    view.addItem(.separator())
    item("Zoom In", action: #selector(zoomIn(_:)), key: "+", in: view)
    let zoomAlias = item("Zoom In", action: #selector(zoomIn(_:)), key: "=", in: view)
    zoomAlias.isHidden = true
    zoomAlias.allowsKeyEquivalentWhenHidden = true
    item("Zoom Out", action: #selector(zoomOut(_:)), key: "-", in: view)
    item("Actual Size", action: #selector(resetZoom(_:)), key: "0", in: view)
    item("Downloads", action: #selector(showDownloads(_:)), key: "l", modifiers: [.command, .option], in: view)

    let history = submenu("History", in: main)
    item("Back", action: #selector(goBack(_:)), key: "[", in: history)
    item("Forward", action: #selector(goForward(_:)), key: "]", in: history)
    history.addItem(.separator())
    item("Show History", action: #selector(showHistory(_:)), key: "y", in: history)

    let tabs = submenu("Tabs", in: main)
    item("Next Tab", action: #selector(nextTab(_:)), key: "\t", modifiers: [.control], in: tabs)
    item("Previous Tab", action: #selector(previousTab(_:)), key: "\t", modifiers: [.control, .shift], in: tabs)
    for (key, action, modifiers) in [
      ("]", #selector(nextTab(_:)), NSEvent.ModifierFlags([.command, .shift])),
      ("[", #selector(previousTab(_:)), NSEvent.ModifierFlags([.command, .shift])),
    ] {
      let alias = item("Switch Tab", action: action, key: key, modifiers: modifiers, in: tabs)
      alias.isHidden = true
      alias.allowsKeyEquivalentWhenHidden = true
    }
    for index in 1...9 {
      let menuItem = item(index == 9 ? "Select Last Tab" : "Select Tab \(index)",
        action: #selector(selectTab(_:)), key: "\(index)", in: tabs)
      menuItem.tag = index
    }

    let develop = submenu("Develop", in: main)
    item("Show Web Inspector", action: #selector(inspectWebsite(_:)), key: "i",
      modifiers: [.command, .option], in: develop)
    item("Show Profile Folder", action: #selector(showProfile(_:)), in: develop)

    let windows = submenu("Window", in: main)
    NSApp.windowsMenu = windows
    item("Minimize", action: #selector(NSWindow.performMiniaturize(_:)), key: "m", in: windows, target: nil)
    item("Zoom", action: #selector(NSWindow.performZoom(_:)), in: windows, target: nil)
  }

  private func submenu(_ title: String, in menu: NSMenu) -> NSMenu {
    let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    let submenu = NSMenu(title: title)
    item.submenu = submenu
    menu.addItem(item)
    return submenu
  }

  @discardableResult
  private func item(
    _ title: String, action: Selector, key: String = "",
    modifiers: NSEvent.ModifierFlags = [.command], in menu: NSMenu,
    target: AnyObject? = nil
  ) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
    item.keyEquivalentModifierMask = modifiers
    item.target = target ?? (responds(to: action) ? self : nil)
    menu.addItem(item)
    return item
  }

  @objc private func newWindow(_ sender: Any?) { openWindow(url: nil) }
  @objc private func newTab(_ sender: Any?) {
    if browser == nil { openWindow(url: nil); return }
    browser?.presentNewTabPalette()
  }
  @objc private func showCommandPalette(_ sender: Any?) { browser?.presentCommandPalette() }
  @objc private func closeWindow(_ sender: Any?) { (NSApp.keyWindow ?? window)?.performClose(nil) }
  @objc private func closeOtherTabs(_ sender: Any?) {
    if let id = browser?.selectedID { browser?.closeOtherTabs(keeping: id) }
  }
  @objc private func showFind(_ sender: Any?) { browser?.showFind() }
  @objc private func findNext(_ sender: Any?) { browser?.findNext() }
  @objc private func findPrevious(_ sender: Any?) { browser?.findNext(backwards: true) }
  @objc private func focusAddress(_ sender: Any?) { browser?.focusAddress() }
  @objc private func closeTab(_ sender: Any?) {
    if let key = NSApp.keyWindow, windows[key] == nil { key.performClose(nil); return }
    if browser?.tabs.count == 1 { window?.performClose(nil); return }
    if let id = browser?.selectedID { browser?.closeTab(id) }
  }
  @objc private func reopenTab(_ sender: Any?) { browser?.reopenClosedTab() }
  @objc private func reload(_ sender: Any?) { browser?.selectedWebTab?.webView.reload() }
  @objc private func reloadFromOrigin(_ sender: Any?) { browser?.selectedWebTab?.webView.reloadFromOrigin() }
  @objc private func stopLoading(_ sender: Any?) { browser?.selectedWebTab?.webView.stopLoading() }
  @objc private func goBack(_ sender: Any?) { browser?.selectedWebTab?.webView.goBack() }
  @objc private func goForward(_ sender: Any?) { browser?.selectedWebTab?.webView.goForward() }
  @objc private func nextTab(_ sender: Any?) { browser?.cycleTab(by: 1) }
  @objc private func previousTab(_ sender: Any?) { browser?.cycleTab(by: -1) }
  @objc private func selectTab(_ sender: NSMenuItem) {
    browser?.selectTab(at: sender.tag == 9 ? (browser?.tabs.count ?? 1) - 1 : sender.tag - 1)
  }
  @objc private func showHistory(_ sender: Any?) {
    browser?.openNativeTab(.history)
  }
  @objc private func showDownloads(_ sender: Any?) { browser?.openNativeTab(.downloads) }
  @objc private func showSettings(_ sender: Any?) { browser?.openNativeTab(.settings) }
  @objc private func zoomIn(_ sender: Any?) {
    if let webView = browser?.selectedWebTab?.webView { browser?.setPageZoom(webView.pageZoom + 0.1) }
  }
  @objc private func zoomOut(_ sender: Any?) {
    if let webView = browser?.selectedWebTab?.webView { browser?.setPageZoom(webView.pageZoom - 0.1) }
  }
  @objc private func resetZoom(_ sender: Any?) { browser?.setPageZoom(1) }
  @objc private func showProfile(_ sender: Any?) {
    if let directory = browser?.profile.directory { NSWorkspace.shared.open(directory) }
  }
  @objc private func inspectWebsite(_ sender: Any?) {
    browser?.showWebInspector()
  }
}
