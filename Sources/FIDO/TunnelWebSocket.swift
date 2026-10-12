// QR-initiated caBLE v2, following Chromium's fido_tunnel_device.cc.
import Foundation

@MainActor
protocol TunnelSocket: AnyObject {
  func send(_ data: Data) async throws
  func receive() async throws -> Data
  func close()
}

/// Ephemeral sessions exclude cookies and credentials. TLS uses normal system trust.
@MainActor
final class TunnelWebSocket: NSObject, TunnelSocket, @preconcurrency URLSessionWebSocketDelegate {
  private var session: URLSession!
  private var socket: URLSessionWebSocketTask!
  private var opening: CheckedContinuation<Void, Error>?
  private var failure: Error?
  private var opened = false
  private var closed = false

  init(url: URL) {
    super.init()
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpCookieStorage = nil
    configuration.httpShouldSetCookies = false
    configuration.urlCredentialStorage = nil
    configuration.timeoutIntervalForRequest = 30
    configuration.timeoutIntervalForResource = 180
    configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    session = URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
    var request = URLRequest(url: url)
    request.setValue("wss://\(url.host!)", forHTTPHeaderField: "Origin")
    request.setValue("fido.cable", forHTTPHeaderField: "Sec-WebSocket-Protocol")
    socket = session.webSocketTask(with: request)
    socket.maximumMessageSize = 1_048_576
  }

  func connect() async throws {
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
        guard !Task.isCancelled, !closed else { continuation.resume(throwing: FIDOError.cancelled); return }
        opening = continuation; socket.resume()
      }
    } onCancel: { Task { @MainActor in self.close() } }
  }

  func send(_ data: Data) async throws {
    guard opened, !closed else { throw failure ?? FIDOError.cancelled }
    try Task.checkCancellation()
    try await socket.send(.data(data))
  }

  func receive() async throws -> Data {
    guard opened, !closed else { throw failure ?? FIDOError.cancelled }
    try Task.checkCancellation()
    switch try await socket.receive() {
    case .data(let data): return data
    case .string: throw FIDOError.protocolViolation("Unexpected text WebSocket frame")
    @unknown default: throw FIDOError.protocolViolation("Unknown WebSocket frame")
    }
  }

  func close() {
    guard !closed else { return }
    closed = true
    let pending = opening; opening = nil
    pending?.resume(throwing: failure ?? FIDOError.cancelled)
    socket.cancel(with: .goingAway, reason: nil)
    session.invalidateAndCancel()
  }

  func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
    guard !closed else { return }
    guard `protocol` == "fido.cable" else {
      failure = FIDOError.protocolViolation("Tunnel did not negotiate fido.cable"); close(); return
    }
    opened = true
    let pending = opening; opening = nil; pending?.resume()
  }
  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    failure = error ?? FIDOError.protocolViolation("Tunnel closed"); close()
  }
  func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
    didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
    failure = FIDOError.protocolViolation("Tunnel closed"); close()
  }
  func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
    completionHandler(nil)
  }
}

