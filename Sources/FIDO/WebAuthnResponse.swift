import Foundation

public struct WebAuthnResponse: Sendable {
  public let credentialID: Data
  public let authenticatorData: Data
  public let signature: Data?
  public let attestationObject: Data?
  public let userHandle: Data?
  public let accountName: String?
  public let extensions: WebAuthnExtensionResults

}

public struct WebAuthnExtensionResults: Sendable {
  public internal(set) var prfEnabled: Bool?
  public internal(set) var prfFirst: Data?
  public internal(set) var prfSecond: Data?
  public internal(set) var largeBlobSupported: Bool?
  public internal(set) var largeBlobRead: Bool?
  public internal(set) var largeBlobData: Data?
  public internal(set) var largeBlobWritten: Bool?
}
