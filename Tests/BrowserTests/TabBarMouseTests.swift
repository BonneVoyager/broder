import AppKit
import Testing
@testable import Browser

@Suite(.serialized) @MainActor
struct TabBarMouseTests {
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
  type: NSEvent.EventType = .otherMouseDown, button: Int64 = 2) throws -> NSEvent {
  let event = try #require(NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil),
    modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
    eventNumber: 0, clickCount: 1, pressure: 1))
  let cgEvent = try #require(event.cgEvent)
  cgEvent.setIntegerValueField(.mouseEventButtonNumber, value: button)
  return try #require(NSEvent(cgEvent: cgEvent))
}
