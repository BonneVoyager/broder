import AppKit
import SwiftUI

/// Only WindowDragView opts into window dragging. In particular, a mouse down
/// on SwiftUI tab content must never fall through to AppKit's title bar drag.
@MainActor
public final class BrowserHostingView<Content: View>: NSHostingView<Content> {
  public var titleBarHeight: CGFloat = 40
  public override var mouseDownCanMoveWindow: Bool { false }

  public override func layout() {
    super.layout()
    alignWindowControls()
  }

  public func alignWindowControls() {
    guard let window, !window.styleMask.contains(.fullScreen) else { return }
    let center = convert(NSPoint(x: 0, y: isFlipped ? titleBarHeight / 2 : bounds.height - titleBarHeight / 2), to: nil)
    for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
      guard let button = window.standardWindowButton(type), let parent = button.superview else { continue }
      let y = parent.convert(center, from: nil).y - button.frame.height / 2
      button.setFrameOrigin(NSPoint(x: button.frame.minX, y: y))
    }
  }
}
