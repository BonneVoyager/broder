import Foundation
import zlib

/// CTAP's largeBlob extension uses raw RFC 1951 DEFLATE, with a separately
/// authenticated originalSize. Bound allocation before inflating phone data.
enum LargeBlobCompression {
  static let maximumSize = 1_048_576

  static func decompress(_ data: Data, size: UInt64) throws -> Data {
    guard size <= maximumSize, data.count <= maximumSize else { throw FIDOError.invalidResponse }
    var stream = z_stream()
    guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
      throw FIDOError.invalidResponse
    }
    defer { inflateEnd(&stream) }
    var output = Data(count: Int(size) + 1)
    let status = output.withUnsafeMutableBytes { destination in
      data.withUnsafeBytes { source in
        stream.next_in = UnsafeMutablePointer(mutating: source.bindMemory(to: UInt8.self).baseAddress)
        stream.avail_in = UInt32(data.count)
        stream.next_out = destination.bindMemory(to: UInt8.self).baseAddress
        stream.avail_out = UInt32(destination.count)
        return inflate(&stream, Z_FINISH)
      }
    }
    guard status == Z_STREAM_END, stream.total_out == size, stream.avail_in == 0 else { throw FIDOError.invalidResponse }
    output.removeLast()
    return output
  }

  static func compress(_ data: Data) throws -> Data {
    guard data.count <= maximumSize else { throw FIDOError.unsupported("The passkey storage request is too large.") }
    var stream = z_stream()
    guard deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY,
      ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw FIDOError.invalidResponse }
    defer { deflateEnd(&stream) }
    var output = Data(count: Int(deflateBound(&stream, UInt(data.count))))
    let status = output.withUnsafeMutableBytes { destination in
      data.withUnsafeBytes { source in
        stream.next_in = UnsafeMutablePointer(mutating: source.bindMemory(to: UInt8.self).baseAddress)
        stream.avail_in = UInt32(data.count)
        stream.next_out = destination.bindMemory(to: UInt8.self).baseAddress
        stream.avail_out = UInt32(destination.count)
        return deflate(&stream, Z_FINISH)
      }
    }
    guard status == Z_STREAM_END else { throw FIDOError.invalidResponse }
    output.count = Int(stream.total_out)
    return output
  }
}
