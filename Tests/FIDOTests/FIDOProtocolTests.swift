import CryptoKit
import Foundation
import Testing
@testable import FIDO

private struct HybridVectors {
  let values: [String: String]
  init() throws {
    let url = try #require(Bundle.module.url(forResource: "hybrid-vectors", withExtension: "json", subdirectory: "Fixtures"))
    values = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
  }
  func data(_ name: String) -> Data { Data(hybridHex: values[name]!) }
  func key(_ scalar: UInt8) throws -> P256.KeyAgreement.PrivateKey {
    try P256.KeyAgreement.PrivateKey(rawRepresentation: Data(count: 31) + Data([scalar]))
  }
  func crypter() -> TunnelMessageCipher { TunnelMessageCipher(readKey: data("readKey"), writeKey: data("writeKey")) }
}

extension Data {
  init(hybridHex: String) {
    let chars = Array(hybridHex)
    self.init(stride(from: 0, to: chars.count, by: 2).map { UInt8(String(chars[$0..<$0+2]), radix: 16)! })
  }
}

struct HybridProtocolTests {
  @Test func qrAndBluetoothMatchIndependentVectors() throws {
    let v = try HybridVectors()
    let qr = try HybridQRCode(registration: false, identity: v.key(1), secret: v.data("secret"), date: Date(timeIntervalSince1970: 1_700_000_000))
    #expect(qr.uri == v.values["qr"])
    #expect(qr.advertKey == v.data("advertKey"))
    #expect(qr.tunnelID == v.data("tunnelID"))
    #expect(CableCryptography.derive(qr.secret, salt: v.data("advertPlain"), purpose: 3, count: 32) == v.data("psk"))
    #expect(CableCryptography.decryptAdvert(v.data("advert"), key: qr.advertKey) == v.data("advertPlain"))
    for index in 0..<20 {
      var corrupt = v.data("advert"); corrupt[index] ^= 1
      #expect(CableCryptography.decryptAdvert(corrupt, key: qr.advertKey) == nil)
    }
    #expect(CableCryptography.decryptAdvert(v.data("advert").dropFirst(), key: qr.advertKey) == nil)
    #expect(CableCryptography.decryptAdvert(v.data("advert"), key: Data(repeating: 0, count: 64)) == nil)
    let advert = try HybridAdvertisement(plaintext: v.data("advertPlain"))
    #expect(advert.domain == "cable.auth.com")
    #expect(advert.url(tunnelID: qr.tunnelID).path.hasPrefix("/cable/connect/AABBCC/"))
    #expect(try HybridAdvertisement.domain(0) == "cable.ua5v.com")
    // This domain and the digit sample below are pinned Chromium test vectors.
    #expect(try HybridAdvertisement.domain(266) == "cable.wufkweyy3uaxb.com")
    #expect(throws: (any Error).self) { try HybridAdvertisement.domain(255) }
    #expect(HybridQRCode.digits(Data([0x61, 0x62, 0xff])) == "16736865")
    #expect(HybridQRCode.digits(Data(repeating: 0, count: 8)) == String(repeating: "0", count: 20))
    #expect(HybridQRCode.digits(Data(repeating: 255, count: 7)) == "72057594037927935")
  }

  @Test func noiseAndTrafficMatchIndependentVectorsAndRejectTampering() throws {
    let v = try HybridVectors()
    var handshake = try NoiseHandshake(identity: v.key(1), psk: v.data("psk"), ephemeral: v.key(2))
    #expect(try handshake.initialMessage() == v.data("initial"))
    var crypter = try handshake.finish(v.data("response"))
    #expect(crypter.readKey == v.data("readKey"))
    #expect(crypter.writeKey == v.data("writeKey"))
    #expect(try crypter.decrypt(v.data("encryptedPost")) == v.data("post"))
    #expect(try crypter.encrypt(Data([1]) + v.data("command")) == v.data("encryptedCommand"))
    _ = try crypter.decrypt(v.data("encryptedUpdate"))
    #expect(try crypter.decrypt(v.data("encryptedReply")) == v.data("reply"))
    #expect(try crypter.encrypt(Data([0])) == v.data("encryptedShutdown"))
    #expect(throws: (any Error).self) { try crypter.decrypt(v.data("encryptedReply")) }
    #expect(throws: (any Error).self) { try handshake.finish(v.data("response")) }
    #expect(throws: (any Error).self) { try handshake.initialMessage() }
    for offset in [0, 20, 65, 80] {
      var other = try NoiseHandshake(identity: v.key(1), psk: v.data("psk"), ephemeral: v.key(2))
      _ = try other.initialMessage()
      var response = v.data("response"); response[offset] ^= 1
      #expect(throws: (any Error).self) { try other.finish(response) }
    }
    var wrong = try NoiseHandshake(identity: v.key(1), psk: Data(count: 32), ephemeral: v.key(2))
    _ = try wrong.initialMessage()
    #expect(throws: (any Error).self) { try wrong.finish(v.data("response")) }
    var fresh = v.crypter()
    var tampered = v.data("encryptedPost"); tampered[0] ^= 1
    #expect(throws: (any Error).self) { try fresh.decrypt(tampered) }
    #expect(fresh.readCounter == 0)
    #expect(throws: (any Error).self) { try fresh.decrypt(Data()) }
  }

