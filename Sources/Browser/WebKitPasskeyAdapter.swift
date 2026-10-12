import AuthenticationServices
import Foundation
import FIDO
import WebKitWebAuthn

extension WebAuthnRequest {
  @MainActor
  init(webKitRequests requests: [ASAuthorizationRequest]) throws {
    guard let request = requests.first(where: { $0 is ASAuthorizationPlatformPublicKeyCredentialAssertionRequest ||
      $0 is ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest || $0 is ASAuthorizationSecurityKeyPublicKeyCredentialRegistrationRequest }) else {
      throw FIDOError.unsupported("This website requested a physical security key instead of a phone passkey.")
    }
    let registration = !(request is ASAuthorizationPlatformPublicKeyCredentialAssertionRequest)
    let securityRequest = requests.first { $0 is ASAuthorizationSecurityKeyPublicKeyCredentialRegistrationRequest }
    if registration, securityRequest == nil {
      throw FIDOError.unsupported("This website requires a passkey on this Mac. Choose another sign-in method on the website.")
    }
    if BRWebAuthnValue(request, "shouldShowHybridTransport") as? Bool == false {
      throw FIDOError.unsupported("This website’s request does not allow a passkey from another device.")
    }
    guard let rpID = BRWebAuthnValue(request, "relyingPartyIdentifier") as? String, !rpID.isEmpty,
      let client = BRWebAuthnValue(request, "clientData"),
      let origin = BRWebAuthnValue(client, "origin") as? String,
      let challenge = BRWebAuthnValue(client, "challenge") as? Data, !challenge.isEmpty, challenge.count <= 65536 else {
      throw FIDOError.unsupported("This macOS version does not expose the passkey request data needed by Broder.")
    }
    let crossOrigin = (BRWebAuthnValue(client, "crossOrigin") as? NSNumber)?.intValue == 1
    let encodedChallenge = challenge.base64EncodedString().replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    var json: [String: Any] = ["type": registration ? "webauthn.create" : "webauthn.get",
      "challenge": encodedChallenge, "origin": origin, "crossOrigin": crossOrigin]
    if crossOrigin {
      guard let topOrigin = BRWebAuthnValue(client, "topOrigin") as? String else { throw FIDOError.invalidResponse }
      json["topOrigin"] = topOrigin
    }
    self.init(registration: registration, rpID: rpID, origin: origin,
      clientDataJSON: try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys, .withoutEscapingSlashes]))
    userVerification = BRWebAuthnValue(request, "userVerificationPreference") as? String ?? "required"
    let descriptorKey = registration ? "excludedCredentials" : "allowedCredentials"
    let sources = registration ? requests : [request]
    for source in sources {
      for descriptor in BRWebAuthnValue(source, descriptorKey) as? [Any] ?? [] {
        guard let id = BRWebAuthnValue(descriptor, "credentialID") as? Data, !id.isEmpty else { throw FIDOError.invalidResponse }
        if !credentialIDs.contains(id) { credentialIDs.append(id) }
      }
    }
    guard credentialIDs.count <= 1024 else { throw FIDOError.unsupported("This website sent too many passkey identifiers.") }
    if registration {
      guard let id = BRWebAuthnValue(request, "userID") as? Data, !id.isEmpty, id.count <= 64,
        let name = BRWebAuthnValue(request, "name") as? String else { throw FIDOError.invalidResponse }
      userID = id; userName = name; displayName = BRWebAuthnValue(request, "displayName") as? String ?? name
      residentKey = BRWebAuthnValue(securityRequest, "residentKeyPreference") as? String ?? "preferred"
      algorithms = (BRWebAuthnValue(securityRequest, "credentialParameters") as? [Any] ?? []).compactMap {
        (BRWebAuthnValue($0, "algorithm") as? NSNumber)?.intValue
      }
      guard !algorithms.isEmpty else { throw FIDOError.unsupported("The website did not provide a supported passkey algorithm.") }
      attestation = BRWebAuthnValue(request, "attestationPreference") as? String ?? "none"
      if attestation == "enterprise" { throw FIDOError.unsupported("Enterprise passkey attestation is not supported over this connection.") }
    }
    if let inputs = BRWebAuthnValue(request, "extensions"), BRWebAuthnValue(inputs, "hasAtLeastOneExtension") as? Bool == true {
      guard let encoded = BRWebAuthnValue(inputs, "cborForHybrid") as? Data else {
        throw FIDOError.unsupported("This macOS version cannot encode the requested passkey extensions.")
      }
      try setExtensions(encodedCBOR: encoded)
    }
  }
}

extension WebAuthnResponse {
  func webKitResponse(for request: WebAuthnRequest) -> [String: Any] {
    var outputs: [String: Any] = [:]
    outputs["prfEnabled"] = extensions.prfEnabled
    outputs["prfFirst"] = extensions.prfFirst
    outputs["prfSecond"] = extensions.prfSecond
    outputs["largeBlobSupported"] = extensions.largeBlobSupported
    outputs["largeBlobRead"] = extensions.largeBlobRead
    outputs["largeBlobData"] = extensions.largeBlobData
    outputs["largeBlobWritten"] = extensions.largeBlobWritten
    var result: [String: Any] = ["rpID": request.rpID, "clientDataJSON": request.clientDataJSON,
      "credentialID": credentialID, "authenticatorData": authenticatorData, "extensionResults": outputs]
    result["signature"] = signature; result["attestationObject"] = attestationObject; result["userHandle"] = userHandle
    return result
  }
}
