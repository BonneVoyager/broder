import AppKit
import Combine
import WebKit

public enum DownloadStatus: String, Codable, Sendable {
  case downloading, completed, cancelled, failed, interrupted
  public var title: String { rawValue.capitalized }
}

/// Observable projection of a downloads row, plus the live WebKit task.
@MainActor
public final class DownloadItem: ObservableObject, Identifiable {
  public let id: UUID
  public let source: URL?
  public let startedAt: Date
  @Published public fileprivate(set) var name = ""
  @Published public fileprivate(set) var destination: URL?
  @Published public fileprivate(set) var status = DownloadStatus.interrupted
  @Published public fileprivate(set) var fractionCompleted = 0.0
  @Published public fileprivate(set) var receivedBytes: Int64 = 0
  @Published public fileprivate(set) var totalBytes: Int64 = 0
  @Published public fileprivate(set) var errorMessage: String?
  fileprivate var download: WKDownload?
  fileprivate var webView: WKWebView?
  fileprivate var resumeData: Data?
  fileprivate var observation: NSKeyValueObservation?
  public var canRetry: Bool { status != .downloading && status != .completed && (resumeData != nil || source != nil) }

  fileprivate init(row: SQLRow) {
    id = UUID(uuidString: row.text(0)!)!
    source = row.text(1).flatMap(URL.init(string:))
    startedAt = Date(timeIntervalSince1970: row.real(5))
    refresh(row)
  }

  fileprivate func refresh(_ row: SQLRow) {
    destination = row.text(2).flatMap(URL.init(string:))
    name = row.text(3)!
    status = DownloadStatus(rawValue: row.text(4)!) ?? .interrupted
    receivedBytes = row.integer(6)
    totalBytes = row.integer(7)
    fractionCompleted = row.real(8)
    errorMessage = row.text(9)
    resumeData = row.data(10)
  }
}
public enum DownloadDestination {
  public static func uniqueURL(for suggestedName: String, in directory: URL, reserved: Set<URL> = []) -> URL {
    let component = (suggestedName as NSString).lastPathComponent
    let name = component.isEmpty || component == "." || component == ".." ? "Download" : component
    let filename = name as NSString
    let ext = filename.pathExtension
    let stem = filename.deletingPathExtension
    var candidate = directory.appendingPathComponent(name)
    var suffix = 1
    while FileManager.default.fileExists(atPath: candidate.path) || reserved.contains(candidate) {
      candidate = directory.appendingPathComponent("\(stem) (\(suffix))\(ext.isEmpty ? "" : ".\(ext)")")
      suffix += 1
    }
    return candidate
  }
}

@MainActor
public final class DownloadStore: NSObject, ObservableObject, WKDownloadDelegate {
  @Published public private(set) var items: [DownloadItem] = []
  @Published public var errorMessage: String?
  var onStart: (() -> Void)?
  var authenticationDialogs: ((WKWebView?) -> BrowserDialogStore?)?
  private let database: BrowserDatabase
  private var active: [ObjectIdentifier: DownloadItem] = [:]
  private static let columns = "id, source, destination, name, status, started_at, received_bytes, total_bytes, fraction, error, resume_data"
  public var directory: URL {
    (try? database.setting("downloads.directory")).flatMap(URL.init(string:))
      ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
  }
  private lazy var retryWebView: WKWebView = {
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .default()
    let view = WKWebView(frame: .zero, configuration: configuration)
    view.customUserAgent = SafariUserAgent.current
    return view
  }()

  public convenience init(url: URL) throws { try self.init(database: BrowserDatabase(url: url)) }
  public init(database: BrowserDatabase) throws {
    self.database = database
    super.init()
    try database.execute("UPDATE downloads SET status='interrupted' WHERE status='downloading'")
    try reload()
  }

  private func reload() throws {
    let existing = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
    items = try database.query("SELECT \(Self.columns) FROM downloads ORDER BY started_at DESC, rowid DESC") { row in
      let id = UUID(uuidString: row.text(0)!)!
      if let item = existing[id] { item.refresh(row); return item }
      return DownloadItem(row: row)
    }
  }

  @discardableResult
  private func update(_ sql: String, _ values: [SQLValue] = []) -> Bool {
    do { try database.execute(sql, values); try reload(); return true }
    catch { errorMessage = "Couldn't save downloads: \(error.localizedDescription)"; return false }
  }

  public func setDirectory(_ url: URL) {
    do {
      try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
      try database.setSetting("downloads.directory", url.absoluteString)
      objectWillChange.send()
    } catch { errorMessage = error.localizedDescription }
  }

