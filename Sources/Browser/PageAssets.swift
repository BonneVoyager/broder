import AppKit
import ImageIO
import WebKit

/// Disposable session resources. No image bytes or HTTP cache are written to
/// disk; SQLite still owns the tabs and their persisted metadata.
@MainActor
final class PageAssets {
  static let iconCountLimit = 128
  static let iconCostLimit = 2 * 1024 * 1024
  static let previewCountLimit = 12
  static let previewCostLimit = 4 * 1024 * 1024
  static let maximumIconBytes = 256 * 1024
  static let maximumConcurrentRequests = 4
  private let icons = SessionImageCache(countLimit: iconCountLimit, costLimit: iconCostLimit)
  private let previews = SessionImageCache(countLimit: previewCountLimit, costLimit: previewCostLimit)
  private var inFlight: [URL: Task<NSImage?, Never>] = [:] // Live requests only.
  private var capturing: Set<UUID> = []
  private let session: URLSession
  var activeRequestCount: Int { inFlight.count }

  init() {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    configuration.httpShouldSetCookies = false
    configuration.timeoutIntervalForRequest = 10
    configuration.timeoutIntervalForResource = 15
    session = URLSession(configuration: configuration)
  }

  func icon(for url: URL) async -> NSImage? {
    guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
    if let cached = icons.value(for: url.absoluteString) { return cached.image }
    if let task = inFlight[url] { return await task.value }
    while inFlight.count >= Self.maximumConcurrentRequests {
      guard !Task.isCancelled, let task = inFlight.values.first else { return nil }
      _ = await task.value
      // The request's owner removes it before waiting clients resume.
      await Task.yield()
      if let cached = icons.value(for: url.absoluteString) { return cached.image }
      if let task = inFlight[url] { return await task.value }
    }
    guard !Task.isCancelled else { return nil }
    let task = Task { @MainActor [session] in
      do {
        let (bytes, response) = try await session.bytes(from: url)
        defer { bytes.task.cancel() }
        guard let response = response as? HTTPURLResponse, response.statusCode == 200,
          response.expectedContentLength <= Self.maximumIconBytes else { return nil as NSImage? }
        var data = Data()
        for try await byte in bytes {
          guard data.count < Self.maximumIconBytes else { return nil }
          data.append(byte)
        }
        return Self.decodeIcon(data)
      } catch { return nil }
    }
    inFlight[url] = task
    let image = await task.value
    inFlight.removeValue(forKey: url)
    // Cache failures too, so missing icons are not fetched on every tab switch.
    icons.insert(image, for: url.absoluteString, cost: image == nil ? 1 : 32 * 32 * 4,
      lifetime: image == nil ? 60 : nil)
    return image
  }

  func preview(for id: UUID) -> NSImage? { previews.value(for: id.uuidString)?.image }

  private static func decodeIcon(_ data: Data) -> NSImage? {
    if let source = CGImageSourceCreateWithData(data as CFData, nil),
      let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: 32,
        kCGImageSourceShouldCacheImmediately: true,
      ] as CFDictionary) {
      return NSImage(cgImage: bitmap, size: NSSize(width: 16, height: 16))
    }
    // AppKit supports SVG, while ImageIO's thumbnail API does not. Rasterize
    // straight into a tiny context, then discard the vector/source bytes.
    guard String(decoding: data.prefix(4096), as: UTF8.self).contains("<svg"), let vector = NSImage(data: data),
      vector.size.width > 0, vector.size.height > 0,
      let context = CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8,
        bytesPerRow: 128, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    let ratio = min(32 / vector.size.width, 32 / vector.size.height)
    let size = NSSize(width: vector.size.width * ratio, height: vector.size.height * ratio)
    vector.draw(in: NSRect(x: (32 - size.width) / 2, y: (32 - size.height) / 2, width: size.width, height: size.height),
      from: .zero, operation: .copy, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    guard let bitmap = context.makeImage() else { return nil }
    return NSImage(cgImage: bitmap, size: NSSize(width: 16, height: 16))
  }

  func capturePreview(id: UUID, webView: WKWebView) async -> NSImage? {
    guard webView.bounds.width > 0, webView.bounds.height > 0, !webView.isLoading,
      !capturing.contains(id), capturing.count < 2 else { return preview(for: id) }
    capturing.insert(id)
    defer { capturing.remove(id) }
    let configuration = WKSnapshotConfiguration()
    configuration.rect = webView.bounds
    configuration.snapshotWidth = 320
    configuration.afterScreenUpdates = false
    guard let image = try? await webView.takeSnapshot(configuration: configuration),
      let bitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
      webView.navigationDelegate != nil, !Task.isCancelled else { return preview(for: id) }
    // WKSnapshot may return a Retina bitmap: retain only a 320px-wide raster.
    let height = max(1, Int(320 * Double(bitmap.height) / Double(bitmap.width)))
    guard let context = CGContext(data: nil, width: 320, height: min(height, 640), bitsPerComponent: 8,
      bytesPerRow: 320 * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    context.draw(bitmap, in: CGRect(x: 0, y: 0, width: 320, height: min(height, 640)))
    guard let resized = context.makeImage() else { return nil }
    let thumbnail = NSImage(cgImage: resized, size: NSSize(width: 320, height: min(height, 640)))
    previews.insert(thumbnail, for: id.uuidString, cost: 320 * min(height, 640) * 4)
    return thumbnail
  }

  func removePreview(for id: UUID) { previews.remove(id.uuidString) }
}

final class CachedImage {
  let image: NSImage?
  let cost: Int
  let expiresAt: Date?
  init(_ image: NSImage?, cost: Int, expiresAt: Date?) {
    self.image = image; self.cost = cost; self.expiresAt = expiresAt
  }
}

/// NSCache's limits are advisory. Foundation's ordered set tracks recent use so
/// entry and byte budgets are also enforced explicitly, including failed loads.
@MainActor
final class SessionImageCache {
  private let cache = NSCache<NSString, CachedImage>()
  private let recent = NSMutableOrderedSet()
  private let countLimit: Int
  private let costLimit: Int
  private let now: () -> Date
  var count: Int { recent.count }
  var cost: Int {
    recent.array.reduce(0) { total, key in total + (cache.object(forKey: key as! NSString)?.cost ?? 0) }
  }

  init(countLimit: Int, costLimit: Int, now: @escaping () -> Date = Date.init) {
    self.countLimit = countLimit; self.costLimit = costLimit
    self.now = now
    cache.countLimit = countLimit; cache.totalCostLimit = costLimit
  }

  func value(for key: String) -> CachedImage? {
    guard let value = cache.object(forKey: key as NSString) else { recent.remove(key); return nil }
    if let expiry = value.expiresAt, expiry <= now() { remove(key); return nil }
    recent.remove(key); recent.add(key)
    return value
  }

  func insert(_ image: NSImage?, for key: String, cost: Int, lifetime: TimeInterval? = nil) {
    remove(key)
    guard countLimit > 0, cost >= 0, cost <= costLimit else { return }
    while recent.count >= countLimit || self.cost + cost > costLimit {
      guard let oldest = recent.firstObject as? String else { break }
      remove(oldest)
    }
    cache.setObject(CachedImage(image, cost: cost, expiresAt: lifetime.map { now().addingTimeInterval($0) }),
      forKey: key as NSString, cost: cost)
    recent.add(key)
  }

  func remove(_ key: String) { cache.removeObject(forKey: key as NSString); recent.remove(key) }
}
