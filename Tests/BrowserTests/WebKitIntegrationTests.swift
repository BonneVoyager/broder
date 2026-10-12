import AppKit
import Combine
import Foundation
import Testing
import WebKit
@testable import Browser

private final class FixtureServer {
  let process = Process()
  let baseURL: URL

  init() throws {
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    process.arguments = [URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("fixture-server.py").path]
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    var line = Data()
    while let byte = try output.fileHandleForReading.read(upToCount: 1), !byte.isEmpty {
      if byte[0] == 10 { break }
      line.append(byte)
    }
    guard let port = Int(String(decoding: line, as: UTF8.self)) else {
      process.terminate()
      throw NSError(domain: "Broder.Test", code: 1)
    }
    baseURL = URL(string: "http://127.0.0.1:\(port)")!
  }

  deinit { if process.isRunning { process.terminate() } }
  func url(_ path: String) -> URL { baseURL.appendingPathComponent(path) }
}

@MainActor
private func waitUntil(_ condition: () -> Bool) async throws {
  for _ in 0..<200 {
    if condition() { return }
    try await Task.sleep(for: .milliseconds(50))
  }
  throw NSError(domain: "Broder.Test", code: 2, userInfo: [NSLocalizedDescriptionKey: "WebKit did not reach the expected state within 10 seconds."])
}

@MainActor
private func javascript(_ script: String, in view: WKWebView) async throws -> String {
  try await withCheckedThrowingContinuation { continuation in
    view.evaluateJavaScript(script) { value, error in
      if let error { continuation.resume(throwing: error) }
      else { continuation.resume(returning: String(describing: value ?? "undefined")) }
    }
  }
}

@MainActor
private func linkIsGreen(in view: WKWebView) async throws -> Bool {
  // Paint is the observable behavior: computed style intentionally conceals :visited.
  let configuration = WKSnapshotConfiguration()
  configuration.rect = CGRect(x: 5, y: 25, width: 10, height: 10)
  let image = try await view.takeSnapshot(configuration: configuration)
  let bitmap = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
  let color = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.deviceRGB))
  return color.greenComponent > 0.8 && color.redComponent < 0.2
}

