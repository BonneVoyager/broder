import AppKit
import WebKit

/// One stable native parent per window. Switching a recent tab changes only
/// visibility; eviction removes its view without stopping or reloading it.
@MainActor
public final class TabWebViewContainer: NSView {
  private weak var selectedView: WKWebView?
  public override var isFlipped: Bool { true }

  public func update(tabs: [BrowserTab], selectedID: UUID?) {
    let views = tabs.map(\.webView)
    let selected = tabs.first(where: { $0.id == selectedID })?.webView
    let responder = window?.firstResponder as? NSView
    let moveFocus = selected !== selectedView && (
      responder.map { $0.isDescendant(of: self) } == true || window?.firstResponder === window)
    for view in subviews where !views.contains(where: { $0 === view }) { view.removeFromSuperview() }
    for view in views {
      let hidden = view !== selected
      if hidden && !view.isHidden { view.isHidden = true }
      if view.frame != bounds { view.frame = bounds }
      view.autoresizingMask = [.width, .height]
      if view.superview !== self { addSubview(view) }
      if !hidden && view.isHidden { view.isHidden = false }
    }
    selectedView = selected
    if moveFocus {
      if let selected { window?.makeFirstResponder(selected) }
      else { window?.makeFirstResponder(nil) }
    }
  }

  public override func layout() {
    super.layout()
    for view in subviews where view.frame != bounds { view.frame = bounds }
  }
}
