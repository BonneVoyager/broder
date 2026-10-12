import AppKit

/// One window-local monitor handles middle-clicks without intercepting tab
/// selection, context menus, or tab/window dragging.
@MainActor
public final class TabBarMouseView: NSView {
  public var tabFrames: [UUID: CGRect] = [:]
  public var visibleTabRect: CGRect = .zero
  public var enabled = true
  public var closeTab: ((UUID) -> Void)?
  private var monitor: Any?
  public override var isFlipped: Bool { true }
  public override func hitTest(_ point: NSPoint) -> NSView? { nil }

  public override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    stop()
    guard window != nil else { return }
    monitor = NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) { [weak self] event in
      self?.handleMouseDown(event) == true ? nil : event
    }
  }

  public func stop() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
  }

  @discardableResult
  func handleMouseDown(_ event: NSEvent) -> Bool {
    guard enabled, event.type == .otherMouseDown, event.buttonNumber == 2,
      let window, event.window === window, let closeTab else { return false }
    let point = convert(event.locationInWindow, from: nil)
    guard bounds.contains(point), visibleTabRect.contains(point),
      let id = tabFrames.first(where: { $0.value.contains(point) })?.key else { return false }
    closeTab(id)
    return true
  }
}
