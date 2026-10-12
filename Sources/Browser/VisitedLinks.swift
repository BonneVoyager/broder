import Foundation
import WebKit

/// WebKit exposes no public visited-link API on macOS. Keep the SPI in one
/// capability-checked bridge instead of exposing history through page scripts.
@MainActor
final class VisitedLinks {
  private let store: NSObject?
  var isSupported: Bool { store != nil }

  init(urls: [URL]) {
    let configuration = WKWebViewConfiguration()
    let getter = NSSelectorFromString("_visitedLinkStore")
    let candidate = configuration.responds(to: getter)
      ? configuration.perform(getter)?.takeUnretainedValue() as? NSObject : nil
    store = candidate.flatMap {
      $0.responds(to: NSSelectorFromString("addVisitedLinkWithURL:"))
        && $0.responds(to: NSSelectorFromString("removeAll")) ? $0 : nil
    }
    for url in urls { add(url) }
  }

  func configure(_ configuration: WKWebViewConfiguration) {
    let setter = NSSelectorFromString("_setVisitedLinkStore:")
    guard let store, configuration.responds(to: setter) else { return }
    _ = configuration.perform(setter, with: store)
  }

  func add(_ url: URL) {
    _ = store?.perform(NSSelectorFromString("addVisitedLinkWithURL:"), with: url as NSURL)
  }

  func replace(with urls: [URL]) {
    _ = store?.perform(NSSelectorFromString("removeAll"))
    for url in urls { add(url) }
  }
}