@Suite(.serialized)
@MainActor
struct WebKitIntegrationTests {
  @Test func rightClickingALinkOmitsBackAndForwardRegardlessOfHistory() async throws {
    let server = try FixtureServer()
    let store = try browser()
    let tab = try #require(store.selectedWebTab)
    let view = tab.webView
    let probe = ContextMenuProbe(tab: tab)
    view.uiDelegate = probe
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = view
    window.orderFront(nil)
    defer {
      window.contentView = nil
      window.close()
      for tab in store.tabs { tab.dispose() }
      try? FileManager.default.removeItem(at: store.profile.directory)
    }

    let linkURL = server.url("link-target")
    func openLinkMenu(back: Bool, forward: Bool) async throws -> NSMenu {
      let previousCount = probe.menus.count
      let rectangle = try await javascript("""
        (() => {
          const link = document.querySelector('a');
          link.href = '\(linkURL.absoluteString)';
          link.innerHTML = '<span id="link-child">Right-click this link</span>';
          const rect = document.getElementById('link-child').getBoundingClientRect();
          return JSON.stringify({x: rect.left + rect.width / 2, y: rect.top + rect.height / 2});
        })()
        """, in: view)
      let point = try #require(JSONSerialization.jsonObject(with: Data(rectangle.utf8)) as? [String: Double])
      let x = try #require(point["x"]), y = try #require(point["y"])
      let location = view.convert(NSPoint(x: x, y: view.isFlipped ? y : view.bounds.height - y), to: nil)
      // Route a native right-click to a child of a link. The probe forwards
      // WebKit's actual proposed menu and hit test to BrowserTab, then cancels
      // presentation so the test doesn't leave a popup on the user's desktop.
      for type: NSEvent.EventType in [.rightMouseDown, .rightMouseUp] {
        window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: location,
          modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
          context: nil, eventNumber: 0, clickCount: 1, pressure: type == .rightMouseDown ? 1 : 0)))
      }
      try await waitUntil { probe.menus.count == previousCount + 1 }
      let menu = try #require(probe.menus.last)
      menu.update()
      #expect(view.canGoBack == back && view.canGoForward == forward)
      #expect(menu.items.prefix(2).map(\.title) == ["Open Link in New Tab", "Open Link in New Window"])
      #expect(menu.item(withTitle: "Back") == nil && menu.item(withTitle: "Forward") == nil)
      let inspect = try #require(menu.items.first(where: EditingContextMenu.isInspectElement))
      #expect(inspect === probe.nativeInspectItem && !inspect.isHidden)
      return menu
    }

    view.load(URLRequest(url: server.url("one")))
    try await waitUntil { view.title == "One" && !view.isLoading }
    _ = try await openLinkMenu(back: false, forward: false)
    view.load(URLRequest(url: server.url("two")))
    try await waitUntil { view.title == "Two" && !view.isLoading }
    _ = try await openLinkMenu(back: true, forward: false)
    view.load(URLRequest(url: server.url("ui-check")))
    try await waitUntil { view.title == "Type-safe UI Check" && !view.isLoading }
    _ = try await openLinkMenu(back: true, forward: false)
    view.goBack()
    try await waitUntil { view.url == server.url("two") && !view.isLoading }
    _ = try await openLinkMenu(back: true, forward: true)
    view.goBack()
    try await waitUntil { view.url == server.url("one") && !view.isLoading }
    _ = try await openLinkMenu(back: false, forward: true)
    view.goForward()
    try await waitUntil { view.url == server.url("two") && !view.isLoading }

    let menu = try await openLinkMenu(back: true, forward: true)
    let tabCount = store.tabs.count
    menu.performActionForItem(at: 0)
    #expect(store.tabs.count == tabCount + 1 && store.tabs.last?.sessionURL == linkURL)
    #expect(store.selectedID == tab.id)
    #expect(view.url == server.url("two"))
  }

  @Test func websiteTypingDoesNotFallThroughToNativeKeyHandling() async throws {
    let store = try browser()
    let tab = try #require(store.selectedWebTab)
    let container = TabWebViewContainer(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
    let window = BrowserWindow(contentRect: container.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = container
    container.update(tabs: [tab], selectedID: tab.id)
    let nativeResponder = KeyRecordingResponder()
    nativeResponder.nextResponder = container.nextResponder
    container.nextResponder = nativeResponder
    NSApp.setActivationPolicy(.regular)
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    defer {
      window.close()
      for tab in store.tabs { tab.dispose() }
      try? FileManager.default.removeItem(at: store.profile.directory)
    }
    // A script can insert a character while WebKit reports the key unhandled,
    // especially while initializing an empty rich-text editor. Subsequent keys
    // use native contenteditable insertion. Clearing reinitializes the editor.
    tab.webView.loadHTMLString("""
      <title>Keyboard Checks</title><input id="plain">
      <div id="editor" tabindex="0" role="textbox"></div>
      <script>
        const editor = document.getElementById('editor');
        editor.addEventListener('keypress', event => {
          if (!editor.isContentEditable && event.key.length === 1) editor.textContent += event.key;
        });
        editor.addEventListener('keyup', () => {
          if (editor.textContent && !editor.isContentEditable) {
            editor.contentEditable = 'true';
            const range = document.createRange();
            range.selectNodeContents(editor); range.collapse(false);
            getSelection().removeAllRanges(); getSelection().addRange(range);
          }
        });
      </script>
      """, baseURL: nil)
    try await waitUntil { tab.title == "Keyboard Checks" && !tab.isLoading }
    #expect(window.makeFirstResponder(tab.webView))
    _ = try await javascript("document.getElementById('plain').focus(); 'ready'", in: tab.webView)
    for _ in 0..<2 {
      _ = try await javascript("document.getElementById('plain').value = ''; 'cleared'", in: tab.webView)
      try sendKey("a", keyCode: 0, in: window)
      try await Task.sleep(for: .milliseconds(100))
      #expect(try await javascript("document.getElementById('plain').value", in: tab.webView) == "a")
    }
    _ = try await javascript("document.getElementById('editor').focus(); 'ready'", in: tab.webView)
    for _ in 0..<2 {
      _ = try await javascript("editor.contentEditable = 'false'; editor.textContent = ''; 'cleared'", in: tab.webView)
      try sendKey("a", keyCode: 0, in: window)
      try await Task.sleep(for: .milliseconds(100))
      #expect(try await javascript("editor.textContent", in: tab.webView) == "a")
      try sendKey("b", keyCode: 11, in: window)
      try await Task.sleep(for: .milliseconds(100))
      #expect(try await javascript("editor.textContent", in: tab.webView) == "ab")
    }
    #expect(nativeResponder.keyDownCount == 0)
  }

  @Test func websiteDialogsReturnTheExpectedJavaScriptValuesWithoutNativePanels() async throws {
    let server = try FixtureServer()
    let store = try browser()
    let tab = try #require(store.selectedWebTab)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = tab.webView
    defer {
      window.contentView = nil
      window.close()
      for tab in store.tabs { tab.dispose() }
      try? FileManager.default.removeItem(at: store.profile.directory)
    }
    tab.load(server.url("dialogs"))
    try await waitUntil { tab.title == "Dialog Checks" && !tab.isLoading }
    let alert = Task { try await javascript("alert('Message'); 'acknowledged'", in: tab.webView) }
    try await waitUntil { tab.dialogs.current != nil }
    let alertRequest = try #require(tab.dialogs.current)
    #expect(alertRequest.origin == server.baseURL.absoluteString)
    tab.dialogs.respond(to: alertRequest.id, with: .init(action: "accept"))
    #expect(try await alert.value == "acknowledged")
    for accepted in [true, false] {
      let confirmation = Task { try await javascript("String(confirm('Continue?'))", in: tab.webView) }
      try await waitUntil { tab.dialogs.current != nil }
      tab.dialogs.respond(to: try #require(tab.dialogs.current).id, with: .init(action: accepted ? "accept" : "cancel"))
      #expect(try await confirmation.value == String(accepted))
    }
    let prompt = Task { try await javascript("JSON.stringify(prompt('Enter text', 'initial'))", in: tab.webView) }
    try await waitUntil { tab.dialogs.current != nil }
    let promptRequest = try #require(tab.dialogs.current)
    #expect(promptRequest.fields.first?.value == "initial")
    tab.dialogs.respond(to: promptRequest.id, with: .init(action: "accept", values: ["text": ""]))
    #expect(try await prompt.value == "\"\"")
    let cancelled = Task { try await javascript("JSON.stringify(prompt('Enter text'))", in: tab.webView) }
    try await waitUntil { tab.dialogs.current != nil }
    tab.dialogs.cancelAll()
    #expect(try await cancelled.value == "null")
    #expect(tab.responds(to: NSSelectorFromString("_webView:getContextMenuFromProposedMenu:forElement:userInfo:completionHandler:")))
  }

  @Test func basicAuthenticationUsesTheSharedOverlayAndCanRetryOrCancel() async throws {
    let server = try FixtureServer()
    let store = try browser()
    let tab = try #require(store.selectedWebTab)
    defer {
      for tab in store.tabs { tab.dispose() }
      try? FileManager.default.removeItem(at: store.profile.directory)
    }
    tab.load(server.url("basic-auth"))
    try await waitUntil { tab.dialogs.current != nil }
    let first = try #require(tab.dialogs.current)
    #expect(first.origin == server.baseURL.absoluteString && first.fields.last?.isSecure == true)
    tab.dialogs.respond(to: first.id, with: .init(action: "accept", values: ["username": "test", "password": "incorrect"]))
    try await waitUntil { tab.dialogs.current?.id != first.id && tab.dialogs.current != nil }
    let retry = try #require(tab.dialogs.current)
    #expect(retry.message.contains("weren't accepted") && retry.fields.last?.value == "")
    tab.dialogs.respond(to: retry.id, with: .init(action: "accept", values: ["username": "test", "password": "password"]))
    try await waitUntil { tab.title == "Authenticated" && !tab.isLoading }
    #expect(tab.dialogs.current == nil)
    let other = try FixtureServer()
    tab.load(other.url("basic-auth"))
    try await waitUntil { tab.dialogs.current != nil }
    tab.dialogs.cancelAll()
    try await waitUntil { !tab.isLoading }
    #expect(tab.dialogs.current == nil && tab.title != "Authenticated")
  }

  @Test func credentialFieldsKeepNativeMenusAndWebAuthnAPIs() async throws {
    let server = try FixtureServer()
    let store = try browser()
    let tab = try #require(store.selectedWebTab)
    defer {
      for tab in store.tabs { tab.dispose() }
      try? FileManager.default.removeItem(at: store.profile.directory)
    }
    tab.load(server.url("credentials"))
    try await waitUntil { tab.title == "Native Credentials" && !tab.isLoading }
    let menus = try await javascript("""
      (() => {
        const fields = ['username', 'password', 'code', 'linked-password', 'editable'].map(id => document.getElementById(id));
        fields.push(document.getElementById('shadow').shadowRoot.getElementById('shadow-password'));
        return String(fields.every(field => field.dispatchEvent(new MouseEvent('contextmenu',
          {bubbles: true, cancelable: true, composed: true}))));
      })()
      """, in: tab.webView)
    #expect(menus == "true")
    let nativeWebAuthn = try await javascript("""
      String(isSecureContext && typeof PublicKeyCredential.isConditionalMediationAvailable === 'function' &&
      typeof PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable === 'function' &&
      navigator.credentials.create.toString().includes('[native code]') &&
      navigator.credentials.get.toString().includes('[native code]'))
      """, in: tab.webView)
    #expect(nativeWebAuthn == "true")
  }

  @Test func sideMouseButtonsNavigateOnceOnReleaseInTheSelectedWindow() async throws {
    let server = try FixtureServer()
    let store = try browser()
    let tab = try #require(store.selectedWebTab)
    let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = tab.webView
    window.navigationWebView = { [weak store] in store?.selectedWebTab?.webView }
    window.orderFront(nil)
    defer {
      window.close()
      for tab in store.tabs { tab.dispose() }
      try? FileManager.default.removeItem(at: store.profile.directory)
    }
    for path in ["one", "two", "ui-check"] {
      tab.load(server.url(path))
      let expectedTitle = path == "two" ? "Two" : path == "one" ? "One" : "Type-safe UI Check"
      try await waitUntil {
        tab.webView.url == server.url(path) && tab.title == expectedTitle &&
          !tab.webView.isLoading && !tab.isLoading
      }
    }
    _ = try await javascript("window.mouseEvents = 0; for (let kind of ['mousedown', 'mouseup']) addEventListener(kind, () => mouseEvents++); 'ready'", in: tab.webView)
    window.sendEvent(try sideMouseEvent(in: window, type: .otherMouseDown, button: 3))
    window.sendEvent(try sideMouseEvent(in: window, type: .otherMouseDragged, button: 3))
    try await Task.sleep(for: .milliseconds(100))
    #expect(tab.webView.url == server.url("ui-check") && !tab.isLoading)
    #expect(try await javascript("mouseEvents", in: tab.webView) == "0")
    window.sendEvent(try sideMouseEvent(in: window, type: .otherMouseUp, button: 3))
    try await waitUntil { tab.title == "Two" && !tab.isLoading }
    for type: NSEvent.EventType in [.otherMouseDown, .otherMouseUp] {
      window.sendEvent(try sideMouseEvent(in: window, type: type, button: 3))
    }
    try await waitUntil { tab.title == "One" && !tab.isLoading }
    #expect(tab.webView.backForwardList.forwardList.count == 2)
    for path in ["two", "ui-check"] {
      window.sendEvent(try sideMouseEvent(in: window, type: .otherMouseDown, button: 4))
      #expect(tab.webView.url != server.url(path) && !tab.isLoading)
      window.sendEvent(try sideMouseEvent(in: window, type: .otherMouseUp, button: 4))
      let expectedTitle = path == "two" ? "Two" : path == "one" ? "One" : "Type-safe UI Check"
      try await waitUntil {
        tab.webView.url == server.url(path) && tab.title == expectedTitle &&
          !tab.webView.isLoading && !tab.isLoading
      }
    }
    // Native tabs must not navigate an inactive WebKit page.
    store.openNativeTab(.settings)
    for button: Int64 in [3, 4] {
      for type: NSEvent.EventType in [.otherMouseDown, .otherMouseUp] {
        window.sendEvent(try sideMouseEvent(in: window, type: type, button: button))
      }
    }
    try await Task.sleep(for: .milliseconds(100))
    #expect(tab.webView.url == server.url("ui-check") && !tab.isLoading)
    store.selectTab(tab.id)
    window.sendEvent(try sideMouseEvent(in: window, type: .otherMouseUp, button: 4))
    #expect(tab.webView.url == server.url("ui-check") && !tab.isLoading) // End of history.
  }

  @Test func nativeNavigationSwipesAndResponderActionsUseTheSelectedPage() async throws {
    let server = try FixtureServer()
    let store = try browser()
    let tab = try #require(store.selectedWebTab)
    let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = tab.webView
    window.navigationWebView = { [weak store] in store?.selectedWebTab?.webView }
    window.orderFront(nil)
    defer {
      window.close()
      for tab in store.tabs { tab.dispose() }
      try? FileManager.default.removeItem(at: store.profile.directory)
    }
    tab.load(server.url("one"))
    try await waitUntil { tab.title == "One" && !tab.isLoading }
    tab.load(server.url("two"))
    try await waitUntil { tab.title == "Two" && !tab.isLoading }

    // WebKit already handles the native callback over the page, without a
    // custom mouse-button handler or an additional navigation action.
    tab.webView.swipe(with: try navigationSwipe(direction: 4))
    try await waitUntil { tab.title == "One" && !tab.isLoading }
    #expect(tab.webView.url == server.url("one"))
    tab.webView.swipe(with: try navigationSwipe(direction: 0, phase: 4))
    #expect(NSApp.sendAction(#selector(BrowserWindow.goForward(_:)), to: window, from: nil))
    try await waitUntil { tab.title == "Two" && !tab.isLoading }

    window.swipe(with: try navigationSwipe(direction: 4))
    try await waitUntil { tab.title == "One" && !tab.isLoading }
    window.swipe(with: try navigationSwipe(direction: 8))
    try await waitUntil { tab.title == "Two" && !tab.isLoading }

    store.openNativeTab(.settings)
    #expect(NSApp.sendAction(#selector(BrowserWindow.goBack(_:)), to: window, from: nil))
    window.swipe(with: try navigationSwipe(direction: 4))
    try await Task.sleep(for: .milliseconds(100))
    #expect(tab.webView.url == server.url("two") && !tab.isLoading)
    store.selectTab(tab.id)
    window.swipe(with: try navigationSwipe(direction: 1)) // Vertical swipe.
    window.swipe(with: try navigationSwipe(direction: 0, phase: 4)) // Gesture end.
    #expect(tab.webView.url == server.url("two") && !tab.isLoading)
    #expect(NSApp.sendAction(#selector(BrowserWindow.goBack(_:)), to: window, from: nil))
    try await waitUntil { tab.title == "One" && !tab.isLoading }
  }

  @Test func localInspectorOpensInsideTheAppWithoutChangingThePageViewport() async throws {
    let server = try FixtureServer()
    let store = try browser()
    let tab = try #require(store.selectedWebTab)
    let container = TabWebViewContainer(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
    let window = NSWindow(contentRect: container.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = container
    let subscription = store.$attachedWebTabs.combineLatest(store.$selectedID).sink { tabs, selected in
      container.update(tabs: tabs, selectedID: selected)
    }
    window.orderFront(nil)
    defer {
      subscription.cancel()
      tab.dispose()
      window.close()
      for tab in store.tabs { tab.dispose() }
      try? FileManager.default.removeItem(at: store.profile.directory)
    }
    tab.load(server.url("ui-check"))
    try await waitUntil { tab.favicon != nil && !tab.isLoading }
    let viewport = tab.webView.bounds.size
    let timeOrigin = try await javascript("performance.timeOrigin", in: tab.webView)
    let inspector = try #require(WebInspector(webView: tab.webView))
    store.showWebInspector()
    #expect(store.errorMessage == nil)
    try await waitUntil { inspector.isVisible && inspector.frontend?.window?.isVisible == true }
    let frontend = try #require(inspector.frontend)
    #expect(frontend.window !== window)
    #expect(frontend.url?.lastPathComponent == "Main.html")
    #expect(tab.webView.window === window && tab.webView.bounds.size == viewport)
    #expect(try await javascript("performance.timeOrigin", in: tab.webView) == timeOrigin)
    // Normal updates/zoom leave the floating inspector and its live target intact.
    store.setPageZoom(1.25)
    container.update(tabs: store.attachedWebTabs, selectedID: store.selectedID)
    #expect(inspector.isVisible && frontend.window?.isVisible == true)
    store.closeTab(tab.id)
    try await waitUntil { !inspector.isVisible }
  }

  @Test func recentPagesKeepTheirWindowViewportAndJavaScriptStateAcrossSwitches() async throws {
    let server = try FixtureServer()
    let store = try browser()
    let first = try #require(store.selectedWebTab)
    let container = TabWebViewContainer(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
    let window = NSWindow(contentRect: container.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = container
    let subscription = store.$attachedWebTabs.combineLatest(store.$selectedID).sink { tabs, selected in
      container.update(tabs: tabs, selectedID: selected)
    }
    window.orderFront(nil)
    defer {
      subscription.cancel()
      window.close()
      for tab in store.tabs { tab.dispose() }
      try? FileManager.default.removeItem(at: store.profile.directory)
    }
    first.load(server.url("ui-check"))
    try await waitUntil { first.favicon != nil && !first.isLoading }
    let marker = UUID().uuidString
    _ = try await javascript("window.broderMarker = '\(marker)'", in: first.webView)
    let timeOrigin = try await javascript("performance.timeOrigin", in: first.webView)
    let resizeCount = try await javascript("resizes", in: first.webView)
    let viewport = first.webView.bounds.size
    #expect(window.makeFirstResponder(first.webView))
    let second = store.addTab(url: server.url("two"))
    try await waitUntil { second.title == "Two" && !second.isLoading }
    #expect(first.webView.window === window && second.webView.window === window)
    #expect(first.webView.superview === container && first.webView.isHidden)
    #expect(!second.webView.isHidden && first.webView.bounds.size == viewport)
    #expect((window.firstResponder as? NSView)?.isDescendant(of: second.webView) == true)
    #expect(container.hitTest(NSPoint(x: 400, y: 300))?.isDescendant(of: second.webView) == true)
    store.openNativeTab(.settings)
    #expect(first.webView.window === window && second.webView.window === window)
    #expect(first.webView.isHidden && second.webView.isHidden)
    store.selectTab(first.id)
    #expect(!first.webView.isHidden && second.webView.isHidden)
    #expect(try await javascript("window.broderMarker", in: first.webView) == marker)
    #expect(try await javascript("performance.timeOrigin", in: first.webView) == timeOrigin)
    #expect(try await javascript("resizes", in: first.webView) == resizeCount)
    // Expiring the hidden view detaches it. Selecting it again preserves its
    // live document: eviction is not a page reload or a destructive suspension.
    try store.context.database.execute("UPDATE tab_focus SET last_active_at=? WHERE tab_id=?",
      [.real(Date().timeIntervalSince1970 - 60), .text(second.id.uuidString)])
    try store.refreshAttachedTabs()
    #expect(second.webView.window == nil && first.webView.window === window)
    store.selectTab(second.id)
    #expect(second.webView.window === window)
    #expect(try await javascript("performance.getEntriesByType('navigation').length", in: second.webView) == "1")
    container.setFrameSize(NSSize(width: 800, height: 600))
    container.layoutSubtreeIfNeeded()
    #expect(first.webView.bounds.size == container.bounds.size && second.webView.bounds.size == container.bounds.size)
  }

  @Test func sessionIconsAreDownsampledSharedAndRequestsAreBounded() async throws {
    let server = try FixtureServer()
    let assets = PageAssets()
    let url = server.url("icon.png")
    async let firstLoad = assets.icon(for: url)
    async let concurrentLoad = assets.icon(for: url)
    let (first, concurrent) = await (firstLoad, concurrentLoad)
    let icon = try #require(first)
    #expect(icon === concurrent)
    #expect(icon === (await assets.icon(for: url)))
    let bitmap = try #require(icon.cgImage(forProposedRect: nil, context: nil, hints: nil))
    #expect(bitmap.width <= 32 && bitmap.height <= 32)
    let (count, _) = try await URLSession.shared.data(from: server.url("icon-count"))
    #expect(String(decoding: count, as: UTF8.self) == "1")
    let svg = try #require(await assets.icon(for: server.url("icon.svg")))
    let svgBitmap = try #require(svg.cgImage(forProposedRect: nil, context: nil, hints: nil))
    #expect(svgBitmap.width == 32 && svgBitmap.height == 32)
    let svgColor = try #require(NSBitmapImageRep(cgImage: svgBitmap).colorAt(x: 16, y: 16)?.usingColorSpace(.deviceRGB))
    #expect(svgColor.blueComponent > 0.9 && svgColor.redComponent < 0.1)
    #expect(await assets.icon(for: server.url("icon-oversize")) == nil)
    let tasks = (0..<16).map { index in
      Task { @MainActor in await assets.icon(for: URL(string: server.url("icon.png").absoluteString + "?slow=\(index)")!) }
    }
    for _ in 0..<25 {
      #expect(assets.activeRequestCount <= PageAssets.maximumConcurrentRequests)
      try await Task.sleep(for: .milliseconds(20))
    }
    for task in tasks { #expect(await task.value != nil) }
    #expect(assets.activeRequestCount == 0)
  }

  @Test func tabFaviconAndPreviewAreSessionResources() async throws {
    let server = try FixtureServer()
    let store = try browser()
    let tab = try #require(store.selectedWebTab)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = tab.webView
    window.orderFront(nil)
    defer {
      window.close()
      for tab in store.tabs { tab.dispose() }
      try? FileManager.default.removeItem(at: store.profile.directory)
    }
    tab.load(server.url("ui-check"))
    try await waitUntil { tab.favicon != nil && !tab.isLoading }
    let image = try #require(await tab.requestPreview())
    #expect(image.size.width == 320)
    let bitmap = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
    #expect(bitmap.width == 320 && bitmap.height <= 640)
    #expect(tab.cachedPreview != nil)
    let selected = store.selectedID
    let background = store.addTab(url: server.url("ui-check"), select: false)
    try await waitUntil { background.favicon != nil && !background.isLoading }
    #expect(background.webView.window == nil)
    let backgroundImage = try #require(await background.requestPreview())
    let backgroundBitmap = try #require(backgroundImage.cgImage(forProposedRect: nil, context: nil, hints: nil))
    let color = try #require(NSBitmapImageRep(cgImage: backgroundBitmap).colorAt(x: 310, y: 200)?.usingColorSpace(.deviceRGB))
    #expect(color.blueComponent > 0.98 && color.redComponent < 0.96)
    #expect(store.selectedID == selected && background.webView.window == nil)
    let files = try FileManager.default.contentsOfDirectory(atPath: store.profile.directory.path)
    #expect(!files.contains { $0.hasSuffix(".png") || $0.hasSuffix(".ico") })
  }

  private func browser() throws -> BrowserStore {
    _ = NSApplication.shared
    return try BrowserStore(profile: Profile(directory: FileManager.default.temporaryDirectory
      .appendingPathComponent("broder-integration-\(UUID().uuidString)", isDirectory: true)))
  }

  @Test func visitedLinkPaintSurvivesBackRedirectAndRestart() async throws {
    let server = try FixtureServer()
    let store = try browser()
    let tab = try #require(store.selectedWebTab)
    #expect(store.context.visitedLinks.isSupported)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = tab.webView
    window.orderFront(nil)
    defer {
      window.close()
      for tab in store.tabs { tab.dispose() }
      try? FileManager.default.removeItem(at: store.profile.directory)
    }
    tab.load(server.url("visited"))
    try await waitUntil { tab.title == "Visited Links" && !tab.isLoading }
    #expect(try await linkIsGreen(in: tab.webView) == false)
    _ = try await javascript("document.getElementById('visited-link').click(); 'clicked'", in: tab.webView)
    try await waitUntil { tab.webView.url?.path == "/target" && !tab.isLoading
      && store.historyEntries.first?.url == server.url("target").absoluteString }
    #expect(try store.context.history.visitedURLs().contains(server.url("redirect")))
    tab.webView.goBack()
    try await waitUntil { tab.title == "Visited Links" && !tab.isLoading }
    #expect(try await linkIsGreen(in: tab.webView))
    // WebKit deliberately hides the real visited color from page JavaScript.
    #expect(try await javascript("getComputedStyle(document.querySelector('a')).backgroundColor", in: tab.webView) == "rgb(255, 0, 0)")
    let restored = try BrowserStore(profile: store.profile)
    defer { for tab in restored.tabs { tab.dispose() } }
    let restoredTab = try #require(restored.selectedWebTab)
    window.contentView = restoredTab.webView
    try await waitUntil { restoredTab.title == "Visited Links" && !restoredTab.isLoading }
    #expect(try await linkIsGreen(in: restoredTab.webView))
    restored.clearHistory()
    #expect(try await linkIsGreen(in: restoredTab.webView) == false)
  }

  @Test func navigationHistoryUserAgentAndLocationDenial() async throws {
    let server = try FixtureServer()
    let store = try browser()
    defer { for tab in store.tabs { tab.dispose() }; try? FileManager.default.removeItem(at: store.profile.directory) }
    let tab = try #require(store.selectedWebTab)
    tab.load(server.url("one"))
    try await waitUntil { tab.title == "One" && !tab.isLoading }
    #expect(try await javascript("navigator.userAgent", in: tab.webView) == SafariUserAgent.current)
    #expect(store.historyEntries.first?.title == "One")
    #expect(try await javascript("document.querySelector('a').dispatchEvent(new MouseEvent('contextmenu', {bubbles:true,cancelable:true}))", in: tab.webView) == "1")
    #expect(try await javascript("document.querySelector('h1').dispatchEvent(new MouseEvent('contextmenu', {bubbles:true,cancelable:true}))", in: tab.webView) == "1")
    tab.load(server.url("two"))
    try await waitUntil { tab.title == "Two" && !tab.isLoading }
    #expect(tab.canGoBack)
    tab.webView.goBack()
    try await waitUntil { tab.title == "One" && !tab.isLoading }
    #expect(tab.canGoForward)
    store.permissions.set(.block, for: .location)
    _ = try await javascript("navigator.geolocation.getCurrentPosition(() => document.title = 'unexpected-location', e => document.title = 'location-denied-' + e.code); 'requested'", in: tab.webView)
    try await waitUntil { tab.title == "location-denied-1" }
    #expect(store.permissions.origins.contains(server.baseURL.absoluteString))
    let second = store.addTab(url: server.url("two"))
    try await waitUntil { second.title == "Two" && !second.isLoading }
    #expect(tab.title == "location-denied-1")
    #expect(second.webView !== tab.webView)
  }

  @Test func attachmentBlobAndCancelledDownloads() async throws {
    let server = try FixtureServer()
    let store = try browser()
    defer { for tab in store.tabs { tab.dispose() }; try? FileManager.default.removeItem(at: store.profile.directory) }
    store.downloads.setDirectory(store.profile.directory.appendingPathComponent("Downloads", isDirectory: true))
    let tab = try #require(store.selectedWebTab)
    tab.load(server.url("one"))
    try await waitUntil { tab.title == "One" && !tab.isLoading }
    _ = try await javascript("document.querySelector('a[href=\"/download\"]').click(); 'clicked'", in: tab.webView)
    try await waitUntil { store.downloads.items.first?.status == .completed }
    let file = try #require(store.downloads.items.first?.destination)
    #expect(try String(contentsOf: file, encoding: .utf8) == "Broder download test\n")
    #expect(store.selectedTab?.kind == .downloads)
    store.selectTab(tab.id)
    _ = try await javascript("const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob(['blob download'], {type:'text/plain'})); a.download = 'blob.txt'; document.body.append(a); a.click(); 'clicked'", in: tab.webView)
    try await waitUntil { store.downloads.items.count == 2 && store.downloads.items.first?.status == .completed }
    let blob = try #require(store.downloads.items.first?.destination)
    #expect(try String(contentsOf: blob, encoding: .utf8) == "blob download")
    tab.load(server.url("slow"))
    try await waitUntil { store.downloads.items.count == 3 && store.downloads.items.first?.status == .downloading }
    let slow = try #require(store.downloads.items.first)
    store.closeTab(tab.id)
    #expect(slow.status == .downloading)
    store.downloads.cancel(slow)
    try await waitUntil { slow.status == .cancelled }
    let restored = try DownloadStore(url: store.profile.databaseURL)
    #expect(restored.items.count == 3)
    #expect(restored.items.filter { $0.status == .completed }.count == 2)
    store.downloads.clearFinished()
    #expect(store.downloads.items.isEmpty)
    #expect(FileManager.default.fileExists(atPath: file.path))
  }

  @Test func siteZoomAppliesAcrossTabsNavigationAndRestart() async throws {
    let server = try FixtureServer()
    let otherSite = try FixtureServer()
    let store = try browser()
    defer { for tab in store.tabs { tab.dispose() }; try? FileManager.default.removeItem(at: store.profile.directory) }
    store.zoom.setDefaultLevel(1.25)
    let first = try #require(store.selectedWebTab)
    #expect(first.webView.pageZoom == 1.25)
    first.load(server.url("one"))
    try await waitUntil { first.title == "One" && !first.isLoading }
    store.setPageZoom(1.5)
    #expect(first.webView.pageZoom == 1.5)
    let second = store.addTab(url: server.url("two"))
    try await waitUntil { second.title == "Two" && !second.isLoading }
    #expect(second.webView.pageZoom == 1.5)
    store.zoom.setDefaultLevel(1.1)
    #expect(first.webView.pageZoom == 1.5)
    #expect(second.webView.pageZoom == 1.5)
    first.load(otherSite.url("one"))
    try await waitUntil { first.webView.url == otherSite.url("one") && !first.isLoading
      && store.historyEntries.first?.url == otherSite.url("one").absoluteString }
    #expect(first.webView.pageZoom == 1.1)
    first.webView.goBack()
    try await waitUntil { first.webView.url == server.url("one") && !first.isLoading
      && store.historyEntries.first?.url == server.url("one").absoluteString }
    #expect(first.webView.pageZoom == 1.5)
    let restored = try BrowserStore(profile: store.profile)
    defer { for tab in restored.tabs { tab.dispose() } }
    #expect(restored.zoom.defaultLevel == 1.1)
    #expect(restored.zoom.level(for: server.baseURL) == 1.5)
    #expect(restored.selectedWebTab?.webView.pageZoom == 1.5)
  }

  @Test func adBlockBlocksResourcesAndHidesElements() async throws {
    let server = try FixtureServer()
    let store = try browser()
    defer { for tab in store.tabs { tab.dispose() }; try? FileManager.default.removeItem(at: store.profile.directory) }
    let rules = #"[{"trigger":{"url-filter":"/broder-test-ad\\.js"},"action":{"type":"block"}},{"trigger":{"url-filter":".*"},"action":{"type":"css-display-none","selector":".broder-test-ad"}}]"#
    try await store.blocker.install(data: Data(rules.utf8))
    let tab = try #require(store.selectedWebTab)
    tab.load(server.url("one"))
    try await waitUntil { tab.title == "One" && !tab.isLoading }
    #expect(try await javascript("getComputedStyle(document.querySelector('.broder-test-ad')).display", in: tab.webView) == "none")
    _ = try await javascript("fetch('/broder-test-ad.js').then(() => document.title='ad-loaded').catch(() => document.title='ad-blocked'); 'requested'", in: tab.webView)
    try await waitUntil { tab.title == "ad-blocked" }
    store.blocker.setEnabled(false)
    tab.load(server.url("two"))
    try await waitUntil { tab.title == "Two" && !tab.isLoading }
    #expect(try await javascript("getComputedStyle(document.querySelector('.broder-test-ad')).display", in: tab.webView) != "none")
    _ = try await javascript("fetch('/broder-test-ad.js').then(() => document.title='ad-loaded').catch(() => document.title='ad-blocked'); 'requested'", in: tab.webView)
    try await waitUntil { tab.title == "ad-loaded" }
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["BRODER_EASYLIST_TEST_FILE"] != nil))
  func fullEasyListCompiles() async throws {
    let filename = try #require(ProcessInfo.processInfo.environment["BRODER_EASYLIST_TEST_FILE"])
    let store = try browser()
    defer { for tab in store.tabs { tab.dispose() }; try? FileManager.default.removeItem(at: store.profile.directory) }
    let data = try Data(contentsOf: URL(fileURLWithPath: filename))
    try await store.blocker.install(data: data)
    #expect(store.blocker.ruleCount > 1_000)
    #expect(store.blocker.enabled)
    #expect(store.blocker.errorMessage == nil)
  }
}

@MainActor
private final class ContextMenuProbe: NSObject, WKUIDelegate {
  let tab: BrowserTab
  var menus: [NSMenu] = []
  var nativeInspectItem: NSMenuItem?

  init(tab: BrowserTab) { self.tab = tab }

  @objc(_webView:getContextMenuFromProposedMenu:forElement:userInfo:completionHandler:)
  func webView(_ webView: WKWebView, getContextMenuFromProposedMenu menu: NSMenu,
    forElement element: NSObject, userInfo: NSSecureCoding?, completionHandler: @escaping (NSMenu?) -> Void) {
    nativeInspectItem = menu.items.first(where: EditingContextMenu.isInspectElement)
    tab.webView(webView, getContextMenuFromProposedMenu: menu, forElement: element, userInfo: userInfo) { result in
      if let result { self.menus.append(result) }
      completionHandler(nil)
    }
  }
}

@MainActor
private final class KeyRecordingResponder: NSResponder {
  var keyDownCount = 0
  override func keyDown(with event: NSEvent) { keyDownCount += 1 }
}

@MainActor
private func sendKey(_ characters: String, keyCode: UInt16, in window: NSWindow) throws {
  for type: NSEvent.EventType in [.keyDown, .keyUp] {
    let event = try #require(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
      context: nil, characters: characters, charactersIgnoringModifiers: characters,
      isARepeat: false, keyCode: keyCode))
    window.sendEvent(event)
  }
}

/// Build the same native navigation gesture as Mac Mouse Fix's TouchSimulator.
/// These undocumented fields are confined to the test fixture; no event is posted.
@MainActor
private func navigationSwipe(direction: Int64, phase: Int64 = 1) throws -> NSEvent {
  let event = try #require(CGEvent(source: nil))
  for (field, value) in [(55, Int64(29)), (110, Int64(16)), (132, phase), (115, direction)] {
    event.setIntegerValueField(try #require(CGEventField(rawValue: UInt32(field))), value: value)
  }
  let nativeEvent = try #require(NSEvent(cgEvent: event))
  #expect(nativeEvent.type == .swipe)
  return nativeEvent
}

@MainActor
private func sideMouseEvent(in window: NSWindow, type: NSEvent.EventType, button: Int64) throws -> NSEvent {
  let event = try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 500, y: 50),
    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
    context: nil, eventNumber: 0, clickCount: 1, pressure: type == .otherMouseUp ? 0 : 1))
  let cgEvent = try #require(event.cgEvent)
  cgEvent.setIntegerValueField(.mouseEventButtonNumber, value: button)
  return try #require(NSEvent(cgEvent: cgEvent))
}
