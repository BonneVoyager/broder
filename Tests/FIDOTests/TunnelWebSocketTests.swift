import Foundation
import Testing
@testable import FIDO

@MainActor
struct TunnelWebSocketTests {
  @Test func realWebSocketNegotiatesSubprotocolAndReassemblesBinaryFrames() async throws {
    let server = try WebSocketFixture()
    defer { server.stop() }
    let socket = TunnelWebSocket(url: server.url("echo"))
    defer { socket.close() }
    try await socket.connect()
    let data = Data([1, 2, 3, 4, 5])
    try await socket.send(data)
    #expect(try await socket.receive() == data)
    socket.close()
    socket.close()
    await #expect(throws: (any Error).self) { try await socket.send(data) }
  }

  @Test func textFramesMissingSubprotocolAndRedirectsAreRejected() async throws {
    let server = try WebSocketFixture()
    defer { server.stop() }
    for path in ["text", "missing-protocol", "redirect"] {
      let socket = TunnelWebSocket(url: server.url(path))
      defer { socket.close() }
      await #expect(throws: (any Error).self) {
        try await socket.connect()
        _ = try await socket.receive()
      }
    }
  }
}

private final class WebSocketFixture {
  private let process = Process()
  private let port: Int
  init() throws {
    process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    process.arguments = [try #require(Bundle.module.url(forResource: "websocket-fixture", withExtension: "py", subdirectory: "Fixtures")).path]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try process.run()
    var line = Data()
    while let byte = try pipe.fileHandleForReading.read(upToCount: 1), !byte.isEmpty {
      if byte.first == 10 { break }; line.append(byte)
    }
    port = try #require(Int(String(decoding: line, as: UTF8.self)))
  }
  func url(_ path: String) -> URL { URL(string: "ws://127.0.0.1:\(port)/\(path)")! }
  func stop() { if process.isRunning { process.terminate() } }
  deinit { stop() }
}
