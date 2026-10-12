import Foundation

/// Host presentation events. QR contents and transport keys are ephemeral;
/// don't log, persist, or send the QR to a remote image-generation service.
public enum HybridAuthenticationStatus: Sendable {
  case waitingForPhone
  case bluetoothPoweredOff
  case connecting
  case awaitingApproval
}

public struct WebAuthnAccount: Sendable {
  public let credentialID: Data
  public let userHandle: Data?
  public let name: String?
}

/// QR-initiated FIDO hybrid authentication, independent of WebKit and UI.
/// Each instance runs one operation at a time. Cancelling the calling task or
/// calling cancel() stops Bluetooth, closes the tunnel, and discards session keys.
@MainActor
public final class HybridAuthenticator {
  private let connector: any PhoneTunnelConnecting
  private let timeout: Duration
  private var operation: Task<WebAuthnResponse, Error>?
  private var operationID: UUID?
  private var expired = false

  public convenience init(timeout: Duration = .seconds(120)) {
    self.init(connector: PhoneTunnelConnector(), timeout: timeout)
  }

  init(connector: any PhoneTunnelConnecting, timeout: Duration = .seconds(120)) {
    self.connector = connector; self.timeout = timeout
  }

  public func authenticate(_ request: WebAuthnRequest,
    presentQRCode: @escaping @MainActor (String) async throws -> Void,
    onStatus: @escaping @MainActor (HybridAuthenticationStatus) -> Void = { _ in },
    selectAccount: @escaping @MainActor ([WebAuthnAccount]) async throws -> Int = { _ in throw FIDOError.cancelled }
  ) async throws -> WebAuthnResponse {
    guard operation == nil else { throw FIDOError.protocolViolation("Authentication already running") }
    try Task.checkCancellation()
    try request.validate()
    expired = false
    let id = UUID()
    operationID = id
    let task = Task { @MainActor in
      let qr = try HybridQRCode(registration: request.registration)
      // Hosts may suspend here until their QR presentation is visible. No radio
      // or network access occurs before that presentation finishes.
      try await presentQRCode(qr.uri)
      try Task.checkCancellation()
      let connection = try await self.connector.connect(qr: qr, status: onStatus)
      try Task.checkCancellation()
      onStatus(.awaitingApproval)
      let message = try await connection.transact(request.command(info: connection.info))
      var responses = [try request.response(message)]
      if !request.registration {
        let count = message[5]?.number ?? 1
        guard count > 0, count <= 20, message[5] == nil || message[5]?.number != nil else { throw FIDOError.invalidResponse }
        if count > 1 {
          guard message[6]?.boolean != true else { throw FIDOError.invalidResponse }
          for _ in 1..<count {
            responses.append(try request.response(await connection.transact(Data([8]))))
          }
        }
      }
      await connection.shutdown()
      try Task.checkCancellation()
      let index: Int
      if responses.count == 1 { index = 0 }
      else {
        index = try await selectAccount(responses.map {
          WebAuthnAccount(credentialID: $0.credentialID, userHandle: $0.userHandle, name: $0.accountName)
        })
      }
      try Task.checkCancellation()
      guard responses.indices.contains(index) else { throw FIDOError.cancelled }
      return responses[index]
    }
    operation = task
    let timer = Task { @MainActor [weak self] in
      guard let timeout = self?.timeout else { return }
      do { try await Task.sleep(for: timeout) } catch { return }
      guard let self, self.operationID == id else { return }
      self.expired = true
      self.cancel()
    }
    defer { timer.cancel(); connector.cancel(); operation = nil; operationID = nil }
    do {
      return try await withTaskCancellationHandler {
        let response = try await task.value
        try Task.checkCancellation()
        return response
      } onCancel: {
        task.cancel()
        Task { @MainActor in
          if self.operationID == id { self.cancel() }
        }
      }
    } catch {
      if expired { throw FIDOError.timedOut }
      if error is CancellationError { throw FIDOError.cancelled }
      throw error
    }
  }

  public func cancel() { operation?.cancel(); connector.cancel() }
}
