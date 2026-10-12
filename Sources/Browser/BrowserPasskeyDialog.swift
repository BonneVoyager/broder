import FIDO
import Foundation

/// Browser-only presentation. Protocol, transport, deadlines and account
/// enumeration all belong to FIDO.HybridAuthenticator.
@MainActor
final class BrowserPasskeyDialog {
  private let request: WebAuthnRequest
  private let dialogs: BrowserDialogStore
  private let completion: (Result<WebAuthnResponse, Error>) -> Void
  private let authenticator = HybridAuthenticator()
  private var task: Task<Void, Never>?
  private var dialogID: UUID?
  private var qrCode: String?
  private var completed = false

  init(request: WebAuthnRequest, dialogs: BrowserDialogStore,
    completion: @escaping (Result<WebAuthnResponse, Error>) -> Void) {
    self.request = request; self.dialogs = dialogs; self.completion = completion
  }

  func start() {
    guard task == nil, !completed else { return }
    task = Task { [self] in
      do {
        let response = try await authenticator.authenticate(request,
          presentQRCode: { [self] in try await presentQRCode($0) },
          onStatus: { [self] in update($0) },
          selectAccount: { [self] in try await selectAccount($0) })
        finish(.success(response))
      } catch { finish(.failure(error)) }
    }
  }

  func cancel() { finish(.failure(FIDOError.cancelled)) }

  private func presentQRCode(_ code: String) async throws {
    qrCode = code
    let dialog = BrowserDialogRequest(title: request.registration ? "Create a Passkey on Your Phone" : "Use a Passkey on Your Phone",
      message: "Scan this code with your phone’s camera. Keep Bluetooth on and your phone nearby.",
      origin: request.origin, symbol: "qrcode", primary: .init("cancel", title: "Cancel"), qrCode: code)
    dialogID = dialog.id
    dialogs.present(dialog) { [weak self] _ in
      guard let self, self.dialogID == dialog.id else { return }
      self.cancel()
    }
    while dialogs.current?.id != dialog.id {
      try Task.checkCancellation()
      try await Task.sleep(for: .milliseconds(100))
    }
  }

  private func update(_ status: HybridAuthenticationStatus) {
    guard !completed, let dialogID else { return }
    let message: String
    switch status {
    case .waitingForPhone: message = "Scan this code with your phone’s camera. Keep Bluetooth on and your phone nearby."
    case .bluetoothPoweredOff: message = "Turn on Bluetooth on this Mac and your phone, then scan the QR code."
    case .connecting: message = "Connecting securely to your phone…"; qrCode = nil
    case .awaitingApproval:
      message = request.registration ? "Follow the instructions on your phone to create the passkey."
        : "Choose a passkey and confirm on your phone."
      qrCode = nil
    }
    dialogs.update(dialogID, message: message, qrCode: qrCode)
  }

  private func selectAccount(_ accounts: [WebAuthnAccount]) async throws -> Int {
    dismissDialog()
    let choice = BrowserDialogRequest(title: "Choose a Passkey", message: "Choose the account to sign in with.",
      origin: request.origin, symbol: "key", primary: .init("cancel", title: "Cancel"),
      choices: accounts.enumerated().map { .init(String($0.offset), title: $0.element.name ?? "Account \($0.offset + 1)") })
    dialogID = choice.id
    let answer = await dialogs.ask(choice)
    guard let index = Int(answer.action), accounts.indices.contains(index) else { throw FIDOError.cancelled }
    return index
  }

  private func dismissDialog() {
    guard let id = dialogID else { return }
    dialogID = nil; qrCode = nil
    dialogs.cancel(id)
  }

  private func finish(_ result: Result<WebAuthnResponse, Error>) {
    guard !completed else { return }
    completed = true
    task?.cancel(); task = nil
    authenticator.cancel()
    dismissDialog()
    completion(result)
    if case .failure(let error) = result, !(error is CancellationError), error as? FIDOError != .cancelled {
      dialogs.present(.init(title: "Passkey Authentication Failed", message: error.localizedDescription,
        origin: request.origin, symbol: "key")) { _ in }
    }
  }
}
