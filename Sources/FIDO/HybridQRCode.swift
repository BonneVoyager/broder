// caBLE v2: see THIRD_PARTY_NOTICES.md for Chromium reference and license.
import Foundation
import CryptoKit

struct HybridQRCode {
  let identity: P256.KeyAgreement.PrivateKey
  let secret: Data
  let uri: String
  var advertKey: Data { CableCryptography.derive(secret, purpose: 1, count: 64) }
  var tunnelID: Data { CableCryptography.derive(secret, purpose: 2, count: 16) }

  init(registration: Bool, identity: P256.KeyAgreement.PrivateKey = .init(), secret: Data? = nil,
    date: Date = Date()) throws {
    self.identity = identity
    self.secret = try secret ?? CableCryptography.random(16)
    guard self.secret.count == 16 else { throw FIDOError.protocolViolation("Wrong QR secret size") }
    let bytes = CBORValue.map([
      .int(0): .bytes(identity.publicKey.compressedRepresentation), .int(1): .bytes(self.secret),
      .int(2): .int(2), .int(3): .unsigned(UInt64(max(0, date.timeIntervalSince1970))),
      // A QR scan is required for each request. Do not solicit or persist pairing secrets.
      .int(4): .bool(false), .int(5): .text(registration ? "mc" : "ga"),
    ]).encoded()
    uri = "FIDO:/" + Self.digits(bytes)
  }

  static func digits(_ data: Data) -> String {
    let bytes = Array(data), widths = [0, 3, 5, 8, 10, 13, 15, 17]
    return stride(from: 0, to: bytes.count, by: 7).map { offset in
      let chunk = bytes[offset..<min(offset + 7, bytes.count)]
      let value = chunk.enumerated().reduce(UInt64(0)) { $0 | (UInt64($1.element) << ($1.offset * 8)) }
      let decimal = String(value)
      return String(repeating: "0", count: widths[chunk.count] - decimal.count) + decimal
    }.joined()
  }
}