  public func add(_ download: WKDownload, from webView: WKWebView) {
    let id = UUID()
    let source = download.originalRequest?.url
    guard update("INSERT INTO downloads(id, source, name, status, started_at) VALUES (?, ?, ?, 'downloading', ?)",
      [.text(id.uuidString), SQLValue(source?.absoluteString), .text(source?.lastPathComponent ?? "Download"), .real(Date().timeIntervalSince1970)]),
      let item = items.first(where: { $0.id == id }) else { download.cancel(nil); return }
    attach(download, to: item, webView: webView)
    onStart?()
  }

  private func attach(_ download: WKDownload, to item: DownloadItem, webView: WKWebView) {
    guard update("UPDATE downloads SET status='downloading', error=NULL WHERE id=?", [.text(item.id.uuidString)]) else { return }
    item.download = download
    item.webView = webView // Downloads continue when their originating tab closes.
    active[ObjectIdentifier(download)] = item
    download.delegate = self
    item.observation = download.progress.observe(\.fractionCompleted, options: [.initial, .new]) { [weak self, weak item] _, _ in
      Task { @MainActor [weak self, weak item] in
        guard let self, let item, let progress = item.download?.progress else { return }
        self.update("UPDATE downloads SET fraction=?, received_bytes=?, total_bytes=? WHERE id=? AND status='downloading'",
          [.real(progress.fractionCompleted), .integer(progress.completedUnitCount), .integer(progress.totalUnitCount), .text(item.id.uuidString)])
      }
    }
  }

  public func cancel(_ item: DownloadItem) {
    guard let download = item.download, item.status == .downloading,
      update("UPDATE downloads SET status='cancelled' WHERE id=?", [.text(item.id.uuidString)]) else { return }
    download.cancel { [weak self, weak item] data in
      guard let self, let item else { return }
      self.update("UPDATE downloads SET resume_data=? WHERE id=?", [SQLValue(data), .text(item.id.uuidString)])
      self.detach(download, item: item)
    }
  }

  public func retry(_ item: DownloadItem) {
    guard item.canRetry else { return }
    let view = item.webView ?? retryWebView
    guard update("UPDATE downloads SET status='downloading', error=NULL WHERE id=?", [.text(item.id.uuidString)]) else { return }
    if let data = item.resumeData {
      view.resumeDownload(fromResumeData: data) { [weak self] download in self?.attach(download, to: item, webView: view) }
    } else if let url = item.source {
      update("UPDATE downloads SET destination=NULL, fraction=0, received_bytes=0, total_bytes=0 WHERE id=?", [.text(item.id.uuidString)])
      view.startDownload(using: URLRequest(url: url)) { [weak self] download in self?.attach(download, to: item, webView: view) }
    }
  }

  public func remove(_ item: DownloadItem) {
    guard item.status != .downloading else { return }
    update("DELETE FROM downloads WHERE id=?", [.text(item.id.uuidString)])
  }

  public func clearFinished() { update("DELETE FROM downloads WHERE status!='downloading'") }

  public func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
    suggestedFilename: String, completionHandler: @escaping @MainActor @Sendable (URL?) -> Void
  ) {
    guard let item = active[ObjectIdentifier(download)] else { completionHandler(nil); return }
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let destination = DownloadDestination.uniqueURL(for: suggestedFilename, in: directory,
        reserved: Set(items.filter { $0.status == .downloading }.compactMap(\.destination)))
      guard update("UPDATE downloads SET name=?, destination=? WHERE id=?",
        [.text(destination.lastPathComponent), .text(destination.absoluteString), .text(item.id.uuidString)]) else { completionHandler(nil); return }
      completionHandler(destination)
    } catch {
      update("UPDATE downloads SET status='failed', error=? WHERE id=?", [.text(error.localizedDescription), .text(item.id.uuidString)])
      completionHandler(nil)
      detach(download, item: item)
    }
  }

  public func downloadDidFinish(_ download: WKDownload) {
    guard let item = active[ObjectIdentifier(download)] else { return }
    update("UPDATE downloads SET status='completed', fraction=1, received_bytes=? WHERE id=?",
      [.integer(download.progress.completedUnitCount), .text(item.id.uuidString)])
    detach(download, item: item)
  }

  public func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
    guard let item = active[ObjectIdentifier(download)], item.status != .cancelled else { return }
    update("UPDATE downloads SET status='failed', error=?, resume_data=? WHERE id=?",
      [.text(error.localizedDescription), SQLValue(resumeData), .text(item.id.uuidString)])
    detach(download, item: item)
  }

  public func download(_ download: WKDownload, didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping @MainActor @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
  ) {
    BrowserAuthentication.handle(challenge, dialogs: authenticationDialogs?(active[ObjectIdentifier(download)]?.webView),
      completion: completionHandler)
  }

  private func detach(_ download: WKDownload, item: DownloadItem) {
    active.removeValue(forKey: ObjectIdentifier(download))
    item.observation = nil
    item.download = nil
    item.webView = nil
    download.delegate = nil
  }
}
