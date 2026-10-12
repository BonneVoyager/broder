import AppKit
import Testing

@main
struct TestMain {
  @MainActor static func main() {
    // WebAuthn requires a focused document. AppKit must process application
    // activation events, not just Swift concurrency's command-line run loop.
    let application = NSApplication.shared
    Task { await Testing.__swiftPMEntryPoint() as Never }
    application.run()
  }
}
