// caBLE v2: see THIRD_PARTY_NOTICES.md for Chromium reference and license.
import Foundation
import CryptoKit

struct NoiseSymmetricState {
  private var chainingKey: Data
  private(set) var hash: Data
  private var key = Data()
  private var counter: UInt32 = 0

  init() {
    var name = Data("Noise_KNpsk0_P256_AESGCM_SHA256".utf8)
    name.append(Data(count: 32 - name.count))
    chainingKey = name; hash = name
  }
  mutating func mixHash(_ data: Data) { hash = Data(SHA256.hash(data: hash + data)) }
  mutating func mixKey(_ input: Data) {
    let keys = CableCryptography.hkdf(input, salt: chainingKey, count: 64)
    chainingKey = Data(keys.prefix(32)); key = Data(keys.suffix(32)); counter = 0
  }
  mutating func mixKeyAndHash(_ input: Data) {
    let keys = CableCryptography.hkdf(input, salt: chainingKey, count: 96)
    chainingKey = Data(keys.prefix(32)); mixHash(Data(keys[32..<64])); key = Data(keys.suffix(32)); counter = 0
  }
  mutating func encrypt(_ plaintext: Data) throws -> Data {
    guard counter < UInt32.max else { throw FIDOError.protocolViolation("Noise counter exhausted") }
    let ciphertext = try CableCryptography.seal(plaintext, key: key, nonce: CableCryptography.bigEndian(counter) + Data(count: 8), aad: hash)
    counter += 1; mixHash(ciphertext); return ciphertext
  }
  mutating func decrypt(_ ciphertext: Data) throws -> Data {
    guard counter < UInt32.max else { throw FIDOError.protocolViolation("Noise counter exhausted") }
    let plaintext = try CableCryptography.open(ciphertext, key: key, nonce: CableCryptography.bigEndian(counter) + Data(count: 8), aad: hash)
    counter += 1; mixHash(ciphertext); return plaintext
  }
  func trafficKeys() -> (write: Data, read: Data) {
    let keys = CableCryptography.hkdf(Data(), salt: chainingKey, count: 64)
    return (Data(keys.prefix(32)), Data(keys.suffix(32)))
  }
}

