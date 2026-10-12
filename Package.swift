// swift-tools-version: 6.0
import Foundation
import PackageDescription

// Match kbdcmd's SwiftPM → bundle.sh workflow, including tests that run with
// Command Line Tools alone (which don't provide an XCTest test runner).
let developerDirectory = ProcessInfo.processInfo.environment["DEVELOPER_DIR"]
  ?? "/Applications/Xcode.app/Contents/Developer"
let testingFrameworks = [
  "\(developerDirectory)/Library/Frameworks",
  "\(developerDirectory)/Library/Developer/Frameworks",
  "/Library/Developer/CommandLineTools/Library/Developer/Frameworks",
].first { FileManager.default.fileExists(atPath: "\($0)/Testing.framework") }!

let package = Package(
  name: "broder",
  platforms: [.macOS(.v15)],
  products: [.executable(name: "broder-app", targets: ["App"])],
  targets: [
    .systemLibrary(name: "CSQLite"),
    .target(name: "Browser", dependencies: ["CSQLite"]),
    .executableTarget(name: "App", dependencies: ["Browser"], exclude: ["Resources"]),
    .executableTarget(
      name: "broder-tests", dependencies: ["Browser"], path: "Tests/BrowserTests",
      exclude: ["fixture-server.py"],
      // CLT ships Testing's Foundation overlay binary without its Swift module.
      swiftSettings: [.unsafeFlags(["-F", testingFrameworks, "-Xfrontend", "-disable-cross-import-overlays"])],
      linkerSettings: [.unsafeFlags([
        "-F", testingFrameworks, "-Xlinker", "-rpath", "-Xlinker", testingFrameworks,
      ])]
    ),
  ],
  swiftLanguageModes: [.v6]
)
