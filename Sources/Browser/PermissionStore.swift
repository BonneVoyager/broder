import AppKit
import Combine
import WebKit

public enum PermissionKind: String, CaseIterable, Codable, Sendable {
  case location, microphone, camera
  public var title: String { rawValue.capitalized }
  public var symbol: String {
    switch self { case .location: "location"; case .microphone: "mic"; case .camera: "video" }
  }
}

public enum PermissionDecision: String, CaseIterable, Codable, Sendable {
  case ask, allow, block
  public var title: String { rawValue.capitalized }
}

public struct SiteOrigin: Hashable, Sendable {
  public let key: String
  public let isSecure: Bool

  public init(scheme: String, host: String, port: Int = 0) {
    let scheme = scheme.lowercased()
    let host = host.lowercased()
    let renderedHost = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
    let standardPort = port == 0 || (scheme == "http" && port == 80) || (scheme == "https" && port == 443)
    key = "\(scheme)://\(renderedHost)\(standardPort ? "" : ":\(port)")"
    isSecure = !host.isEmpty && (scheme == "https" || (scheme == "http"
      && (host == "localhost" || host.hasSuffix(".localhost") || host == "127.0.0.1" || host == "::1")))
  }

  @MainActor public init(_ origin: WKSecurityOrigin) {
    self.init(scheme: origin.`protocol`, host: origin.host, port: origin.port)
  }
}

@MainActor
public final class PermissionStore: ObservableObject {
  @Published public var errorMessage: String?
  var onChange: ((PermissionKind, String?) -> Void)?
  private let database: BrowserDatabase

  public convenience init(url: URL) throws { try self.init(database: BrowserDatabase(url: url)) }
  public init(database: BrowserDatabase) { self.database = database }

  public var origins: [String] {
    (try? database.query("SELECT origin FROM permission_sites ORDER BY origin") { $0.text(0)! }) ?? []
  }

  public func defaultDecision(for kind: PermissionKind) -> PermissionDecision {
    (try? database.setting("permission.\(kind.rawValue)")).flatMap(PermissionDecision.init(rawValue:)) ?? .ask
  }

  public func decision(for kind: PermissionKind, origin: String) -> PermissionDecision {
    let saved = try? database.query("SELECT decision FROM permission_overrides WHERE origin=? AND kind=?",
      [.text(origin), .text(kind.rawValue)]) { $0.text(0)! }.first
    return saved.flatMap(PermissionDecision.init(rawValue:)) ?? defaultDecision(for: kind)
  }

  public func set(_ decision: PermissionDecision, for kind: PermissionKind, origin: String? = nil) {
    do {
      try database.transaction {
        if let origin {
          try database.execute("INSERT OR IGNORE INTO permission_sites(origin) VALUES (?)", [.text(origin)])
          try database.execute("""
            INSERT INTO permission_overrides(origin, kind, decision) VALUES (?, ?, ?)
            ON CONFLICT(origin, kind) DO UPDATE SET decision=excluded.decision
            """, [.text(origin), .text(kind.rawValue), .text(decision.rawValue)])
        } else { try database.setSetting("permission.\(kind.rawValue)", decision.rawValue) }
      }
      objectWillChange.send()
      onChange?(kind, origin)
    } catch { errorMessage = "Couldn't save permissions: \(error.localizedDescription)" }
  }

  public func remove(origin: String) {
    do {
      try database.execute("DELETE FROM permission_sites WHERE origin=?", [.text(origin)])
      objectWillChange.send()
      for kind in PermissionKind.allCases { onChange?(kind, origin) }
    } catch { errorMessage = error.localizedDescription }
  }

  public func request(_ kinds: [PermissionKind], origin: SiteOrigin, dialogs: BrowserDialogStore) async -> Bool {
    guard origin.isSecure else { return false }
    do {
      try database.execute("INSERT OR IGNORE INTO permission_sites(origin) VALUES (?)", [.text(origin.key)])
      objectWillChange.send()
    } catch { errorMessage = error.localizedDescription; return false }
    let decisions = kinds.map { decision(for: $0, origin: origin.key) }
    if decisions.contains(.block) { return false }
    if decisions.allSatisfy({ $0 == .allow }) { return true }
    let requested = kinds.filter { decision(for: $0, origin: origin.key) == .ask }
    let request = BrowserDialogRequest(title: "Website Permission",
      message: "Allow this website to use your \(requested.map { $0.title.lowercased() }.joined(separator: " and "))? You can change this in Settings.",
      origin: origin.key, symbol: requested.first?.symbol ?? "lock",
      primary: .init("allow", title: "Allow"), secondary: [.init("cancel", title: "Not Now"), .init("block", title: "Block")])
    let response = await dialogs.ask(request)
    if response.action == "allow" || response.action == "block" {
      for kind in requested { set(response.action == "allow" ? .allow : .block, for: kind, origin: origin.key) }
    }
    return response.action == "allow"
  }
}