  @Test func cborRejectsAmbiguousOrUnboundedInput() throws {
    let v = try HybridVectors()
    #expect(try CBORValue.decode(v.data("qrCBOR")).encoded() == v.data("qrCBOR"))
    for input in ["a201010102", "a20101180102", "a1010100", "9f01ff", "63ffffff", "5bffffffffffffffff", "c001"] {
      #expect(throws: (any Error).self) { try CBORValue.decode(Data(hybridHex: input)) }
    }
    #expect(throws: (any Error).self) { try CBORValue.decode(Data(repeating: 0x81, count: 17) + Data([0])) }
    for count in 0..<v.data("qrCBOR").count {
      #expect(throws: (any Error).self) { try CBORValue.decode(v.data("qrCBOR").prefix(count)) }
    }
  }

  @Test @MainActor func modernTransportHandlesUpdatesAndLegacyTransportOmitsMessageTypes() async throws {
    let v = try HybridVectors()
    let socket = HybridReplaySocket([v.data("encryptedPost"), v.data("encryptedUpdate"), v.data("encryptedReply")])
    let connection = HybridTunnelConnection(socket: socket, crypter: v.crypter())
    try await connection.readInfo()
    #expect(connection.revision == 1)
    #expect(connection.info[4]?["uv"] == .bool(true))
    #expect(try await connection.transact(v.data("command")) == CBORValue.decode(Data(v.data("reply").dropFirst(2))))
    await connection.shutdown()
    #expect(socket.sent == [v.data("encryptedCommand"), v.data("encryptedShutdown")])
    #expect(socket.closed)
    let oldSocket = HybridReplaySocket([v.data("legacyPost"), v.data("legacyReply")])
    let old = HybridTunnelConnection(socket: oldSocket, crypter: v.crypter())
    try await old.readInfo()
    #expect(old.revision == 0)
    _ = try await old.transact(v.data("command"))
    await old.shutdown()
    #expect(oldSocket.sent == [v.data("legacyCommand")])
  }

  @Test @MainActor func ctapErrorsAndMalformedUpdatesFailClosed() async throws {
    let v = try HybridVectors()
    for response in [Data([1, 0x2e]), Data([0]), Data([2, 0x01]), Data([3, 0])] {
      var peer = TunnelMessageCipher(readKey: v.data("writeKey"), writeKey: v.data("readKey"))
      let socket = HybridReplaySocket([try peer.encrypt(v.data("post")), try peer.encrypt(response)])
      let connection = HybridTunnelConnection(socket: socket, crypter: v.crypter())
      try await connection.readInfo()
      await #expect(throws: (any Error).self) { try await connection.transact(Data([2])) }
    }
  }

  @Test func requestsAndResponsesBindTheRelyingPartyUserAndCredential() throws {
    let v = try HybridVectors(), info = try CBORValue.decode(v.data("info"))
    var request = WebAuthnRequest(registration: false, rpID: "example.com", origin: "https://example.com", clientDataJSON: Data("client".utf8))
    request.userVerification = "required"; request.credentialIDs = [Data([1, 2, 3])]
    let command = try request.command(info: info)
    #expect(command.first == 2)
    let map = try CBORValue.decode(Data(command.dropFirst()))
    #expect(map[1] == .text("example.com"))
    #expect(map[2] == .bytes(request.clientDataHash))
    #expect(map[5]?["uv"] == .bool(true))
    #expect(throws: (any Error).self) { try request.command(info: .map([:])) }
    var response = hybridAssertion(rp: "example.com")
    #expect(try request.response(.map(response)).credentialID == Data([1, 2, 3]))
    for flags: UInt8 in [0, 1, 0x15, 0x45] {
      var invalid = response
      invalid[.int(2)] = .bytes(Data(SHA256.hash(data: Data("example.com".utf8))) + Data([flags, 0, 0, 0, 0]))
      #expect(throws: (any Error).self) { try request.response(.map(invalid)) }
    }
    #expect(throws: (any Error).self) { try request.response(.map(hybridAssertion(rp: "attacker.example"))) }
    request.credentialIDs = [Data([4])]
    #expect(throws: (any Error).self) { try request.response(.map(response)) }
    request.credentialIDs = []
    response.removeValue(forKey: .int(4))
    #expect(throws: (any Error).self) { try request.response(.map(response)) }
  }

