import AppKit

/// WebKit's macOS menu-customization callback is SPI. Keep its native edit
/// items and targets so selection, undo, password restrictions and rich paste
/// retain WebKit's behavior; never emulate editing with page JavaScript.
@MainActor
enum EditingContextMenu {
  private static let trackedMenus = NSHashTable<NSMenu>.weakObjects()
  private static let observer = MenuObserver()
  private static var observing = false

  private static func track(_ menu: NSMenu) {
    trackedMenus.add(menu)
    guard !observing else { return }
    observing = true
    NotificationCenter.default.addObserver(observer, selector: #selector(MenuObserver.didBeginTracking(_:)),
      name: NSMenu.didBeginTrackingNotification, object: nil)
    NotificationCenter.default.addObserver(observer, selector: #selector(MenuObserver.didAddItem(_:)),
      name: NSMenu.didAddItemNotification, object: nil)
  }

  @MainActor
  private final class MenuObserver: NSObject {
    // AppKit posts these notifications on the main thread while changing menus.
    @objc func didBeginTracking(_ notification: Notification) {
      guard let menu = notification.object as? NSMenu, isTracked(menu) else { return }
      trim(menu)
    }

    @objc func didAddItem(_ notification: Notification) {
      guard let menu = notification.object as? NSMenu, isTracked(menu) else { return }
      // Wait for AppKit's insertion to finish before changing that menu.
      DispatchQueue.main.async { [weak menu] in if let menu { trim(menu) } }
    }
  }

  private static func isTracked(_ menu: NSMenu) -> Bool {
    trackedMenus.contains(menu) || menu.items.contains { $0.identifier?.rawValue == "WKMenuItemIdentifierPaste" }
  }

  static func fieldMenu(secure: Bool) -> NSMenu {
    let menu = NSMenu()
    let items: [(String, String, String)] = secure
      ? [("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")]
      : [("Undo", "undo:", "z"), ("Redo", "redo:", "Z"),
        ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")]
    for (title, selector, key) in items {
      let item = NSMenuItem(title: title, action: NSSelectorFromString(selector), keyEquivalent: key)
      item.keyEquivalentModifierMask = selector == "redo:" ? [.command, .shift] : .command
      menu.addItem(item)
    }
    track(menu)
    return menu
  }

  static func simplify(_ menu: NSMenu) -> NSMenu {
    // macOS WebCore ContextMenuAction: Copy=8, Cut=13, Paste=14. Paste also
    // carries the stable WKMenuItemIdentifierPaste identifier.
    guard menu.items.contains(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierPaste" || $0.tag == 13 || $0.tag == 14 })
    else { return menu }
    track(menu)
    trim(menu)
    return menu
  }

  private static func trim(_ menu: NSMenu) {
    for item in menu.items {
      let action = item.action.map(NSStringFromSelector)
      let keep = [8, 13, 14].contains(item.tag)
        || item.identifier?.rawValue == "WKMenuItemIdentifierCopy"
        || item.identifier?.rawValue == "WKMenuItemIdentifierPaste"
        || ["cut:", "copy:", "paste:", "selectAll:", "undo:", "redo:"].contains(action ?? "")
      if !keep { menu.removeItem(item) }
    }
    if !menu.items.contains(where: { $0.action == NSSelectorFromString("selectAll:") }) {
      let selectAll = NSMenuItem(title: "Select All", action: NSSelectorFromString("selectAll:"), keyEquivalent: "a")
      selectAll.keyEquivalentModifierMask = .command
      menu.addItem(selectAll)
    }
  }
}
