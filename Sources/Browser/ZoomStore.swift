import Combine
import Foundation

@MainActor
public final class ZoomStore: ObservableObject {
  @Published public var errorMessage: String?
  private let database: BrowserDatabase
  var onChange: ((String?) -> Void)?
  public init(database: BrowserDatabase) { self.database = database }

  public var defaultLevel: Double {
    Self.clamp((try? database.setting("zoom.default")).flatMap(Double.init) ?? 1)
  }
  public var origins: [String] {
    (try? database.query("SELECT origin FROM site_zoom ORDER BY origin") { $0.text(0)! }) ?? []
  }
  public func level(forOrigin origin: String) -> Double {
    let override = try? database.query("SELECT level FROM site_zoom WHERE origin=?", [.text(origin)]) { $0.real(0) }.first
    return override.map(Self.clamp) ?? defaultLevel
  }
  public func level(for url: URL?) -> Double {
    Self.origin(for: url).map(level(forOrigin:)) ?? defaultLevel
  }
  public func setDefaultLevel(_ level: Double) {
    do {
      try database.setSetting("zoom.default", String(Self.clamp(level)))
      objectWillChange.send(); onChange?(nil)
    } catch { errorMessage = error.localizedDescription }
  }
  public func setLevel(_ level: Double, forOrigin origin: String) {
    do {
      try database.execute("INSERT INTO site_zoom(origin, level) VALUES (?, ?) ON CONFLICT(origin) DO UPDATE SET level=excluded.level",
        [.text(origin), .real(Self.clamp(level))])
      objectWillChange.send(); onChange?(origin)
    } catch { errorMessage = error.localizedDescription }
  }
  public func setLevel(_ level: Double, for url: URL?) {
    if let origin = Self.origin(for: url) { setLevel(level, forOrigin: origin) }
  }
  public func remove(origin: String) {
    do {
      try database.execute("DELETE FROM site_zoom WHERE origin=?", [.text(origin)])
      objectWillChange.send(); onChange?(origin)
    } catch { errorMessage = error.localizedDescription }
  }
  nonisolated public static func origin(for url: URL?) -> String? {
    guard let url, let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), let host = url.host else { return nil }
    return SiteOrigin(scheme: scheme, host: host, port: url.port ?? 0).key
  }
  nonisolated private static func clamp(_ value: Double) -> Double { value.isFinite ? (min(max(value, 0.5), 3) * 100).rounded() / 100 : 1 }
}

