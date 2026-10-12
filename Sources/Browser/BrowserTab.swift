import AppKit
import Combine
import WebKit

@MainActor
public final class BrowserTab: NSObject, ObservableObject, Identifiable, WKNavigationDelegate, WKUIDelegate {
  public let id: UUID
  public let kind: TabKind
  public let dialogs = BrowserDialogStore()
  public private(set) lazy var webView: WKWebView = makeWebView()
  @Published public private(set) var title = "New Tab"
  @Published public private(set) var urlString = ""
  @Published public private(set) var isLoading = false
  @Published public private(set) var progress = 0.0
  @Published public private(set) var canGoBack = false
  @Published public private(set) var canGoForward = false
  @Published public private(set) var errorMessage: String?
  @Published public private(set) var favicon: NSImage?

  var onOpenTab: ((URL?, WKWebViewConfiguration?, Bool) -> BrowserTab?)?
  var onOpenWindow: ((URL) -> Void)?
  var onClose: (() -> Void)?
  var onURLChange: (() -> Void)?
  var onHistoryChange: (() -> Void)?
  var onError: ((Error) -> Void)?
  var onPreviewSize: (() -> NSSize)?
  private let history: HistoryStore
  private let permissions: PermissionStore
  private let downloads: DownloadStore
  private let blocker: AdBlockStore
  private let visitedLinks: VisitedLinks
  private let zoom: ZoomStore
  private let linkHandlers: LinkHandlerStore
  private let pageAssets: PageAssets
  private var faviconTask: Task<Void, Never>?
  private var inspector: WebInspector?
  private let configuration: WKWebViewConfiguration?
  private var geolocation: GeolocationBridge?
  private var linkMenu: LinkMenuBridge?
  private var passkeyCoordinator: BrowserPasskeyCoordinator?
  private var observations: [NSKeyValueObservation] = []
  private var lastVisitID: Int64?
  private var lastRecordedURL: URL?
  private var lastSavedTitle: String?
  private var requestedURL: URL?
  private var navigationSourceURL: URL?
  public var sessionURL: URL? { kind == .web ? requestedURL ?? webView.url : nil }

  init(id: UUID = UUID(), kind: TabKind, title: String? = nil, history: HistoryStore, permissions: PermissionStore,
    downloads: DownloadStore, blocker: AdBlockStore, visitedLinks: VisitedLinks, zoom: ZoomStore,
    linkHandlers: LinkHandlerStore, pageAssets: PageAssets, configuration: WKWebViewConfiguration? = nil
  ) {
    self.id = id
    self.kind = kind
    self.history = history
    self.permissions = permissions
    self.downloads = downloads
    self.blocker = blocker
    self.visitedLinks = visitedLinks
    self.zoom = zoom
    self.linkHandlers = linkHandlers
    self.pageAssets = pageAssets
    self.configuration = configuration
    super.init()
    self.title = title ?? kind.title
    if kind == .web { _ = webView }
  }

  private func makeWebView() -> WKWebView {
    let configuration = configuration ?? WKWebViewConfiguration()
    _ = WebInspector.configure(configuration.preferences)
    configuration.websiteDataStore = .default()
    visitedLinks.configure(configuration)
    let controller = WKUserContentController()
    for script in configuration.userContentController.userScripts { controller.addUserScript(script) }
    configuration.userContentController = controller
    let bridge = GeolocationBridge(permissions: permissions, dialogs: dialogs)
    bridge.install(in: configuration.userContentController)
    geolocation = bridge
    blocker.apply(to: configuration.userContentController)
    let webView = BrowserWebView(frame: .zero, configuration: configuration)
    webView.useWindowBackground()
    _ = WebInspector.configureWindow(for: webView)
    webView.pageZoom = zoom.defaultLevel
    webView.onCommandScrollZoom = { [weak self] level in
      guard let self else { return }
      self.zoom.setLevel(level, for: self.webView.url)
    }
    webView.customUserAgent = SafariUserAgent.current
    webView.isInspectable = true
    webView.allowsBackForwardNavigationGestures = true
    webView.navigationDelegate = self
    webView.uiDelegate = self
    passkeyCoordinator = BrowserPasskeyCoordinator(view: webView, dialogs: dialogs)
    let linkMenu = LinkMenuBridge(
      openTab: { [weak self] url, select in _ = self?.onOpenTab?(url, nil, select) },
      openWindow: { [weak self] url in self?.onOpenWindow?(url) })
    self.linkMenu = linkMenu
    observations = [
      observe(webView, \.title), observe(webView, \.url), observe(webView, \.isLoading),
      observe(webView, \.estimatedProgress), observe(webView, \.canGoBack), observe(webView, \.canGoForward),
    ]
    return webView
  }

