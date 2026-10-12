import Foundation
import Testing
@testable import FIDO

@MainActor
struct HybridAuthenticatorTests {
  private var assertion: WebAuthnRequest {
    WebAuthnRequest(registration: false, rpID: "example.com", origin: "https://example.com", clientDataJSON: Data("client data".utf8))
  }

  @Test func standaloneAPIEnumeratesAccountsAndShutsDownBeforeSelection() async throws {
    var first = hybridAssertion(rp: "example.com")
    first[.int(5)] = .int(2)
    var second = hybridAssertion(rp: "example.com")
    second[.int(1)] = .map([.text("id"): .bytes(Data([4, 5, 6])), .text("type"): .text("public-key")])
    second[.int(4)] = .map([.text("id"): .bytes(Data([8])), .text("name"): .text("Second account")])
    let connector = ScriptedPhoneConnector([.map(first), .map(second)])
    let authenticator = HybridAuthenticator(connector: connector)
    var showedQR = false
    let response = try await authenticator.authenticate(assertion, presentQRCode: { code in
      #expect(code.hasPrefix("FIDO:/"))
      #expect(connector.connections == 0)
      showedQR = true
    }, selectAccount: { accounts in
      #expect(connector.socket?.closed == true)
      #expect(accounts.count == 2)
      #expect(accounts[1].name == "Second account")
      return 1
    })
    #expect(showedQR)
    #expect(response.credentialID == Data([4, 5, 6]))
    #expect(response.userHandle == Data([8]))
    var peer = connector.peerCipher()
    let sent = try #require(connector.socket?.sent)
    let command = try peer.decrypt(sent[0])
    #expect(command.prefix(2) == Data([1, 2]))
    #expect(try peer.decrypt(sent[1]) == Data([1, 8]))
    #expect(try peer.decrypt(sent[2]) == Data([0]))
  }

  @Test func registrationUsesTheSameIndependentAPI() async throws {
    var request = assertion
    request.registration = true; request.userID = Data([7]); request.userName = "tester"
    let connector = ScriptedPhoneConnector([.map(hybridRegistration(rp: request.rpID))])
    let response = try await HybridAuthenticator(connector: connector).authenticate(request, presentQRCode: { _ in })
    #expect(response.attestationObject != nil)
    #expect(response.signature == nil)
    var peer = connector.peerCipher()
    let command = try peer.decrypt(#require(connector.socket?.sent.first))
    #expect(command.prefix(2) == Data([1, 1]))
    let map = try CBORValue.decode(Data(command.dropFirst(2)))
    #expect(map[3]?["id"] == .bytes(Data([7])))
    #expect(map[7]?["rk"] == .bool(true))
  }

  @Test func cancellationDuringQRCodePresentationNeverStartsBluetooth() async throws {
    let connector = ScriptedPhoneConnector([])
    let authenticator = HybridAuthenticator(connector: connector)
    var showing = false
    let operation = Task {
      try await authenticator.authenticate(assertion, presentQRCode: { _ in
        showing = true
        try await Task.sleep(for: .seconds(30))
      })
    }
    try await waitFor { showing }
    operation.cancel()
    await #expect(throws: FIDOError.cancelled) { try await operation.value }
    #expect(connector.connections == 0)
  }

  @Test func timeoutClosesAnInFlightConnectionAndInstanceCanBeReused() async throws {
    let connector = WaitingPhoneConnector()
    let authenticator = HybridAuthenticator(connector: connector, timeout: .milliseconds(40))
    await #expect(throws: FIDOError.timedOut) {
      try await authenticator.authenticate(assertion, presentQRCode: { _ in })
    }
    #expect(connector.pending == nil)
    let operation = Task { try await authenticator.authenticate(assertion, presentQRCode: { _ in }) }
    try await waitFor { connector.pending != nil }
    authenticator.cancel()
    await #expect(throws: FIDOError.cancelled) { try await operation.value }
    #expect(connector.pending == nil)
  }

  @Test func overlappingRequestsAndOutOfRangeSelectionAreRejected() async throws {
    let connector = WaitingPhoneConnector()
    let authenticator = HybridAuthenticator(connector: connector)
    let first = Task { try await authenticator.authenticate(assertion, presentQRCode: { _ in }) }
    try await waitFor { connector.pending != nil }
    await #expect(throws: (any Error).self) { try await authenticator.authenticate(assertion, presentQRCode: { _ in }) }
    authenticator.cancel()
    await #expect(throws: FIDOError.cancelled) { try await first.value }
    var response = hybridAssertion(rp: assertion.rpID)
    response[.int(5)] = .int(2)
    let accounts = ScriptedPhoneConnector([.map(response), .map(hybridAssertion(rp: assertion.rpID))])
    await #expect(throws: FIDOError.cancelled) {
      try await HybridAuthenticator(connector: accounts).authenticate(assertion, presentQRCode: { _ in }, selectAccount: { _ in 2 })
    }
    #expect(accounts.socket?.closed == true)
  }

  private func waitFor(_ condition: () -> Bool) async throws {
    for _ in 0..<200 {
      if condition() { return }
      try await Task.sleep(for: .milliseconds(2))
    }
    throw FIDOError.timedOut
  }
}

@MainActor
private final class ScriptedPhoneConnector: PhoneTunnelConnecting {
  let responses: [CBORValue]
  var socket: HybridReplaySocket?
  var connections = 0
  private let toPhone = Data(repeating: 1, count: 32)
  private let toDesktop = Data(repeating: 2, count: 32)
  init(_ responses: [CBORValue]) { self.responses = responses }
  func peerCipher() -> TunnelMessageCipher { TunnelMessageCipher(readKey: toPhone, writeKey: toDesktop) }
  func connect(qr: HybridQRCode, status: @escaping (HybridAuthenticationStatus) -> Void) async throws -> HybridTunnelConnection {
    connections += 1
    status(.connecting)
    let info = CBORValue.map([.int(1): .array([.text("FIDO_2_1")]), .int(3): .bytes(Data(count: 16)),
      .int(4): .map([.text("uv"): .bool(true), .text("rk"): .bool(true)]), .int(5): .int(4096)])
    var peer = peerCipher()
    var messages = [try peer.encrypt(CBORValue.map([.int(1): .bytes(info.encoded())]).encoded())]
    for response in responses { messages.append(try peer.encrypt(Data([1, 0]) + response.encoded())) }
    let socket = HybridReplaySocket(messages); self.socket = socket
    let connection = HybridTunnelConnection(socket: socket, crypter: TunnelMessageCipher(readKey: toDesktop, writeKey: toPhone))
    try await connection.readInfo()
    return connection
  }
  func cancel() { socket?.close() }
}

@MainActor
private final class WaitingPhoneConnector: PhoneTunnelConnecting {
  var pending: CheckedContinuation<HybridTunnelConnection, Error>?
  func connect(qr: HybridQRCode, status: @escaping (HybridAuthenticationStatus) -> Void) async throws -> HybridTunnelConnection {
    try await withCheckedThrowingContinuation { pending = $0 }
  }
  func cancel() {
    let continuation = pending; pending = nil
    continuation?.resume(throwing: FIDOError.cancelled)
  }
}
