// caBLE v2: see THIRD_PARTY_NOTICES.md for Chromium reference and license.
import Foundation
import CryptoKit

struct TunnelMessageCipher {
  let readKey: Data
  let writeKey: Data
  private(set) var readCounter: UInt32 = 0
  private(set) var writeCounter: UInt32 = 0

  mutating func encrypt(_ plaintext: Data) throws -> Data {
    guard writeCounter < 1 << 24 else { throw FIDOError.protocolViolation("Traffic counter exhausted") }
    let padding = 31 - plaintext.count % 32
    let padded = plaintext + Data(count: padding) + Data([UInt8(padding)])
    let result = try CableCryptography.seal(padded, key: writeKey, nonce: Data(count: 8) + CableCryptography.bigEndian(writeCounter))
    writeCounter += 1; return result
  }
  mutating func decrypt(_ ciphertext: Data) throws -> Data {
    guard readCounter < 1 << 24, ciphertext.count >= 48, ciphertext.count <= 1_048_576,
      (ciphertext.count - 16) % 32 == 0 else { throw FIDOError.protocolViolation("Invalid encrypted frame") }
    let result = try CableCryptography.open(ciphertext, key: readKey, nonce: Data(count: 8) + CableCryptography.bigEndian(readCounter))
    guard let padding = result.last, Int(padding) + 1 <= result.count else { throw FIDOError.protocolViolation("Invalid frame padding") }
    readCounter += 1
    return Data(result.dropLast(Int(padding) + 1))
  }
}