  private func observe<Value>(_ webView: WKWebView, _ keyPath: KeyPath<WKWebView, Value>) -> NSKeyValueObservation {
    webView.observe(keyPath, options: [.new]) { [weak self] _, _ in
      Task { @MainActor [weak self] in self?.refreshState() }
    }
  }

  private func refreshState() {
    let newTitle = webView.title.flatMap { $0.isEmpty ? nil : $0 } ?? webView.url?.host ?? "New Tab"
    let newURL = webView.url?.absoluteString ?? ""
    if urlString != newURL, requestedURL == nil || requestedURL == webView.url {
      webView.pageZoom = zoom.level(for: webView.url)
    }
    if urlString != newURL || title != newTitle {
      title = newTitle
      urlString = newURL
      onURLChange?()
    }
    isLoading = webView.isLoading
    progress = webView.estimatedProgress
    canGoBack = webView.canGoBack
    canGoForward = webView.canGoForward
    if webView.url == lastRecordedURL, let visitID = lastVisitID, let pageTitle = webView.title,
      !pageTitle.isEmpty, pageTitle != lastSavedTitle
    {
      do {
        try history.updateTitle(pageTitle, visitID: visitID)
        lastSavedTitle = pageTitle
        onHistoryChange?()
      }
      catch { onError?(error) }
    }
  }

  public func load(_ url: URL) {
    guard kind == .web else { return }
    passkeyCoordinator?.cancel()
    dialogs.cancelAll()
    errorMessage = nil
    isLoading = true
    progress = 0
    requestedURL = url
    webView.pageZoom = zoom.level(for: url)
    urlString = url.absoluteString
    onURLChange?()
    blocker.whenReady { [weak self] in
      guard let self, self.requestedURL == url else { return }
      self.blocker.apply(to: self.webView.configuration.userContentController)
      if url.isFileURL {
        self.webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
      } else {
        self.webView.load(URLRequest(url: url))
      }
    }
  }

  public func reloadOrStop() {
    if isLoading { webView.stopLoading() } else { webView.reload() }
  }

  public func dispose() {
    passkeyCoordinator?.invalidate(); passkeyCoordinator = nil
    dialogs.invalidate()
    if kind == .web {
      if let inspector { inspector.close() }
      else { WebInspector.close(for: webView) }
    }
    inspector = nil
    faviconTask?.cancel()
    pageAssets.removePreview(for: id)
    if kind == .web {
      webView.stopLoading()
      webView.navigationDelegate = nil
      webView.uiDelegate = nil
      webView.configuration.userContentController.removeScriptMessageHandler(forName: "broderLocation")
    }
    observations.removeAll()
    onOpenTab = nil
    onOpenWindow = nil
    onClose = nil
    onURLChange = nil
    onHistoryChange = nil
    onError = nil
    onPreviewSize = nil
  }

  @discardableResult
  public func showWebInspector() -> Bool {
    guard kind == .web else { return false }
    if inspector == nil { inspector = WebInspector(webView: webView) }
    guard let inspector else { return false }
    inspector.show()
    return true
  }

  public var cachedPreview: NSImage? { pageAssets.preview(for: id) }

  public func requestPreview() async -> NSImage? {
    guard kind == .web else { return nil }
    if webView.window == nil, let cachedPreview { return cachedPreview }
    // A background tab may never have been displayed. Give its snapshot a
    // desktop viewport without attaching it to a window or activating the tab.
    if webView.bounds.width == 0 || webView.bounds.height == 0 {
      webView.setFrameSize(onPreviewSize?() ?? NSSize(width: 1024, height: 768))
    }
    return await pageAssets.capturePreview(id: id, webView: webView)
  }

  func cachePreview() {
    guard kind == .web, webView.window != nil else { return }
    Task { @MainActor [weak self] in _ = await self?.requestPreview() }
  }

