// caBLE v2: see THIRD_PARTY_NOTICES.md for Chromium reference and license.
import Foundation
import CryptoKit

struct NoiseHandshake {
  private var noise = NoiseSymmetricState()
  private let identity: P256.KeyAgreement.PrivateKey
  private let ephemeral: P256.KeyAgreement.PrivateKey
  private var started = false
  private var finished = false

  init(identity: P256.KeyAgreement.PrivateKey, psk: Data, ephemeral: P256.KeyAgreement.PrivateKey = .init()) throws {
    guard psk.count == 32 else { throw FIDOError.protocolViolation("Invalid PSK size") }
    self.identity = identity; self.ephemeral = ephemeral
    noise.mixHash(Data([1])); noise.mixHash(identity.publicKey.x963Representation); noise.mixKeyAndHash(psk)
  }

  mutating func initialMessage() throws -> Data {
    guard !started else { throw FIDOError.protocolViolation("Handshake already started") }
    started = true
    let point = ephemeral.publicKey.x963Representation
    noise.mixHash(point); noise.mixKey(point)
    return point + (try noise.encrypt(Data()))
  }

  mutating func finish(_ response: Data) throws -> TunnelMessageCipher {
    guard started, !finished, response.count == 81 else { throw FIDOError.protocolViolation("Invalid handshake response") }
    finished = true
    let point = Data(response.prefix(65))
    let peer = try P256.KeyAgreement.PublicKey(x963Representation: point)
    noise.mixHash(point); noise.mixKey(point)
    noise.mixKey(try ephemeral.sharedSecretFromKeyAgreement(with: peer).withUnsafeBytes { Data($0) })
    noise.mixKey(try identity.sharedSecretFromKeyAgreement(with: peer).withUnsafeBytes { Data($0) })
    guard try noise.decrypt(Data(response.suffix(16))).isEmpty else { throw FIDOError.protocolViolation("Unexpected handshake payload") }
    let keys = noise.trafficKeys()
    return TunnelMessageCipher(readKey: keys.read, writeKey: keys.write)
  }
}

