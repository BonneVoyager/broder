// caBLE v2: see THIRD_PARTY_NOTICES.md for Chromium reference and license.
import Foundation
import CryptoKit
import CommonCrypto
import Security

enum CableCryptography {
  static func random(_ count: Int) throws -> Data {
    var bytes = Data(count: count)
    let status = bytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, count, $0.baseAddress!) }
    guard status == errSecSuccess else { throw FIDOError.protocolViolation("Random generator failed") }
    return bytes
  }

  static func hkdf(_ input: Data, salt: Data = Data(), info: Data = Data(), count: Int) -> Data {
    HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: input), salt: salt, info: info,
      outputByteCount: count).withUnsafeBytes { Data($0) }
  }

  static func derive(_ secret: Data, salt: Data = Data(), purpose: UInt8, count: Int) -> Data {
    hkdf(secret, salt: salt, info: Data([purpose, 0, 0, 0]), count: count)
  }

  static func seal(_ plaintext: Data, key: Data, nonce: Data, aad: Data = Data()) throws -> Data {
    let box = try AES.GCM.seal(plaintext, using: SymmetricKey(data: key), nonce: AES.GCM.Nonce(data: nonce), authenticating: aad)
    return box.ciphertext + box.tag
  }

  static func open(_ ciphertext: Data, key: Data, nonce: Data, aad: Data = Data()) throws -> Data {
    guard ciphertext.count >= 16 else { throw FIDOError.protocolViolation("Truncated GCM message") }
    let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: nonce), ciphertext: ciphertext.dropLast(16), tag: ciphertext.suffix(16))
    return try AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: aad)
  }

  static func bigEndian(_ value: UInt32) -> Data {
    Data([UInt8(truncatingIfNeeded: value >> 24), UInt8(truncatingIfNeeded: value >> 16),
      UInt8(truncatingIfNeeded: value >> 8), UInt8(truncatingIfNeeded: value)])
  }

  static func equal(_ a: Data, _ b: Data) -> Bool {
    guard a.count == b.count else { return false }
    return zip(a, b).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
  }

  static func decryptAdvert(_ advert: Data, key: Data) -> Data? {
    guard advert.count == 20, key.count == 64 else { return nil }
    let mac = Data(HMAC<SHA256>.authenticationCode(for: advert.prefix(16), using: SymmetricKey(data: key.suffix(32))))
    guard equal(Data(mac.prefix(4)), Data(advert.suffix(4))) else { return nil }
    var plaintext = Data(count: 16), written = 0
    let status = plaintext.withUnsafeMutableBytes { output in
      key.withUnsafeBytes { keyBytes in
        advert.withUnsafeBytes { input in
          CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode),
            keyBytes.baseAddress, 32, nil, input.baseAddress, 16, output.baseAddress, 16, &written)
        }
      }
    }
    guard status == kCCSuccess, written == 16, plaintext.first == 0,
      (try? HybridAdvertisement(plaintext: plaintext)) != nil else { return nil }
    return plaintext
  }
}

