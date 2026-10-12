import AppKit
import WebKit

@MainActor
final class BrowserWebView: WKWebView {
  var onCommandScrollZoom: ((Double) -> Void)?

  /// The web view otherwise paints white until the page's own background arrives.
  func useWindowBackground() {
    underPageBackgroundColor = .windowBackgroundColor
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    useWindowBackground()
  }

  override func scrollWheel(with event: NSEvent) {
    guard event.modifierFlags.contains(.command), event.scrollingDeltaY != 0,
      let onCommandScrollZoom else { super.scrollWheel(with: event); return }
    let factor = event.hasPreciseScrollingDeltas ? exp(event.scrollingDeltaY * 0.003)
      : (event.scrollingDeltaY > 0 ? 1.1 : 1 / 1.1)
    onCommandScrollZoom((pageZoom * factor * 100).rounded() / 100)
  }
}
