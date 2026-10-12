import Foundation

@MainActor
enum BrowserAuthentication {
  static func handle(_ challenge: URLAuthenticationChallenge, dialogs: BrowserDialogStore?,
    completion: @escaping @MainActor @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
    let space = challenge.protectionSpace
    guard [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest].contains(space.authenticationMethod) else {
      completion(.performDefaultHandling, nil)
      return
    }
    guard let dialogs else { completion(.cancelAuthenticationChallenge, nil); return }
    let origin = SiteOrigin(scheme: space.protocol ?? "http", host: space.host, port: space.port).key
    let realm = space.realm.flatMap { $0.isEmpty ? nil : $0 }
    let message = challenge.previousFailureCount > 0
      ? "Those credentials weren't accepted. Enter your username and password to try again."
      : "Enter your username and password\(realm.map { " for “\($0)”" } ?? "") to continue."
    let request = BrowserDialogRequest(title: space.isProxy() ? "Sign in to Proxy" : "Sign in to Website",
      message: message, origin: origin, symbol: "lock",
      fields: [.init("username", label: "Username", value: challenge.proposedCredential?.user ?? ""),
        .init("password", label: "Password", isSecure: true)],
      primary: .init("accept", title: "Sign In"), secondary: [.init("cancel", title: "Cancel")])
    dialogs.present(request) { response in
      guard response.action == "accept" else { completion(.cancelAuthenticationChallenge, nil); return }
      completion(.useCredential, URLCredential(user: response.values["username"] ?? "",
        password: response.values["password"] ?? "", persistence: .forSession))
    }
  }
}
