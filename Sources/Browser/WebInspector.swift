import AppKit
import WebKit

/// WebKit's local inspector has no public presentation API on macOS. Keep
/// checked SPI here, and use its native window without launching Safari.
@MainActor
final class WebInspector {
  private let inspector: NSObject

  static func configure(_ preferences: WKPreferences) -> Bool {
    let selector = NSSelectorFromString("_setDeveloperExtrasEnabled:")
    guard let method = class_getInstanceMethod(type(of: preferences), selector) else { return false }
    typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
    unsafeBitCast(method_getImplementation(method), to: Setter.self)(preferences, selector, true)
    return true
  }

  static func configureWindow(for webView: WKWebView) -> Bool {
    let selector = NSSelectorFromString("_setInspectorAttachmentView:")
    guard webView.responds(to: selector) else { return false }
    let getter = NSSelectorFromString("_inspectorAttachmentView")
    if webView.responds(to: getter), let current = webView.perform(getter)?.takeUnretainedValue() as? NSView,
      current.isHidden, current.frame.isEmpty { return true }
    // A hidden attachment target tells WebKit docking isn't available. Its own
    // floating inspector window preserves the browser's stable tab viewport.
    let attachmentTarget = NSView(frame: .zero)
    attachmentTarget.isHidden = true
    _ = webView.perform(selector, with: attachmentTarget)
    return true
  }

  static func close(for webView: WKWebView) {
    let getter = NSSelectorFromString("_inspector")
    let close = NSSelectorFromString("close")
    guard webView.responds(to: getter), let inspector = webView.perform(getter)?.takeUnretainedValue() as? NSObject,
      inspector.responds(to: close) else { return }
    _ = inspector.perform(close)
  }

  init?(webView: WKWebView) {
    let getter = NSSelectorFromString("_inspector")
    guard Self.configure(webView.configuration.preferences), Self.configureWindow(for: webView),
      webView.responds(to: getter), let candidate = webView.perform(getter)?.takeUnretainedValue() as? NSObject,
      candidate.responds(to: NSSelectorFromString("show")), candidate.responds(to: NSSelectorFromString("close")) else { return nil }
    inspector = candidate
  }

  var isVisible: Bool {
    let selector = NSSelectorFromString("isVisible")
    guard let method = class_getInstanceMethod(type(of: inspector), selector) else { return false }
    typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
    return unsafeBitCast(method_getImplementation(method), to: Getter.self)(inspector, selector)
  }

  var frontend: WKWebView? {
    let selector = NSSelectorFromString("extensionHostWebView")
    guard inspector.responds(to: selector) else { return nil }
    return inspector.perform(selector)?.takeUnretainedValue() as? WKWebView
  }

  func show() { _ = inspector.perform(NSSelectorFromString("show")) }
  func close() { _ = inspector.perform(NSSelectorFromString("close")) }
}
