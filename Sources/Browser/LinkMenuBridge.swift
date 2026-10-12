import AppKit
import WebKit

/// macOS WKUIDelegate has no public link-context-menu callback. Intercept only
/// link menus in an isolated content world; all other native menus stay intact.
@MainActor
final class LinkMenuBridge: NSObject, WKScriptMessageHandler {
  private weak var webView: WKWebView?
  private let openTab: (URL, Bool) -> Void
  private let openWindow: (URL) -> Void
  private var actions: [MenuAction] = []

  init(webView: WKWebView, openTab: @escaping (URL, Bool) -> Void, openWindow: @escaping (URL) -> Void) {
    self.webView = webView
    self.openTab = openTab
    self.openWindow = openWindow
  }

  func install(in controller: WKUserContentController) {
    controller.add(self, contentWorld: .defaultClient, name: "broderLinkMenu")
    if !controller.userScripts.contains(where: { $0.source == Self.script }) {
      controller.addUserScript(WKUserScript(source: Self.script, injectionTime: .atDocumentStart,
        forMainFrameOnly: false, in: .defaultClient))
    }
  }

  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    guard let address = message.body as? String, let url = URL(string: address),
      ["http", "https", "file"].contains(url.scheme?.lowercased() ?? ""),
      let webView, let window = webView.window else { return }
    let menu = makeMenu(for: url)
    let point = webView.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
    menu.popUp(positioning: nil, at: point, in: webView)
  }

  func makeMenu(for url: URL) -> NSMenu {
    let menu = NSMenu()
    actions = []
    add("Open Link", to: menu) { [weak self] in self?.webView?.load(URLRequest(url: url)) }
    add("Open Link in New Tab", to: menu) { [weak self] in self?.openTab(url, false) }
    add("Open Link in New Window", to: menu) { [weak self] in self?.openWindow(url) }
    menu.addItem(.separator())
    add("Copy Link", to: menu) {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(url.absoluteString, forType: .string)
    }
    return menu
  }

  private func add(_ title: String, to menu: NSMenu, perform: @escaping () -> Void) {
    let action = MenuAction(perform)
    actions.append(action)
    let item = NSMenuItem(title: title, action: #selector(MenuAction.run(_:)), keyEquivalent: "")
    item.target = action
    menu.addItem(item)
  }

  private static let script = #"""
    document.addEventListener('contextmenu', event => {
      const path = event.composedPath();
      // Keep macOS's editing and AutoFill menus, including fields inside links.
      if (path.some(node => node instanceof Element &&
        (node.matches('input, textarea, select') || node.isContentEditable))) return;
      const link = path.find(node => node instanceof Element && node.matches('a[href], area[href]'));
      if (!link) return;
      let url;
      try { url = new URL(link.getAttribute('href'), document.baseURI); } catch { return; }
      if (!['http:', 'https:', 'file:'].includes(url.protocol)) return;
      event.preventDefault();
      window.webkit.messageHandlers.broderLinkMenu.postMessage(url.href);
    }, true);
    """#
}

@MainActor
private final class MenuAction: NSObject {
  let perform: () -> Void
  init(_ perform: @escaping () -> Void) { self.perform = perform }
  @objc func run(_ sender: Any?) { perform() }
}
