import AuthenticationServices
import Combine
import WebKitWebAuthn
import Security

/// macOS owns consent and credentials; WebKit owns website WebAuthn requests.
@MainActor
public final class PasskeyAccess: ObservableObject {
  public var supportsPhonePasskeys: Bool { BRWebAuthnIsAvailable() }
  public enum State: Equatable {
    case unavailable, notDetermined, authorized, denied
  }

  @Published public private(set) var state: State = .unavailable
  @Published public private(set) var isRequesting = false
  private let hasBrowserEntitlement: Bool
  private let authorizationState: () -> ASAuthorizationWebBrowserPublicKeyCredentialManager.AuthorizationState
  private let requestAuthorization: (@escaping @Sendable (ASAuthorizationWebBrowserPublicKeyCredentialManager.AuthorizationState) -> Void) -> Void

  public convenience init() {
    let manager = ASAuthorizationWebBrowserPublicKeyCredentialManager()
    self.init(hasBrowserEntitlement: Self.hasSignedBrowserEntitlement(),
      authorizationState: { manager.authorizationStateForPlatformCredentials },
      requestAuthorization: { manager.requestAuthorizationForPublicKeyCredentials($0) })
  }

  init(hasBrowserEntitlement: Bool,
    authorizationState: @escaping () -> ASAuthorizationWebBrowserPublicKeyCredentialManager.AuthorizationState,
    requestAuthorization: @escaping (@escaping @Sendable (ASAuthorizationWebBrowserPublicKeyCredentialManager.AuthorizationState) -> Void) -> Void
  ) {
    self.hasBrowserEntitlement = hasBrowserEntitlement
    self.authorizationState = authorizationState
    self.requestAuthorization = requestAuthorization
    refresh()
  }

  public func refresh() {
    state = hasBrowserEntitlement ? Self.state(for: authorizationState()) : .unavailable
  }

  /// Called only by the user's Settings action, never at startup or navigation.
  public func requestAccess() {
    refresh()
    guard state == .notDetermined, !isRequesting else { return }
    isRequesting = true
    requestAuthorization { [weak self] result in
      Task { @MainActor [weak self] in
        guard let self else { return }
        self.isRequesting = false
        self.state = Self.state(for: result)
      }
    }
  }

  private static func state(for authorization: ASAuthorizationWebBrowserPublicKeyCredentialManager.AuthorizationState) -> State {
    switch authorization {
    case .notDetermined: .notDetermined
    case .authorized: .authorized
    case .denied: .denied
    @unknown default: .unavailable
    }
  }

  private static func hasSignedBrowserEntitlement() -> Bool {
    var code: SecCode?
    guard SecCodeCopySelf(SecCSFlags(), &code) == errSecSuccess, let code else { return false }
    var staticCode: SecStaticCode?
    guard SecCodeCopyStaticCode(code, SecCSFlags(), &staticCode) == errSecSuccess, let staticCode else { return false }
    var information: CFDictionary?
    guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
      let information = information as? [String: Any],
      let entitlements = information[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
    else { return false }
    return entitlements["com.apple.developer.web-browser.public-key-credential"] as? Bool == true
  }
}
