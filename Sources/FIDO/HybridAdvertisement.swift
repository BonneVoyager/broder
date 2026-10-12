// caBLE v2: see THIRD_PARTY_NOTICES.md for Chromium reference and license.
import Foundation
import CryptoKit

struct HybridAdvertisement: Equatable {
  let plaintext: Data
  let domain: String
  let routingID: Data

  init(plaintext: Data) throws {
    let bytes = Array(plaintext)
    guard bytes.count == 16, bytes[0] == 0 else { throw FIDOError.protocolViolation("Invalid advert") }
    domain = try Self.domain(UInt16(bytes[14]) | (UInt16(bytes[15]) << 8))
    routingID = Data(bytes[11..<14])
    self.plaintext = plaintext
  }

  static func domain(_ id: UInt16) throws -> String {
    if id == 0 { return "cable.ua5v.com" }
    if id == 1 { return "cable.auth.com" }
    guard id >= 256 else { throw FIDOError.protocolViolation("Unknown assigned tunnel domain") }
    let input = Data("caBLEv2 tunnel server domain".utf8) + Data([UInt8(truncatingIfNeeded: id), UInt8(id >> 8), 0])
    let hash = Data(SHA256.hash(data: input))
    var value = hash.prefix(8).enumerated().reduce(UInt64(0)) { $0 | (UInt64($1.element) << ($1.offset * 8)) }
    let tld = ["com", "org", "net", "info"][Int(value & 3)]
    value >>= 2
    let alphabet = Array("abcdefghijklmnopqrstuvwxyz234567")
    var name = "cable."
    while value != 0 { name.append(alphabet[Int(value & 31)]); value >>= 5 }
    return name + "." + tld
  }

  func url(tunnelID: Data) -> URL {
    func hex(_ bytes: Data) -> String { bytes.map { String(format: "%02X", $0) }.joined() }
    return URL(string: "wss://\(domain)/cable/connect/\(hex(routingID))/\(hex(tunnelID))")!
  }
}

