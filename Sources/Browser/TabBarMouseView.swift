import AppKit

/// Claims a press on a tab or title-bar control before AppKit turns that
/// mouse-down into a window drag. A click selects, closes, or runs the
/// control; movement reorders the tab. Empty title-bar space is not claimed,
/// so it still moves the window. Control-clicks are left for the context menu.
@MainActor
public final class TabBarMouseView: NSView {
  public var tabFrames: [UUID: CGRect] = [:]
  public var visibleTabRect: CGRect = .zero
  public var controlFrames: [CGRect] = []
  public var hoveredTabID: UUID?
  public var commandPressed = false
  public var enabled = true {
    didSet { if !enabled { finishTracking(commitClick: false) } }
  }
  public var closeTab: ((UUID) -> Void)?
  public var closeOtherTabs: ((UUID) -> Void)?
  public var selectTab: ((UUID) -> Void)?
  public var controlClick: ((Int) -> Void)?
  public var updateTabDrag: ((UUID, CGFloat) -> Void)?
  public var endTabDrag: (() -> Void)?
  private var monitor: Any?
  private var dragMonitor: Any?
  private var resignObserver: NSObjectProtocol?
  private var session: MouseSession?
  private weak var hookedWindow: BrowserWindow?
  private struct MouseSession {
    enum Kind { case tab(UUID, closeHit: Bool), control(Int) }
    var kind: Kind
    var startX: CGFloat
    var dragged = false
  }
  public override var isFlipped: Bool { true }
  public override func hitTest(_ point: NSPoint) -> NSView? { nil }

  public override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    let browser = window as? BrowserWindow
    stop()
    guard window != nil else { return }
    if let browser {
      browser.tabBarMouse = self
      hookedWindow = browser
    }
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .otherMouseDown]) { [weak self] event in
      guard let self else { return event }
      if event.type == .leftMouseDown { return self.handleLeftMouseDown(event) ? nil : event }
      return self.handleMouseDown(event) ? nil : event
    }
  }

  public func stop() {
    finishTracking(commitClick: false)
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    if let hookedWindow, hookedWindow.tabBarMouse === self { hookedWindow.tabBarMouse = nil }
    hookedWindow = nil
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

  /// True when this press is on a tab or another title-bar control. Window
  /// dragging consults this so those presses never move the window, including
  /// a control-click that is intentionally not claimed for tracking.
  func claims(_ event: NSEvent) -> Bool {
    guard enabled, let window, event.window === window else { return false }
    let point = convert(event.locationInWindow, from: nil)
    guard bounds.contains(point), visibleTabRect.contains(point) else { return false }
    if tabFrames.values.contains(where: { $0.contains(point) }) { return true }
    return controlFrames.contains(where: { $0.contains(point) })
  }

  @discardableResult
  func handleLeftMouseDown(_ event: NSEvent) -> Bool {
    // A missed mouse-up (for example after the app resigns) must not keep
    // swallowing later drags. The next press ends that session first.
    if session != nil { finishTracking(commitClick: false) }
    guard event.type == .leftMouseDown, event.buttonNumber == 0,
      !event.modifierFlags.contains(.control), claims(event) else { return false }
    let point = convert(event.locationInWindow, from: nil)
    if let id = tabFrames.first(where: { $0.value.contains(point) })?.key, let frame = tabFrames[id] {
      let closeHit = hoveredTabID == id && !commandPressed && closeSlot(in: frame).contains(point)
      session = MouseSession(kind: .tab(id, closeHit: closeHit), startX: event.locationInWindow.x)
    } else if let index = controlFrames.firstIndex(where: { $0.contains(point) }) {
      session = MouseSession(kind: .control(index), startX: event.locationInWindow.x)
    } else {
      return false
    }
    installDragMonitor()
    return true
  }

  @discardableResult
  func handleTrackedMouse(_ event: NSEvent) -> Bool {
    guard var session else { return false }
    if event.type == .leftMouseUp {
      finishTracking(commitClick: true, option: event.modifierFlags.contains(.option))
      return true
    }
    guard event.type == .leftMouseDragged else { return false }
    let translation = event.locationInWindow.x - session.startX
    if !session.dragged {
      guard abs(translation) >= 4 else { return true }
      session.dragged = true
      self.session = session
    }
    if case .tab(let id, _) = self.session?.kind { updateTabDrag?(id, translation) }
    return true
  }

  private func finishTracking(commitClick: Bool, option: Bool = false) {
    guard let session else { removeDragMonitor(); return }
    let dragged = session.dragged
    self.session = nil
    removeDragMonitor()
    switch session.kind {
    case .tab(let id, let closeHit):
      if dragged { endTabDrag?() }
      else if commitClick {
        if closeHit {
          if option { closeOtherTabs?(id) } else { closeTab?(id) }
        } else { selectTab?(id) }
      }
    case .control(let index):
      if !dragged, commitClick { controlClick?(index) }
    }
  }

  private func installDragMonitor() {
    guard dragMonitor == nil else { return }
    dragMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
      guard let self else { return event }
      return self.handleTrackedMouse(event) ? nil : event
    }
    resignObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
        // Leave the notification callback before removing its observer.
        DispatchQueue.main.async {
          MainActor.assumeIsolated { self?.finishTracking(commitClick: false) }
        }
      }
  }

  private func removeDragMonitor() {
    if let dragMonitor { NSEvent.removeMonitor(dragMonitor) }
    self.dragMonitor = nil
    if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
    self.resignObserver = nil
  }

  /// TabButton insets its close button by 8 points and draws it in a 20-point slot.
  private func closeSlot(in frame: CGRect) -> CGRect {
    CGRect(x: frame.minX + 8, y: frame.minY, width: 20, height: frame.height)
  }
}
