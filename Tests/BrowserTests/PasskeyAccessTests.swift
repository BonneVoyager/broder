import AuthenticationServices
import Testing
@testable import Browser

@Suite
@MainActor
struct PasskeyAccessTests {
  @Test func unprovisionedBuildDoesNotQueryOrPromptForCredentials() {
    let access = PasskeyAccess(hasBrowserEntitlement: false,
      authorizationState: { Issue.record("An unprovisioned app queried passkey access"); return .notDetermined },
      requestAuthorization: { _ in Issue.record("An unprovisioned app requested passkey access") })
    access.refresh()
    access.requestAccess()
    #expect(access.state == .unavailable)
    #expect(!access.isRequesting)
  }

  @Test func externalRevocationIsReflectedWithoutRequestingAccess() {
    var systemState = ASAuthorizationWebBrowserPublicKeyCredentialManager.AuthorizationState.authorized
    let access = PasskeyAccess(hasBrowserEntitlement: true, authorizationState: { systemState },
      requestAuthorization: { _ in Issue.record("Refreshing access must not prompt") })
    #expect(access.state == .authorized)
    systemState = .denied
    access.refresh()
    #expect(access.state == .denied)
    access.requestAccess()
    #expect(!access.isRequesting)
  }

  @Test func consentIsRequestedOnlyOnceWhilePendingAndDenialIsRespected() async {
    var requests = 0
    var completion: (@Sendable (ASAuthorizationWebBrowserPublicKeyCredentialManager.AuthorizationState) -> Void)?
    var systemState = ASAuthorizationWebBrowserPublicKeyCredentialManager.AuthorizationState.notDetermined
    let access = PasskeyAccess(hasBrowserEntitlement: true, authorizationState: { systemState },
      requestAuthorization: { requests += 1; completion = $0 })
    #expect(requests == 0)
    access.requestAccess()
    access.requestAccess()
    #expect(requests == 1)
    #expect(access.isRequesting)
    systemState = .denied
    completion?(.denied)
    for _ in 0..<20 where access.isRequesting { await Task.yield() }
    #expect(!access.isRequesting)
    #expect(access.state == .denied)
    access.requestAccess()
    #expect(requests == 1)
    systemState = .authorized
    access.refresh()
    #expect(access.state == .authorized)
  }
}
