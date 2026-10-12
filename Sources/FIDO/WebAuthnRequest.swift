import CryptoKit
import Foundation

/// A validated WebAuthn request. The host must authorize the RP ID and origin
/// before calling the authenticator (a browser delegates those checks to WebKit).
public struct WebAuthnRequest: Sendable {
  public var registration: Bool
  public var rpID: String
  public var origin: String
  public var clientDataJSON: Data
  public var userVerification = "preferred"
  public var residentKey = "preferred"
  public var credentialIDs: [Data] = []
  public var userID = Data()
  public var userName = ""
  public var displayName = ""
  public var algorithms: [Int] = [-7]
  public var attestation = "none"
  var extensions: [CBORValue: CBORValue] = [:]

  public init(registration: Bool, rpID: String, origin: String, clientDataJSON: Data) {
    self.registration = registration; self.rpID = rpID
    self.origin = origin; self.clientDataJSON = clientDataJSON
  }

  /// CTAP hybrid extension inputs. PRF salts must already have the WebAuthn
  /// domain-separation hash applied; native WebKit's cborForHybrid does this.
  public mutating func setExtensions(encodedCBOR: Data) throws {
    guard let values = try CBORValue.decode(encodedCBOR).dictionary else { throw FIDOError.invalidResponse }
    extensions = values
    if let write = values[.text("largeBlob")]?["write"]?.data,
      values[.text("largeBlob")]?["originalSize"] == nil {
      extensions[.text("largeBlob")] = .map([.text("write"): .bytes(try LargeBlobCompression.compress(write)),
        .text("originalSize"): .unsigned(UInt64(write.count))])
    }
  }

  var clientDataHash: Data { Data(SHA256.hash(data: clientDataJSON)) }

  func validate() throws {
    guard !rpID.isEmpty, rpID.utf8.count <= 253, !origin.isEmpty, origin.utf8.count <= 2048,
      !clientDataJSON.isEmpty, clientDataJSON.count <= 65536,
      ["required", "preferred", "discouraged"].contains(userVerification),
      ["required", "preferred", "discouraged"].contains(residentKey),
      credentialIDs.count <= 1024, credentialIDs.allSatisfy({ !$0.isEmpty && $0.count <= 1023 }) else {
      throw FIDOError.invalidResponse
    }
    if registration {
      guard !userID.isEmpty, userID.count <= 64, !userName.isEmpty,
        !algorithms.isEmpty, algorithms.count <= 256 else { throw FIDOError.invalidResponse }
      guard ["none", "direct", "indirect"].contains(attestation) else {
        throw FIDOError.unsupported("This attestation preference is not supported over hybrid transport.")
      }
    }
  }

  func command(info: CBORValue) throws -> Data {
    let options = info[4]
    let supportsUV = options?["uv"]?.boolean == true
    if userVerification == "required", !supportsUV {
      throw FIDOError.unsupported("Set up Face ID, Touch ID, or a screen lock on your phone to use this passkey.")
    }
    let uv = supportsUV && userVerification != "discouraged"
    let supportedExtensions = Set(info[2]?.values?.compactMap(\.string) ?? [])
    let enabledExtensions = extensions.filter { supportedExtensions.contains($0.key.string ?? "") }
    if extensions[.text("largeBlob")]?["support"]?.string == "required", !supportedExtensions.contains("largeBlob") {
      throw FIDOError.unsupported("Your phone does not support the storage extension required by this website.")
    }
    // Native passkey providers handle their own PIN/biometric UX. Do not send a
    // client PIN or manufacture a pinUvAuthParam for the phone.
    let descriptors = credentialIDs.map { CBORValue.map([.text("type"): .text("public-key"), .text("id"): .bytes($0)]) }
    var map: [CBORValue: CBORValue]
    if registration {
      let rk = options?["rk"]?.boolean == true && residentKey != "discouraged"
      guard residentKey != "required" || rk else { throw FIDOError.unsupported("Your phone cannot create a discoverable passkey.") }
      if let available = info[10]?.values {
        let supported = Set(available.compactMap { $0["alg"] })
        guard algorithms.contains(where: { supported.contains(.int($0)) }) else {
          throw FIDOError.unsupported("Your phone does not support this website’s passkey algorithm.")
        }
      }
      map = [
        .int(1): .bytes(clientDataHash),
        .int(2): .map([.text("id"): .text(rpID), .text("name"): .text(rpID)]),
        .int(3): .map([.text("id"): .bytes(userID), .text("name"): .text(userName), .text("displayName"): .text(displayName)]),
        .int(4): .array(algorithms.map { .map([.text("type"): .text("public-key"), .text("alg"): .int($0)]) }),
        .int(7): .map([.text("rk"): .bool(rk), .text("uv"): .bool(uv)]),
      ]
      if !descriptors.isEmpty { map[.int(5)] = .array(descriptors) }
      if !enabledExtensions.isEmpty { map[.int(6)] = .map(enabledExtensions) }
    } else {
      map = [.int(1): .text(rpID), .int(2): .bytes(clientDataHash),
        .int(5): .map([.text("up"): .bool(true), .text("uv"): .bool(uv)])]
      if !descriptors.isEmpty { map[.int(3)] = .array(descriptors) }
      // evalByCredential is already encoded by AuthenticationServices for hybrid.
      if let largeBlob = enabledExtensions[.text("largeBlob")], largeBlob["write"] != nil, credentialIDs.count != 1 {
        throw FIDOError.unsupported("A passkey storage write must identify exactly one credential.")
      }
      if !enabledExtensions.isEmpty { map[.int(4)] = .map(enabledExtensions) }
    }
    return Data([registration ? 1 : 2]) + CBORValue.map(map).encoded()
  }

