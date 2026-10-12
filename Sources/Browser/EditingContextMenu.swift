import AppKit

/// WebKit's macOS menu-customization callback is SPI. Keep its native edit
/// items and targets so selection, undo, password restrictions and rich paste
/// retain WebKit's behavior; never emulate editing with page JavaScript.
@MainActor
enum EditingContextMenu {
  /// AppKit inserts AutoFill while the menu is opening. Plug-ins stay enabled
  /// so that submenu is inserted; only the categories below are refused.
  private final class CoreEditingMenu: NSMenu {
    override func insertItem(_ item: NSMenuItem, at index: Int) {
      guard !isUnwanted(item) else { return }
      super.insertItem(item, at: min(index, numberOfItems))
    }
  }

  private static func makeMenu(title: String = "") -> NSMenu {
    let menu = CoreEditingMenu(title: title)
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
    let editing = menu.items.contains {
      $0.identifier?.rawValue == "WKMenuItemIdentifierPaste" || $0.tag == 13 || $0.tag == 14
    }
    let simplified = makeMenu(title: menu.title)
    simplified.autoenablesItems = menu.autoenablesItems
    for item in menu.items where editing ? isKept(item) : !isUnwanted(item) {
      menu.removeItem(item)
      simplified.addItem(item)
    }
    if editing, !simplified.items.contains(where: { $0.action == NSSelectorFromString("selectAll:") }) {
      let selectAll = NSMenuItem(title: "Select All", action: NSSelectorFromString("selectAll:"), keyEquivalent: "a")
      selectAll.keyEquivalentModifierMask = .command
      simplified.addItem(selectAll)
    }
    return simplified
  }

  /// Editing menus keep native edit commands and any other submenu, including
  /// AutoFill. Named categories stay out even when they are submenus.
  nonisolated private static func isKept(_ item: NSMenuItem) -> Bool {
    if isUnwanted(item) || item.isSeparatorItem { return false }
    if item.submenu != nil || isAutoFill(item) { return true }
    let action = item.action.map(NSStringFromSelector)
    return [8, 13, 14].contains(item.tag)
      || item.identifier?.rawValue == "WKMenuItemIdentifierCopy"
      || item.identifier?.rawValue == "WKMenuItemIdentifierPaste"
      || ["cut:", "copy:", "paste:", "selectAll:", "undo:", "redo:"].contains(action ?? "")
  }

  nonisolated private static func isAutoFill(_ item: NSMenuItem) -> Bool {
    let fields = [item.title, item.identifier?.rawValue ?? "", item.action.map(NSStringFromSelector) ?? ""]
    return fields.contains { $0.range(of: "autofill", options: .caseInsensitive) != nil }
  }

  nonisolated private static func isUnwanted(_ item: NSMenuItem) -> Bool {
    if item.action == NSSelectorFromString("importFromDevice:")
      || item.action == NSSelectorFromString("showWritingTools:") { return true }
    let fields = [
      item.title, item.submenu?.title ?? "", item.identifier?.rawValue ?? "",
      item.action.map(NSStringFromSelector) ?? "",
    ]
    let blocked = [
      "writing tool", "writingtool", "proofread", "rewrite", "summar",
      "translate", "spelling", "grammar", "share", "inspect", "take photo",
      "services", "substitution", "transformation", "speech", "look up", "lookup",
    ]
    return fields.contains { field in
      let lower = field.lowercased()
      return blocked.contains { lower.contains($0) }
    }
  }
}