  private func updateFavicon() {
    faviconTask?.cancel()
    guard let pageURL = webView.url, let origin = ZoomStore.origin(for: pageURL) else { favicon = nil; return }
    faviconTask = Task { @MainActor [weak self] in
      guard let self else { return }
      let iconAddresses: [String] = await withCheckedContinuation { continuation in
        self.webView.evaluateJavaScript("Array.from(document.querySelectorAll('link[rel~=\"icon\"], link[rel=\"apple-touch-icon\"]')).slice(0, 4).map(link => link.href)") { value, _ in
          continuation.resume(returning: value as? [String] ?? [])
        }
      }
      guard !Task.isCancelled, self.webView.url == pageURL else { return }
      let fallback = URL(string: origin + "/favicon.ico")!
      var icon: NSImage?
      var candidates = iconAddresses.compactMap(URL.init(string:))
      if !candidates.contains(fallback) { candidates.append(fallback) }
      for candidate in candidates {
        guard !Task.isCancelled else { return }
        icon = await self.pageAssets.icon(for: candidate)
        if icon != nil { break }
      }
      guard !Task.isCancelled, self.webView.url == pageURL else { return }
      self.favicon = icon
    }
  }

  public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
    passkeyCoordinator?.cancel()
    dialogs.cancelAll()
    faviconTask?.cancel()
    if ZoomStore.origin(for: webView.url) != ZoomStore.origin(for: navigationSourceURL) { favicon = nil }
    navigationSourceURL = requestedURL ?? webView.url
    errorMessage = nil
    lastVisitID = nil
    lastRecordedURL = nil
    lastSavedTitle = nil
    refreshState()
  }

  public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    let source = requestedURL ?? navigationSourceURL
    requestedURL = nil
    webView.pageZoom = zoom.level(for: webView.url)
    refreshState()
    updateFavicon()
    cachePreview()
    guard let url = webView.url else { return }
    do {
      lastVisitID = try history.record(url: url, title: title, aliases: source.map { [$0] } ?? [])
      visitedLinks.add(url)
      if let source { visitedLinks.add(source) }
      navigationSourceURL = nil
      lastRecordedURL = url
      lastSavedTitle = title
      onHistoryChange?()
      onURLChange?()
    } catch { onError?(error) }
  }

  public func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
    webView.pageZoom = zoom.level(for: webView.url)
  }

  public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    showNavigationError(error)
  }

  public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
    showNavigationError(error)
  }

  private func showNavigationError(_ error: Error) {
    let error = error as NSError
    guard error.code != NSURLErrorCancelled else { return }
    errorMessage = error.localizedDescription
    refreshState()
  }

  public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    passkeyCoordinator?.cancel()
    errorMessage = "This page stopped responding. Reload to continue."
    refreshState()
  }

  public func webView(
    _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
  ) {
    guard let url = action.request.url else { decisionHandler(.cancel); return }
    let scheme = url.scheme?.lowercased() ?? ""
    if action.navigationType == .linkActivated,
      action.modifierFlags.contains(.command) || action.buttonNumber == 2,
      action.targetFrame != nil
    {
      if action.modifierFlags.contains([.command, .option]) { onOpenWindow?(url) }
      else { _ = onOpenTab?(url, nil, action.modifierFlags.contains(.shift)) }
      decisionHandler(.cancel)
      return
    }
    if action.shouldPerformDownload { decisionHandler(.download); return }
    if ["file", "about", "data", "blob"].contains(scheme) { decisionHandler(.allow); return }
    let userInitiated = action.navigationType == .linkActivated && !InBrowserNavigation.isRedirect(action)
    // Keep new-tab/new-window links in the browser, including target=_blank.
    let opensNewContext = action.targetFrame == nil || action.modifierFlags.contains(.command) || action.buttonNumber == 2
    Task { @MainActor [weak self] in
      guard let self, self.webView.navigationDelegate != nil else { decisionHandler(.cancel); return }
      let policy = await self.linkHandlers.policy(for: url,
        userInitiated: userInitiated && !opensNewContext && (action.targetFrame?.isMainFrame ?? false),
        window: webView.window, dialogs: self.dialogs)
      decisionHandler(self.webView.navigationDelegate == nil ? .cancel : policy)
      if let message = self.linkHandlers.errorMessage {
        self.onError?(NSError(domain: "Broder.AppLinks", code: 1, userInfo: [NSLocalizedDescriptionKey: message]))
      }
    }
  }

  public func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
    decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void
  ) {
    let disposition = (response.response as? HTTPURLResponse)?
      .value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? ""
    decisionHandler(!response.canShowMIMEType || disposition.hasPrefix("attachment") ? .download : .allow)
  }

  public func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
    downloads.add(download, from: webView)
  }

  public func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
    downloads.add(download, from: webView)
  }

  public func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
    initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
    decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void
  ) {
    let kinds: [PermissionKind]
    switch type {
    case .camera: kinds = [.camera]
    case .microphone: kinds = [.microphone]
    case .cameraAndMicrophone: kinds = [.camera, .microphone]
    @unknown default: decisionHandler(.deny); return
    }
    Task { @MainActor in
      decisionHandler(await permissions.request(kinds, origin: SiteOrigin(origin), dialogs: dialogs) ? .grant : .deny)
    }
  }

  public func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping @MainActor @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
    BrowserAuthentication.handle(challenge, dialogs: dialogs, completion: completionHandler)
  }

  @objc(_webView:getContextMenuFromProposedMenu:forElement:userInfo:completionHandler:)
  func webView(_ webView: WKWebView, getContextMenuFromProposedMenu menu: NSMenu,
    forElement element: NSObject, userInfo: NSSecureCoding?, completionHandler: @escaping (NSMenu?) -> Void) {
    if let url = LinkMenuBridge.linkURL(in: element),
      ["http", "https", "file"].contains(url.scheme?.lowercased() ?? ""), let linkMenu {
      completionHandler(linkMenu.makeMenu(for: url, proposed: menu))
    } else {
      completionHandler(EditingContextMenu.pageMenu(menu, for: webView))
    }
  }

  @objc(_webView:runBeforeUnloadConfirmPanelWithMessage:initiatedByFrame:completionHandler:)
  func webView(_ webView: WKWebView, runBeforeUnloadConfirmPanelWithMessage message: String,
    initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
    dialogs.present(.init(title: "Leave Website?", message: "Changes you made on this page may not be saved.",
      origin: dialogOrigin(frame), symbol: "arrow.right.square", primary: .init("leave", title: "Leave"),
      secondary: [.init("cancel", title: "Stay")])) { completionHandler($0.action == "leave") }
  }

  public func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
    initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable ([URL]?) -> Void
  ) {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = parameters.allowsMultipleSelection
    panel.canChooseDirectories = parameters.allowsDirectories
    completionHandler(panel.runModal() == .OK ? panel.urls : nil)
  }

  public func webView(
    _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
    for action: WKNavigationAction, windowFeatures: WKWindowFeatures
  ) -> WKWebView? {
    // WebKit loads the request in the returned view; don't load it a second time.
    onOpenTab?(nil, configuration, action.modifierFlags.contains(.shift)
      || !action.modifierFlags.contains(.command))?.webView
  }

  public func webViewDidClose(_ webView: WKWebView) { onClose?() }

  public func webView(
    _ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
    initiatedByFrame frame: WKFrameInfo
  ) async {
    _ = await dialogs.ask(BrowserDialogRequest(title: "Website Alert", message: message,
      origin: dialogOrigin(frame), cancelAction: "accept"))
  }

  public func webView(
    _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
    initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable (Bool) -> Void
  ) {
    dialogs.present(BrowserDialogRequest(title: "Website Confirmation", message: message,
      origin: dialogOrigin(frame), secondary: [.init("cancel", title: "Cancel")])) {
        completionHandler($0.action == "accept")
      }
  }

  public func webView(
    _ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
    defaultText: String?, initiatedByFrame frame: WKFrameInfo,
    completionHandler: @escaping @MainActor @Sendable (String?) -> Void
  ) {
    dialogs.present(BrowserDialogRequest(title: "Website Prompt", message: prompt,
      origin: dialogOrigin(frame), fields: [.init("text", label: "Response", value: defaultText ?? "")],
      secondary: [.init("cancel", title: "Cancel")])) {
        completionHandler($0.action == "accept" ? $0.values["text"] ?? "" : nil)
      }
  }

  private func dialogOrigin(_ frame: WKFrameInfo) -> String {
    let origin = frame.securityOrigin
    if !origin.host.isEmpty { return SiteOrigin(origin).key }
    return frame.request.url?.isFileURL == true ? "Local file" : "Website"
  }
}
