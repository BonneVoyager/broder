import Foundation

/// The bounded, definite-length subset used by CTAP. Reject ambiguous maps and trailing bytes.
indirect enum CBORValue: Hashable, Sendable {
  case unsigned(UInt64), negative(UInt64), bytes(Data), text(String), array([CBORValue])
  case map([CBORValue: CBORValue]), bool(Bool), null

  static func int(_ value: Int) -> Self { value >= 0 ? .unsigned(UInt64(value)) : .negative(UInt64(-(value + 1))) }
  subscript(_ key: Int) -> Self? { self[.int(key)] }
  subscript(_ key: String) -> Self? { self[.text(key)] }
  subscript(_ key: Self) -> Self? { if case .map(let map) = self { return map[key] }; return nil }
  var data: Data? { if case .bytes(let data) = self { return data }; return nil }
  var string: String? { if case .text(let string) = self { return string }; return nil }
  var values: [Self]? { if case .array(let values) = self { return values }; return nil }
  var dictionary: [Self: Self]? { if case .map(let values) = self { return values }; return nil }
  var boolean: Bool? { if case .bool(let value) = self { return value }; return nil }
  var number: UInt64? { if case .unsigned(let value) = self { return value }; return nil }

  func encoded() -> Data {
    func head(_ major: UInt8, _ value: UInt64) -> Data {
      let prefix = major << 5
      if value < 24 { return Data([prefix | UInt8(value)]) }
      let width = value <= 0xff ? 1 : value <= 0xffff ? 2 : value <= 0xffff_ffff ? 4 : 8
      var bytes = Data([prefix | (width == 1 ? 24 : width == 2 ? 25 : width == 4 ? 26 : 27)])
      for shift in (0..<width).reversed() { bytes.append(UInt8(truncatingIfNeeded: value >> (shift * 8))) }
      return bytes
    }
    switch self {
    case .unsigned(let value): return head(0, value)
    case .negative(let value): return head(1, value)
    case .bytes(let data): return head(2, UInt64(data.count)) + data
    case .text(let text): let data = Data(text.utf8); return head(3, UInt64(data.count)) + data
    case .array(let values): return values.reduce(into: head(4, UInt64(values.count))) { $0.append($1.encoded()) }
    case .map(let values):
      let entries = values.map { ($0.key.encoded(), $0.value) }.sorted {
        $0.0.count == $1.0.count ? $0.0.lexicographicallyPrecedes($1.0) : $0.0.count < $1.0.count
      }
      return entries.reduce(into: head(5, UInt64(values.count))) { $0.append($1.0); $0.append($1.1.encoded()) }
    case .bool(let value): return Data([value ? 0xf5 : 0xf4])
    case .null: return Data([0xf6])
    }
  }

  static func decode(_ data: Data) throws -> Self {
    let (value, consumed) = try decodePrefix(data)
    guard consumed == data.count else { throw FIDOError.protocolViolation("Trailing CBOR data") }
    return value
  }

  static func decodePrefix(_ data: Data) throws -> (Self, Int) {
    guard data.count <= 1_048_576 else { throw FIDOError.protocolViolation("CBOR message too large") }
    var reader = Reader(bytes: Array(data))
    return (try reader.value(depth: 0), reader.offset)
  }

  private struct Reader {
    let bytes: [UInt8]
    var offset = 0
    mutating func take(_ count: Int) throws -> ArraySlice<UInt8> {
      guard count >= 0, count <= bytes.count - offset else { throw FIDOError.protocolViolation("Truncated CBOR") }
      defer { offset += count }
      return bytes[offset..<offset + count]
    }
    mutating func value(depth: Int) throws -> CBORValue {
      guard depth < 16 else { throw FIDOError.protocolViolation("CBOR nesting too deep") }
      let byte = try take(1).first!
      let major = byte >> 5, additional = byte & 31
      if major == 7 {
        switch additional {
        case 20: return .bool(false)
        case 21: return .bool(true)
        case 22: return .null
        default: throw FIDOError.protocolViolation("Unsupported CBOR simple value")
        }
      }
      let number: UInt64
      switch additional {
      case 0..<24: number = UInt64(additional)
      case 24...27:
        number = try take(1 << Int(additional - 24)).reduce(0) { ($0 << 8) | UInt64($1) }
      default: throw FIDOError.protocolViolation("Indefinite CBOR is not supported")
      }
      if major == 0 { return .unsigned(number) }
      if major == 1 { return .negative(number) }
      guard number <= UInt64(bytes.count) else { throw FIDOError.protocolViolation("Invalid CBOR length") }
      let count = Int(number)
      switch major {
      case 2: return .bytes(Data(try take(count)))
      case 3:
        guard let string = String(bytes: try take(count), encoding: .utf8) else { throw FIDOError.protocolViolation("Invalid UTF-8") }
        return .text(string)
      case 4:
        guard count <= 4096 else { throw FIDOError.protocolViolation("Too many CBOR items") }
        return .array(try (0..<count).map { _ in try value(depth: depth + 1) })
      case 5:
        guard count <= 1024 else { throw FIDOError.protocolViolation("Too many CBOR entries") }
        var entries: [CBORValue: CBORValue] = [:]
        for _ in 0..<count {
          let key = try value(depth: depth + 1)
          guard entries[key] == nil else { throw FIDOError.protocolViolation("Duplicate CBOR key") }
          entries[key] = try value(depth: depth + 1)
        }
        return .map(entries)
      default: throw FIDOError.protocolViolation("Unsupported CBOR type")
      }
    }
  }
}

