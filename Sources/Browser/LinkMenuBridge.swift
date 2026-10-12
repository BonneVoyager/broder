import AppKit
import WebKit

/// Add Broder's link-opening actions to WebKit's native context menu while
/// retaining its Inspect Element action and the original hit-test target.
@MainActor
final class LinkMenuBridge: NSObject {
  private let openTab: (URL, Bool) -> Void
  private let openWindow: (URL) -> Void
  private var actions: [MenuAction] = []

  init(openTab: @escaping (URL, Bool) -> Void, openWindow: @escaping (URL) -> Void) {
    self.openTab = openTab
    self.openWindow = openWindow
  }

  static func linkURL(in element: NSObject) -> URL? {
    let hitTest = NSSelectorFromString("hitTestResult")
    let linkURL = NSSelectorFromString("absoluteLinkURL")
    let editable = NSSelectorFromString("isContentEditable")
    guard element.responds(to: hitTest),
      let result = element.perform(hitTest)?.takeUnretainedValue() as? NSObject,
      result.responds(to: linkURL) else { return nil }
    if let method = class_getInstanceMethod(type(of: result), editable) {
      typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
      if unsafeBitCast(method_getImplementation(method), to: Getter.self)(result, editable) { return nil }
    }
    return result.perform(linkURL)?.takeUnretainedValue() as? URL
  }

  func makeMenu(for url: URL, proposed: NSMenu? = nil) -> NSMenu {
    let menu = NSMenu()
    actions = []
    add("Open Link in New Tab", to: menu) { [weak self] in self?.openTab(url, false) }
    add("Open Link in New Window", to: menu) { [weak self] in self?.openWindow(url) }
    if let proposed {
      for item in proposed.items where EditingContextMenu.isInspectElement(item) {
        proposed.removeItem(item)
        menu.addItem(.separator())
        menu.addItem(item)
      }
    }
    return EditingContextMenu.simplify(menu)
  }

  private func add(_ title: String, to menu: NSMenu, perform: @escaping () -> Void) {
    let action = MenuAction(perform)
    actions.append(action)
    let item = NSMenuItem(title: title, action: #selector(MenuAction.run(_:)), keyEquivalent: "")
    item.target = action
    menu.addItem(item)
  }
}

@MainActor
private final class MenuAction: NSObject {
  let perform: () -> Void
  init(_ perform: @escaping () -> Void) { self.perform = perform }
  @objc func run(_ sender: Any?) { perform() }
}