  func response(_ message: CBORValue) throws -> WebAuthnResponse {
    guard message.dictionary != nil, let authData = message[2]?.data else { throw FIDOError.invalidResponse }
    let bytes = Array(authData)
    guard bytes.count >= 37, CableCryptography.equal(Data(bytes.prefix(32)), Data(SHA256.hash(data: Data(rpID.utf8)))),
      bytes[32] & 1 != 0, userVerification != "required" || bytes[32] & 4 != 0,
      bytes[32] & 0x10 == 0 || bytes[32] & 0x08 != 0 else { throw FIDOError.invalidResponse }
    var credentialID: Data
    var attestationObject: Data?
    var signature: Data?
    var userHandle: Data?
    var name: String?
    var offset = 37
    if registration {
      guard bytes[32] & 0x40 != 0, bytes.count >= 55,
        let format = message[1]?.string, let statement = message[3]?.dictionary else { throw FIDOError.invalidResponse }
      let length = Int(bytes[53]) << 8 | Int(bytes[54])
      guard length > 0, length <= 1023, bytes.count >= 55 + length else { throw FIDOError.invalidResponse }
      credentialID = Data(bytes[55..<55 + length]); offset = 55 + length
      let (publicKey, consumed) = try CBORValue.decodePrefix(Data(bytes.dropFirst(offset)))
      guard publicKey.dictionary != nil, let algorithm = publicKey[3], algorithms.contains(where: { .int($0) == algorithm }) else {
        throw FIDOError.invalidResponse
      }
      offset += consumed
      var attestedData = authData
      if attestation == "none" {
        // Strip attestation identifiers when the RP did not request attestation.
        attestedData.replaceSubrange(37..<53, with: Data(count: 16))
      }
      attestationObject = CBORValue.map([
        .text("fmt"): .text(attestation == "none" ? "none" : format),
        .text("authData"): .bytes(attestedData),
        .text("attStmt"): .map(attestation == "none" ? [:] : statement),
      ]).encoded()
    } else {
      guard bytes[32] & 0x40 == 0, let sig = message[3]?.data, !sig.isEmpty, sig.count <= 8192 else { throw FIDOError.invalidResponse }
      signature = sig
      if let descriptor = message[1] {
        guard descriptor["type"]?.string == "public-key", let id = descriptor["id"]?.data else { throw FIDOError.invalidResponse }
        credentialID = id
      } else if credentialIDs.count == 1 { credentialID = credentialIDs[0] }
      else { throw FIDOError.invalidResponse }
      guard !credentialID.isEmpty, credentialID.count <= 1023,
        credentialIDs.isEmpty || credentialIDs.contains(credentialID) else { throw FIDOError.invalidResponse }
      if let user = message[4] {
        guard let id = user["id"]?.data, id.count <= 64 else { throw FIDOError.invalidResponse }
        userHandle = id; name = user["displayName"]?.string ?? user["name"]?.string
      }
      guard !credentialIDs.isEmpty || (userHandle?.isEmpty == false) else { throw FIDOError.invalidResponse }
    }
    if bytes[32] & 0x80 != 0 {
      let (extensionData, consumed) = try CBORValue.decodePrefix(Data(bytes.dropFirst(offset)))
      guard extensionData.dictionary != nil else { throw FIDOError.invalidResponse }
      offset += consumed
    }
    guard offset == bytes.count else { throw FIDOError.invalidResponse }
    var outputs = WebAuthnExtensionResults()
    if let unsigned = message[registration ? 6 : 8] {
      guard unsigned.dictionary != nil else { throw FIDOError.invalidResponse }
      if extensions[.text("prf")] != nil, let prf = unsigned["prf"] {
        guard prf.dictionary != nil else { throw FIDOError.invalidResponse }
        if let enabled = prf["enabled"]?.boolean { outputs.prfEnabled = enabled }
        if let results = prf["results"] {
          guard let first = results["first"]?.data, first.count == 32 else { throw FIDOError.invalidResponse }
          outputs.prfFirst = first
          if let second = results["second"] {
            guard let data = second.data, data.count == 32 else { throw FIDOError.invalidResponse }
            outputs.prfSecond = data
          }
        }
      }
      if extensions[.text("largeBlob")] != nil, let blob = unsigned["largeBlob"] {
        guard blob.dictionary != nil else { throw FIDOError.invalidResponse }
        if registration {
          guard let supported = blob["supported"]?.boolean else { throw FIDOError.invalidResponse }
          outputs.largeBlobSupported = supported
        } else if extensions[.text("largeBlob")]?["read"]?.boolean == true {
          guard blob["written"] == nil, let data = blob["blob"]?.data,
            let size = blob["originalSize"]?.number else { throw FIDOError.invalidResponse }
          outputs.largeBlobData = try LargeBlobCompression.decompress(data, size: size)
          outputs.largeBlobRead = true
        } else if extensions[.text("largeBlob")]?["write"] != nil {
          guard blob["blob"] == nil, blob["originalSize"] == nil,
            let written = blob["written"]?.boolean else { throw FIDOError.invalidResponse }
          outputs.largeBlobWritten = written
        } else { throw FIDOError.invalidResponse }
      }
    }
    if registration, extensions[.text("largeBlob")]?["support"]?.string == "required", outputs.largeBlobSupported != true {
      throw FIDOError.unsupported("Your phone did not enable the storage extension required by this website.")
    }
    return WebAuthnResponse(credentialID: credentialID, authenticatorData: authData, signature: signature,
      attestationObject: attestationObject, userHandle: userHandle, accountName: name, extensions: outputs)
  }
}

