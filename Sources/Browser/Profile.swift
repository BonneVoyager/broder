import Foundation

public struct Profile: Sendable {
  public let directory: URL
  public var databaseURL: URL { directory.appendingPathComponent("Broder.sqlite") }

  public init(directory: URL? = nil) throws {
    self.directory = try directory ?? FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask,
      appropriateFor: nil, create: true
    ).appendingPathComponent("Broder", isDirectory: true)
    try FileManager.default.createDirectory(
      at: self.directory, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700]
    )
  }
}

public enum TabKind: String, Codable, Sendable {
  case web, history, downloads, settings
  public var title: String {
    switch self {
    case .web: "New Tab"
    case .history: "History"
    case .downloads: "Downloads"
    case .settings: "Settings"
    }
  }
}