  @Test func registrationStripsUnrequestedAttestationAndValidatesAlgorithm() throws {
    var request = WebAuthnRequest(registration: true, rpID: "example.com", origin: "https://example.com", clientDataJSON: Data([1]))
    let response = hybridRegistration(rp: request.rpID)
    let result = try request.response(.map(response))
    let object = try CBORValue.decode(#require(result.attestationObject))
    #expect(object["fmt"] == .text("none"))
    #expect(object["attStmt"] == .map([:]))
    #expect(object["authData"]?.data?.subdata(in: 37..<53) == Data(count: 16))
    request.algorithms = [-257]
    #expect(throws: (any Error).self) { try request.response(.map(response)) }
  }

  @Test func prfAndCompressedBlobOutputsAreValidated() throws {
    var request = WebAuthnRequest(registration: false, rpID: "example.com", origin: "https://example.com", clientDataJSON: Data([1]))
    request.extensions = [.text("prf"): .map([:]), .text("largeBlob"): .map([.text("read"): .bool(true)])]
    let data = Data("hello world".utf8)
    // Python zlib.compressobj(wbits=-15), independently produced RFC 1951 bytes.
    let compressed = Data(hybridHex: "cb48cdc9c95728cf2fca490100")
    #expect(try LargeBlobCompression.decompress(compressed, size: 11) == data)
    #expect(try LargeBlobCompression.decompress(LargeBlobCompression.compress(data), size: 11) == data)
    #expect(try LargeBlobCompression.decompress(LargeBlobCompression.compress(Data()), size: 0).isEmpty)
    #expect(throws: (any Error).self) { try LargeBlobCompression.decompress(compressed, size: 10) }
    #expect(throws: (any Error).self) { try LargeBlobCompression.decompress(compressed + Data([0]), size: 11) }
    #expect(throws: (any Error).self) { try LargeBlobCompression.decompress(compressed, size: UInt64.max) }
    var response = hybridAssertion(rp: request.rpID)
    response[.int(8)] = .map([
      .text("prf"): .map([.text("results"): .map([.text("first"): .bytes(Data(repeating: 7, count: 32))])]),
      .text("largeBlob"): .map([.text("blob"): .bytes(compressed), .text("originalSize"): .int(11)]),
    ])
    let outputs = try request.response(.map(response)).extensions
    #expect(outputs.prfFirst == Data(repeating: 7, count: 32))
    #expect(outputs.largeBlobData == data)
    response[.int(8)] = .map([.text("prf"): .map([.text("results"): .map([.text("first"): .bytes(Data([7]))])])])
    #expect(throws: (any Error).self) { try request.response(.map(response)) }
  }
}

func hybridAssertion(rp: String) -> [CBORValue: CBORValue] {
  [.int(1): .map([.text("id"): .bytes(Data([1, 2, 3])), .text("type"): .text("public-key")]),
   .int(2): .bytes(Data(SHA256.hash(data: Data(rp.utf8))) + Data([5, 0, 0, 0, 1])),
   .int(3): .bytes(Data([0x30, 6, 2, 1, 1, 2, 1, 1])),
   .int(4): .map([.text("id"): .bytes(Data([7])), .text("name"): .text("Test account")])]
}

func hybridRegistration(rp: String) -> [CBORValue: CBORValue] {
  let publicKey = try! P256.KeyAgreement.PrivateKey(rawRepresentation: Data(count: 31) + Data([1])).publicKey.x963Representation
  let cose = CBORValue.map([.int(1): .int(2), .int(3): .int(-7), .int(-1): .int(1),
    .int(-2): .bytes(Data(publicKey[1..<33])), .int(-3): .bytes(Data(publicKey[33..<65]))]).encoded()
  let authData = Data(SHA256.hash(data: Data(rp.utf8))) + Data([0x45, 0, 0, 0, 1])
    + Data(repeating: 9, count: 16) + Data([0, 3, 1, 2, 3]) + cose
  return [.int(1): .text("packed"), .int(2): .bytes(authData), .int(3): .map([.text("alg"): .int(-7)])]
}

@MainActor
final class HybridReplaySocket: TunnelSocket {
  var received: [Data]
  var sent: [Data] = []
  var closed = false
  init(_ received: [Data]) { self.received = received }
  func send(_ data: Data) async throws { sent.append(data) }
  func receive() async throws -> Data {
    guard !received.isEmpty else { throw FIDOError.protocolViolation("Test fixture exhausted") }
    return received.removeFirst()
  }
  func close() { closed = true }
}
