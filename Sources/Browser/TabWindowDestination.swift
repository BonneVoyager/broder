import AppKit

/// A snapshot of the other browser windows, taken when a tab menu is presented.
public struct TabWindowDestination: Identifiable, Equatable {
  public let id: UUID
  public let title: String
  public let tabCount: Int
  public let isMiniaturized: Bool

  @MainActor
  public static func ordered(in windows: [NSWindow: BrowserStore], excluding sourceID: UUID,
    frontToBack: [NSWindow]) -> [TabWindowDestination] {
    // AppKit supplies desktop stacking order. Minimized/off-desktop windows
    // missing from that list remain available at the end in creation order.
    let visible = frontToBack.filter { windows[$0] != nil && !$0.isMiniaturized }
    let remaining = windows.keys.filter { !visible.contains($0) }.sorted {
      $0.windowNumber < $1.windowNumber
    }
    return (visible + remaining).compactMap { window in
      guard let browser = windows[window], browser.windowID != sourceID else { return nil }
      return TabWindowDestination(id: browser.windowID, title: browser.selectedTab?.title ?? "Broder",
        tabCount: browser.tabs.count, isMiniaturized: window.isMiniaturized)
    }
  }
}
