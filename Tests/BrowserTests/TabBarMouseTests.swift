import AppKit
import SwiftUI
import Testing
@testable import Browser

@Suite(.serialized) @MainActor
struct TabBarMouseTests {
  @Test func draggingCrossesTabCentersWithoutOscillatingAfterReorder() {
    let first = UUID(), second = UUID(), third = UUID()
    let slots = [CGRect(x: 84, y: 5, width: 180, height: 30),
      CGRect(x: 269, y: 5, width: 180, height: 30), CGRect(x: 454, y: 5, width: 180, height: 30)]
    var drag = TabDrag(id: first, initialCenter: slots[0].midX)
    let frames = [first: slots[0], second: slots[1], third: slots[2]]
    drag.translation = 184
    #expect(drag.reorderTarget(in: [first, second, third], frames: frames) == nil)
    drag.translation = 186
    #expect(drag.reorderTarget(in: [first, second, third], frames: frames) == second)
    #expect(drag.reorderTarget(in: [second, first, third],
      frames: [second: slots[0], first: slots[1], third: slots[2]]) == nil)
    drag.translation = 375
    #expect(drag.reorderTarget(in: [first, second, third], frames: frames) == third)
    // After reaching the last slot, the same gesture can reverse all the way back.
    drag.translation = -1
    #expect(drag.reorderTarget(in: [second, third, first],
      frames: [second: slots[0], third: slots[1], first: slots[2]]) == second)
    #expect(drag.reorderTarget(in: [second, third], frames: frames) == nil)
  }

  @Test func pressOnATabReordersItAndDoesNotSelect() throws {
    let window = makeWindow()
    let view = TabBarMouseView(frame: NSRect(x: 0, y: 0, width: 680, height: 40))
    window.contentView?.addSubview(view)
    defer { view.stop(); window.close() }
    let id = UUID()
    view.bounds = view.frame
    view.visibleTabRect = view.bounds
    view.tabFrames = [id: CGRect(x: 82, y: 4, width: 180, height: 30)]
    var selected: [UUID] = []
    var translations: [CGFloat] = []
    var ended = 0
    view.selectTab = { selected.append($0) }
    view.updateTabDrag = { dragged, translation in
      #expect(dragged == id)
      translations.append(translation)
    }
    view.endTabDrag = { ended += 1 }

    let origin = NSPoint(x: 150, y: 16)
    let down = try mouseEvent(in: window, view: view, point: origin, type: .leftMouseDown, button: 0)
    #expect(view.claims(down))
    #expect(view.handleLeftMouseDown(down))
    let nudge = try mouseEvent(in: window, view: view, point: NSPoint(x: 153, y: 16), type: .leftMouseDragged, button: 0)
    #expect(view.handleTrackedMouse(nudge))
    #expect(translations.isEmpty)
    let drag = try mouseEvent(in: window, view: view, point: NSPoint(x: 110, y: 20), type: .leftMouseDragged, button: 0)
    #expect(view.handleTrackedMouse(drag))
    #expect(translations == [drag.locationInWindow.x - down.locationInWindow.x])
    #expect(view.handleTrackedMouse(try mouseEvent(in: window, view: view, point: NSPoint(x: 110, y: 20),
      type: .leftMouseUp, button: 0)))
    #expect(selected.isEmpty && ended == 1)

    #expect(view.handleLeftMouseDown(down))
    #expect(view.handleTrackedMouse(drag))
    let outside = try mouseEvent(in: window, view: view, point: NSPoint(x: 10, y: 16), type: .leftMouseDown, button: 0)
    #expect(!view.handleLeftMouseDown(outside))
    #expect(ended == 2)
    #expect(!view.handleTrackedMouse(drag))
  }

  @Test func clickSelectsAndCloseSlotRespectsHoverCommandAndOption() throws {
    let window = makeWindow()
    let view = TabBarMouseView(frame: NSRect(x: 0, y: 0, width: 680, height: 40))
    window.contentView?.addSubview(view)
    defer { view.stop(); window.close() }
    let id = UUID()
    view.visibleTabRect = view.bounds
    view.tabFrames = [id: CGRect(x: 82, y: 4, width: 180, height: 30)]
    var selected: [UUID] = []
    var closed: [UUID] = []
    var closedOthers: [UUID] = []
    view.selectTab = { selected.append($0) }
    view.closeTab = { closed.append($0) }
    view.closeOtherTabs = { closedOthers.append($0) }

    func click(_ point: NSPoint, flags: NSEvent.ModifierFlags = []) throws {
      #expect(view.handleLeftMouseDown(try mouseEvent(in: window, view: view, point: point,
        type: .leftMouseDown, button: 0, modifierFlags: flags)))
      #expect(view.handleTrackedMouse(try mouseEvent(in: window, view: view, point: point,
        type: .leftMouseUp, button: 0, modifierFlags: flags)))
    }
    try click(NSPoint(x: 150, y: 16))
    view.hoveredTabID = id
    try click(NSPoint(x: 100, y: 16))
    try click(NSPoint(x: 100, y: 16), flags: .option)
    view.commandPressed = true
    try click(NSPoint(x: 100, y: 16))
    #expect(selected == [id, id])
    #expect(closed == [id])
    #expect(closedOthers == [id])
    #expect(!view.handleLeftMouseDown(try mouseEvent(in: window, view: view, point: NSPoint(x: 150, y: 16),
      type: .leftMouseDown, button: 0, modifierFlags: .control)))
    #expect(selected.count == 2)
  }

  @Test func titleBarControlsClickWithoutDraggingAndEmptySpaceIsNotClaimed() throws {
    let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let view = TabBarMouseView(frame: NSRect(x: 0, y: 560, width: 800, height: 40))
    window.contentView?.addSubview(view)
    defer { view.stop(); window.close() }
    view.frame = NSRect(x: 0, y: 560, width: 800, height: 40)
    view.visibleTabRect = CGRect(x: 0, y: 0, width: 800, height: 40)
    view.controlFrames = [CGRect(x: 300, y: 5, width: 28, height: 30), CGRect(x: 340, y: 5, width: 28, height: 30)]
    #expect(window.tabBarMouse === view)
    var clicks: [Int] = []
    view.controlClick = { clicks.append($0) }
    let down = try mouseEvent(in: window, view: view, point: NSPoint(x: 350, y: 16), type: .leftMouseDown, button: 0)
    #expect(view.claims(down))
    #expect(view.handleLeftMouseDown(down))
    let dragged = try mouseEvent(in: window, view: view, point: NSPoint(x: 370, y: 16), type: .leftMouseDragged, button: 0)
    #expect(view.handleTrackedMouse(dragged))
    #expect(view.handleTrackedMouse(try mouseEvent(in: window, view: view, point: NSPoint(x: 370, y: 16),
      type: .leftMouseUp, button: 0)))
    #expect(clicks.isEmpty)
    #expect(view.handleLeftMouseDown(try mouseEvent(in: window, view: view, point: NSPoint(x: 310, y: 16),
      type: .leftMouseDown, button: 0)))
    #expect(view.handleTrackedMouse(try mouseEvent(in: window, view: view, point: NSPoint(x: 310, y: 16),
      type: .leftMouseUp, button: 0)))
    #expect(clicks == [0])
    let empty = try mouseEvent(in: window, view: view, point: NSPoint(x: 500, y: 16), type: .leftMouseDown, button: 0)
    #expect(!view.claims(empty) && !view.handleLeftMouseDown(empty))
    view.enabled = false
    #expect(!view.claims(down))
    view.stop()
    #expect(window.tabBarMouse == nil)
  }

  @Test func tabContentCannotMoveWindowAndControlsStayCenteredAfterResize() throws {
    _ = NSApplication.shared
    let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    let content = BrowserHostingView(rootView: Color.clear.ignoresSafeArea())
    content.titleBarHeight = 40
    window.contentView = content
    defer { window.close() }
    #expect(!content.mouseDownCanMoveWindow)
    for size in [NSSize(width: 800, height: 600), NSSize(width: 1000, height: 700)] {
      window.setContentSize(size)
      content.layoutSubtreeIfNeeded()
      content.alignWindowControls()
      for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
        let button = try #require(window.standardWindowButton(type))
        let rect = button.convert(button.bounds, to: content)
        let distanceFromTop = content.isFlipped ? rect.midY : content.bounds.height - rect.midY
        #expect(abs(distanceFromTop - 20) < 0.5)
        #expect(button.superview?.bounds.contains(button.frame) == true)
      }
    }
  }

  @Test func browserWindowPassesMiddleAndExtraButtonsToTheUnderlyingView() throws {
    _ = NSApplication.shared
    let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let view = MouseRecordingView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    window.contentView = view
    window.orderFront(nil)
    defer { window.close() }
    for button: Int64 in [2, 5] {
      window.sendEvent(try mouseEvent(in: window, view: view, point: NSPoint(x: 100, y: 100), button: button))
      window.sendEvent(try mouseEvent(in: window, view: view, point: NSPoint(x: 100, y: 100), type: .otherMouseUp, button: button))
    }
    #expect(view.buttons == [2, 2, 5, 5])
  }

  @Test func middleClickOnlyClosesVisibleTabsInItsWindow() throws {
    let window = makeWindow()
    let otherWindow = makeWindow()
    let view = TabBarMouseView(frame: NSRect(x: 13, y: 7, width: 680, height: 32))
    window.contentView?.addSubview(view)
    defer { view.stop(); window.close(); otherWindow.close() }
    let left = UUID(), middle = UUID(), right = UUID()
    view.visibleTabRect = CGRect(x: 82, y: 0, width: 586, height: 32)
    view.tabFrames = [left: CGRect(x: 54, y: 4, width: 154, height: 24),
      middle: CGRect(x: 213, y: 4, width: 154, height: 24),
      right: CGRect(x: 630, y: 4, width: 154, height: 24)]
    var closed: [UUID] = []
    view.closeTab = { closed.append($0) }

    for point in [NSPoint(x: 70, y: 16), NSPoint(x: 675, y: 16),
      NSPoint(x: 400, y: 16), NSPoint(x: 100, y: 50), NSPoint(x: 100, y: 3)] {
      #expect(!view.handleMouseDown(try mouseEvent(in: window, view: view, point: point)))
    }
    let point = NSPoint(x: 100, y: 16)
    #expect(!view.handleMouseDown(try mouseEvent(in: window, view: view, point: point, type: .leftMouseDown, button: 0)))
    #expect(!view.handleMouseDown(try mouseEvent(in: window, view: view, point: point, type: .rightMouseDown, button: 1)))
    #expect(!view.handleMouseDown(try mouseEvent(in: window, view: view, point: point, button: 3)))
    #expect(!view.handleMouseDown(try mouseEvent(in: otherWindow, view: view, point: point)))
    view.enabled = false
    #expect(!view.handleMouseDown(try mouseEvent(in: window, view: view, point: point)))
    #expect(closed.isEmpty)
    view.enabled = true
    for x: CGFloat in [100, 300, 660] {
      #expect(view.handleMouseDown(try mouseEvent(in: window, view: view, point: NSPoint(x: x, y: 16))))
    }
    #expect(closed == [left, middle, right])
    #expect(view.hitTest(point) == nil)
  }

  @Test func middleClickPreservesSelectionAndReturnsToPreviousTab() throws {
    _ = NSApplication.shared
    let profile = try Profile(directory: FileManager.default.temporaryDirectory.appendingPathComponent("broder-middle-click-\(UUID())"))
    defer { try? FileManager.default.removeItem(at: profile.directory) }
    let store = try BrowserStore(profile: profile)
    defer { for tab in store.tabs { tab.dispose() } }
    let original = try #require(store.selectedID)
    let background = store.addTab(select: false, kind: .history)
    let selected = store.addTab(kind: .settings)
    let window = makeWindow()
    let view = TabBarMouseView(frame: NSRect(x: 0, y: 0, width: 680, height: 32))
    window.contentView?.addSubview(view)
    defer { view.stop(); window.close() }
    view.visibleTabRect = view.bounds
    view.closeTab = { store.closeTab($0) }
    let point = NSPoint(x: 100, y: 16)
    view.tabFrames = [background.id: CGRect(x: 82, y: 4, width: 154, height: 24)]
    #expect(view.handleMouseDown(try mouseEvent(in: window, view: view, point: point)))
    #expect(store.selectedID == selected.id && !store.tabs.contains(where: { $0.id == background.id }))
    view.tabFrames = [selected.id: CGRect(x: 82, y: 4, width: 154, height: 24)]
    #expect(view.handleMouseDown(try mouseEvent(in: window, view: view, point: point)))
    #expect(store.selectedID == original && store.tabs.count == 1)
  }
}

@MainActor
private final class MouseRecordingView: NSView {
  var buttons: [Int] = []
  override func otherMouseDown(with event: NSEvent) { buttons.append(event.buttonNumber) }
  override func otherMouseUp(with event: NSEvent) { buttons.append(event.buttonNumber) }
}

@MainActor
private func makeWindow() -> NSWindow {
  _ = NSApplication.shared
  let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
    styleMask: .borderless, backing: .buffered, defer: false)
  window.isReleasedWhenClosed = false
  return window
}

@MainActor
private func mouseEvent(in window: NSWindow, view: NSView, point: NSPoint,
  type: NSEvent.EventType = .otherMouseDown, button: Int64 = 2,
  modifierFlags: NSEvent.ModifierFlags = []) throws -> NSEvent {
  let event = try #require(NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil),
    modifierFlags: modifierFlags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
    eventNumber: 0, clickCount: 1, pressure: 1))
  let cgEvent = try #require(event.cgEvent)
  cgEvent.setIntegerValueField(.mouseEventButtonNumber, value: button)
  cgEvent.flags = CGEventFlags(rawValue: UInt64(modifierFlags.rawValue))
  return try #require(NSEvent(cgEvent: cgEvent))
}
