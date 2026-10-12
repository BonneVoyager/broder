import Foundation

@MainActor
final class HybridTunnelConnection {
  private let socket: any TunnelSocket
  private var crypter: TunnelMessageCipher
  private(set) var info: CBORValue = .map([:])
  private(set) var revision = 1

  init(socket: any TunnelSocket, crypter: TunnelMessageCipher) { self.socket = socket; self.crypter = crypter }

  static func connect(socket: any TunnelSocket, qr: HybridQRCode, advert: HybridAdvertisement) async throws -> HybridTunnelConnection {
    let psk = CableCryptography.derive(qr.secret, salt: advert.plaintext, purpose: 3, count: 32)
    var handshake = try NoiseHandshake(identity: qr.identity, psk: psk)
    try await socket.send(handshake.initialMessage())
    let response = try await socket.receive()
    let connection = HybridTunnelConnection(socket: socket, crypter: try handshake.finish(response))
    try await connection.readInfo()
    return connection
  }

  func readInfo() async throws {
    let decrypted = try crypter.decrypt(await socket.receive())
    let (message, consumed) = try CBORValue.decodePrefix(decrypted)
    guard message.dictionary != nil else { throw FIDOError.protocolViolation("Invalid post-handshake map") }
    if consumed != decrypted.count {
      // Revision zero padded the CBOR map in addition to the transport padding.
      let tail = Data(decrypted.dropFirst(consumed)), bytes = Array(tail)
      let oldPadding = bytes.count >= 1 && Int(bytes.last!) + 1 == bytes.count
      let newPadding = bytes.count >= 2 && (Int(bytes[bytes.count - 2]) | Int(bytes.last!) << 8) + 2 == bytes.count
      guard oldPadding || newPadding else { throw FIDOError.protocolViolation("Invalid legacy handshake padding") }
      revision = 0
    }
    if let capabilities = message[3] {
      guard let values = capabilities.values, values.contains(.text("ctap")) else {
        throw FIDOError.unsupported("This phone does not support passkey authentication over this connection.")
      }
    }
    guard let infoData = message[1]?.data else { throw FIDOError.protocolViolation("Missing authenticator information") }
    info = try CBORValue.decode(infoData)
    guard let versions = info[1]?.values, versions.contains(where: { $0.string?.hasPrefix("FIDO_2_") == true }),
      info[3]?.data?.count == 16 else { throw FIDOError.protocolViolation("Invalid authenticator information") }
  }

  func transact(_ command: Data) async throws -> CBORValue {
    let limit = min(info[5]?.number ?? 1024, 1_048_000)
    guard command.count <= limit else { throw FIDOError.unsupported("This passkey request is too large for your phone.") }
    var message = revision >= 1 ? Data([1]) : Data()
    message.append(command)
    try await socket.send(crypter.encrypt(message))
    // Updates contain optional pairing information. We advertise no pairing support,
    // never persist this data, and bound the number of unsolicited messages.
    for _ in 0..<32 {
      try Task.checkCancellation()
      var response = try crypter.decrypt(await socket.receive())
      if revision >= 1 {
        guard let type = response.first else { throw FIDOError.protocolViolation("Empty hybrid frame") }
        response.removeFirst()
        if type == 2 {
          guard try CBORValue.decode(response).dictionary != nil else { throw FIDOError.protocolViolation("Invalid update") }
          continue
        }
        guard type == 1 else { throw FIDOError.protocolViolation("Unexpected hybrid message type") }
      }
      guard let status = response.first else { throw FIDOError.protocolViolation("Missing CTAP status") }
      guard status == 0 else { throw FIDOError.authenticator(status) }
      return try CBORValue.decode(Data(response.dropFirst()))
    }
    throw FIDOError.protocolViolation("Too many unsolicited updates")
  }

  func shutdown() async {
    if revision >= 1, let message = try? crypter.encrypt(Data([0])) { try? await socket.send(message) }
    socket.close()
  }
}
