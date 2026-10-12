import AppKit
import WebKit

/// Route responder-chain navigation to this window's currently selected page.
/// WebKit handles swipes over the page; this handles swipes that reach the window.
@MainActor
public final class BrowserWindow: NSWindow {
  public var navigationWebView: (() -> WKWebView?)?
  /// Set while the title-bar mouse view is in this window. Presses it claims
  /// must not fall through to the system title-bar drag.
  weak var tabBarMouse: TabBarMouseView?

  public override func performDrag(with event: NSEvent) {
    if tabBarMouse?.claims(event) == true { return }
    super.performDrag(with: event)
  }

  public override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
    let editor = super.fieldEditor(createFlag, for: object)
    if let field = object as? NSTextField {
      editor?.menu = EditingContextMenu.fieldMenu(secure: field is NSSecureTextField)
    }
    return editor
  }

  @objc public func goBack(_ sender: Any?) { navigationWebView?()?.goBack() }
  @objc public func goForward(_ sender: Any?) { navigationWebView?()?.goForward() }

  public override func sendEvent(_ event: NSEvent) {
    switch event.type {
    case .otherMouseDown, .otherMouseDragged, .otherMouseUp:
      // AppKit numbers the standard Back/Forward buttons 3 and 4. Consume
      // their clicks before WebKit can interpret them as page mouse input,
      // and navigate once on release, matching Chrome's behavior.
      if event.buttonNumber == 3 || event.buttonNumber == 4 {
        if event.type == .otherMouseUp {
          if event.buttonNumber == 3 { goBack(self) }
          else { goForward(self) }
        }
        return
      }
    default: break
    }
    super.sendEvent(event)
  }

  public override func swipe(with event: NSEvent) {
    if event.deltaX > 0 { goBack(self) }
    else if event.deltaX < 0 { goForward(self) }
    else { super.swipe(with: event) }
  }
}
