import AppKit

/// Overlay only the empty title bar. Returning nil inside a control's rectangle
/// lets its underlying button or tab drag receive the mouse down instead.
@MainActor
public final class WindowDragView: NSView {
  public var exclusions: [CGRect] = []
  public var enabled = true
  public override var isFlipped: Bool { true }
  public override var mouseDownCanMoveWindow: Bool { false }

  public override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    guard enabled, bounds.contains(local), !exclusions.contains(where: { $0.contains(local) }) else { return nil }
    return self
  }

  public override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2 { window?.performZoom(nil) }
    else { window?.performDrag(with: event) }
  }
}
