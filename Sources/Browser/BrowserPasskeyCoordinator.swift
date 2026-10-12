import AuthenticationServices
import Foundation
import WebKitWebAuthn
import FIDO
import WebKit

/// A tab owns one native WebAuthn operation. No JavaScript API replacement,
/// credentials database, saved phone pairing, or Apple credential-store access.
@MainActor
final class BrowserPasskeyCoordinator {
  private weak var view: WKWebView?
  private let dialogs: BrowserDialogStore
  private var authorization: BRWebAuthnOperation?
  private var session: BrowserPasskeyDialog?
  let isSupported: Bool

  init(view: WKWebView, dialogs: BrowserDialogStore) {
    self.view = view; self.dialogs = dialogs
    isSupported = BRWebAuthnIsAvailable()
    if isSupported {
      _ = BRWebAuthnRegister(view) { [weak self] authorization in
        guard let self else { authorization.finish(withResponse: nil, error: Self.cancelledError); return }
        self.begin(authorization)
      }
    }
  }

  private static var cancelledError: NSError {
    NSError(domain: ASAuthorizationError.errorDomain, code: ASAuthorizationError.canceled.rawValue)
  }

  private func begin(_ authorization: BRWebAuthnOperation) {
    cancel()
    self.authorization = authorization
    authorization.cancellationHandler = { [weak self, weak authorization] in
      guard let self, self.authorization === authorization else { return }
      self.cancel()
    }
    // Conditional requests are passive AutoFill probes. Do not display a modal,
    // power up Bluetooth, or request OS consent just because a page loaded.
    // A subsequent explicit request or WebKit abort/navigation cancels this one.
    guard !authorization.conditional else { return }
    do {
      let request = try WebAuthnRequest(webKitRequests: authorization.requests)
      let session = BrowserPasskeyDialog(request: request, dialogs: dialogs) { [weak self, weak authorization] result in
        guard let self, self.authorization === authorization, let authorization else { return }
        self.authorization = nil; self.session = nil
        switch result {
        case .success(let response): authorization.finish(withResponse: response.webKitResponse(for: request), error: nil)
        case .failure(let error):
          authorization.finish(withResponse: nil, error: NSError(domain: ASAuthorizationError.errorDomain,
            code: error is CancellationError || error as? FIDOError == .cancelled
              ? ASAuthorizationError.canceled.rawValue : ASAuthorizationError.failed.rawValue,
            userInfo: [NSLocalizedDescriptionKey: error.localizedDescription]))
        }
      }
      self.session = session
      session.start()
    } catch {
      self.authorization = nil
      authorization.finish(withResponse: nil, error: NSError(domain: ASAuthorizationError.errorDomain,
        code: ASAuthorizationError.failed.rawValue, userInfo: [NSLocalizedDescriptionKey: error.localizedDescription]))
      dialogs.present(.init(title: "Passkey Unavailable", message: error.localizedDescription, symbol: "key")) { _ in }
    }
  }

  func cancel() {
    let pending = authorization
    authorization = nil
    session?.cancel(); session = nil
    pending?.finish(withResponse: nil, error: Self.cancelledError)
  }

  func invalidate() {
    cancel()
    if let view { BRWebAuthnUnregister(view) }
    view = nil
  }
}

