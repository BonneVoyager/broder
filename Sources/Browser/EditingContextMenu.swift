import AppKit

/// WebKit's macOS menu-customization callback is SPI. Keep its native edit
/// items and targets so selection, undo, password restrictions and rich paste
/// retain WebKit's behavior; never emulate editing with page JavaScript.
@MainActor
enum EditingContextMenu {
  /// AppKit also inserts items while opening the menu, after WebKit's callback.
  /// Filter at NSMenu's insertion primitive so those never appear on screen.
  private final class CoreEditingMenu: NSMenu {
    override func insertItem(_ item: NSMenuItem, at index: Int) {
      guard isCoreAction(item) else { return }
      super.insertItem(item, at: min(index, numberOfItems))
    }
  }

  private static func makeMenu(title: String = "") -> NSMenu {
    let menu = CoreEditingMenu(title: title)
    menu.allowsContextMenuPlugIns = false
    if #available(macOS 15.2, *) { menu.automaticallyInsertsWritingToolsItems = false }
    return menu
  }

  static func fieldMenu(secure: Bool) -> NSMenu {
    let menu = makeMenu()
    let items: [(String, String, String)] = secure
      ? [("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")]
      : [("Undo", "undo:", "z"), ("Redo", "redo:", "Z"),
        ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")]
    for (title, selector, key) in items {
      let item = NSMenuItem(title: title, action: NSSelectorFromString(selector), keyEquivalent: key)
      item.keyEquivalentModifierMask = selector == "redo:" ? [.command, .shift] : .command
      menu.addItem(item)
    }
    return menu
  }

  static func simplify(_ menu: NSMenu) -> NSMenu {
    // macOS WebCore ContextMenuAction: Copy=8, Cut=13, Paste=14. Paste also
    // carries the stable WKMenuItemIdentifierPaste identifier.
    guard menu.items.contains(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierPaste" || $0.tag == 13 || $0.tag == 14 })
    else { return menu }
    let simplified = makeMenu(title: menu.title)
    simplified.autoenablesItems = menu.autoenablesItems
    for item in menu.items where isCoreAction(item) {
      menu.removeItem(item)
      simplified.addItem(item)
    }
    if !simplified.items.contains(where: { $0.action == NSSelectorFromString("selectAll:") }) {
      let selectAll = NSMenuItem(title: "Select All", action: NSSelectorFromString("selectAll:"), keyEquivalent: "a")
      selectAll.keyEquivalentModifierMask = .command
      simplified.addItem(selectAll)
    }
    return simplified
  }

  nonisolated private static func isCoreAction(_ item: NSMenuItem) -> Bool {
    guard !item.isSeparatorItem, item.submenu == nil else { return false }
    let action = item.action.map(NSStringFromSelector)
    return [8, 13, 14].contains(item.tag)
      || item.identifier?.rawValue == "WKMenuItemIdentifierCopy"
      || item.identifier?.rawValue == "WKMenuItemIdentifierPaste"
      || ["cut:", "copy:", "paste:", "selectAll:", "undo:", "redo:"].contains(action ?? "")
  }
}
