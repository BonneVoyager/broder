import AppKit
import AuthenticationServices
import CryptoKit
import FIDO
import Foundation
import Testing
import WebKit
import WebKitWebAuthn
@testable import Browser

extension WebKitIntegrationTests {
  @Test func conditionalPasskeyRequestsStayPassiveAndCancelWithTheTab() async throws {
    let fixture = NativePasskeyFixture()
    let dialogs = BrowserDialogStore()
    let coordinator = BrowserPasskeyCoordinator(view: fixture.view, dialogs: dialogs)
    defer { coordinator.invalidate(); fixture.close() }
    #expect(coordinator.isSupported)
    try await fixture.load()
    _ = try await fixture.javascript("window.result=null; window.abort=new AbortController(); navigator.credentials.get({mediation:'conditional',signal:abort.signal,publicKey:{challenge:new Uint8Array(32),rpId:'localhost'}}).catch(e=>window.result=e.name); 'started'")
    try await Task.sleep(for: .milliseconds(150))
    #expect(dialogs.current == nil)
    #expect(try await fixture.javascript("window.result || 'pending'") == "pending")
    coordinator.cancel()
    #expect(try await fixture.result() == "NotAllowedError")
    #expect(dialogs.current == nil)
  }

  @Test func phonePasskeysPreserveNativeWebAuthnObjectsAndExtensions() async throws {
    let fixture = NativePasskeyFixture()
    defer { fixture.close() }
    #expect(BRWebAuthnIsAvailable())
    var intercepted = 0
    var adapterError: Error?
    let registered = BRWebAuthnRegister(fixture.view) { operation in
      do {
        let request = try WebAuthnRequest(webKitRequests: operation.requests)
        #expect(request.rpID == "localhost")
        #expect(request.origin == "http://localhost")
        #expect(!operation.conditional)
        let client = try #require(JSONSerialization.jsonObject(with: request.clientDataJSON) as? [String: Any])
        #expect(client["crossOrigin"] as? Bool == false)
        #expect(client["challenge"] as? String == Data(repeating: 7, count: 32).base64EncodedString().replacingOccurrences(of: "=", with: ""))
        intercepted += 1
        var response: [String: Any] = ["rpID": request.rpID, "clientDataJSON": request.clientDataJSON,
          "credentialID": Data([1, 2, 3]), "authenticatorData": Data(SHA256.hash(data: Data("localhost".utf8))) + Data([5, 0, 0, 0, 1])]
        if request.registration {
          #expect(request.userID == Data([4, 5, 6]))
          #expect(request.algorithms.contains(-7))
          response["attestationObject"] = Data([0xa0])
          response["extensionResults"] = ["prfEnabled": true, "largeBlobSupported": true]
        } else {
          response["signature"] = Data([0x30, 6, 2, 1, 1, 2, 1, 1])
          response["userHandle"] = Data([4, 5, 6])
          response["extensionResults"] = ["prfFirst": Data(repeating: 9, count: 32), "largeBlobRead": true, "largeBlobData": Data([42])]
        }
        operation.finish(withResponse: response, error: nil)
        // Completion must be idempotent, even if a late network callback arrives.
        operation.finish(withResponse: nil, error: NSError(domain: "test", code: 1))
      } catch {
        adapterError = error
        operation.finish(withResponse: nil, error: error as NSError)
      }
    }
    #expect(registered)
    try await fixture.load()
    _ = try await fixture.javascript(#"""
      window.result = null;
      (async () => {
        const outcomes = [];
        const challenge = new Uint8Array(32).fill(7);
        try { await navigator.credentials.get({publicKey:{challenge,rpId:'https://localhost'}}); }
        catch(e) { outcomes.push(e.name); }
        for (const action of ['get','create']) {
          const publicKey = action === 'get'
            ? {challenge,rpId:'localhost',userVerification:'required',extensions:{prf:{eval:{first:new Uint8Array([8])}}},timeout:5000}
            : {challenge,rp:{id:'localhost',name:'Local test'},user:{id:new Uint8Array([4,5,6]),name:'test',displayName:'Test'},pubKeyCredParams:[{type:'public-key',alg:-7}],timeout:5000};
          try {
            const credential = await navigator.credentials[action]({publicKey});
            const ext = credential.getClientExtensionResults();
            outcomes.push({action,native:credential instanceof PublicKeyCredential,response:credential.response.constructor.name,
              attachment:credential.authenticatorAttachment,id:credential.id,
              prf:action === 'get' ? Array.from(new Uint8Array(ext.prf.results.first)) : ext.prf.enabled,
              blob:action === 'get' ? Array.from(new Uint8Array(ext.largeBlob.blob)) : ext.largeBlob.supported,
              transports:credential.response.getTransports?.()});
          } catch(e) { outcomes.push({action,error:e.name,message:e.message}); }
        }
        window.result = JSON.stringify(outcomes);
      })(); 'started'
      """#)
    let result = try await fixture.result()
    #expect(adapterError == nil)
    #expect(intercepted == 2)
    #expect(result.contains("SecurityError"))
    #expect(result.contains("AuthenticatorAssertionResponse"))
    #expect(result.contains("AuthenticatorAttestationResponse"))
    #expect(result.contains("\"native\":true"))
    #expect(result.contains("\"attachment\":\"cross-platform\""))
    // WebKit advertises both transports for a native passkey registration,
    // even when the current authenticator attachment is cross-platform.
    #expect(result.contains("\"transports\":[\"internal\",\"hybrid\"]"))
    #expect(result.contains("\"prf\":[9,9,9"))
    #expect(result.contains("\"blob\":[42]"))
    #expect(result.contains("\"prf\":true"))
  }

  @Test func nativeAbortAndUnregisterCancelTheMatchingWebView() async throws {
    let fixture = NativePasskeyFixture()
    defer { fixture.close() }
    var pending: BRWebAuthnOperation?
    var cancelled = 0
    let registered = BRWebAuthnRegister(fixture.view) { operation in
      pending = operation
      operation.cancellationHandler = { cancelled += 1 }
    }
    #expect(registered)
    try await fixture.load()
    _ = try await fixture.javascript("window.result=null; window.abort=new AbortController(); navigator.credentials.get({signal:abort.signal,publicKey:{challenge:new Uint8Array(32),rpId:'localhost',timeout:5000}}).catch(e=>window.result=e.name); 'started'")
    for _ in 0..<100 {
      if pending != nil { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(pending != nil)
    _ = try await fixture.javascript("abort.abort(); 'aborted'")
    #expect(try await fixture.result() == "AbortError")
    for _ in 0..<100 {
      if cancelled == 1 { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(cancelled == 1)
    BRWebAuthnUnregister(fixture.view)
    #expect(cancelled == 1)
  }
}

@MainActor
private final class NativePasskeyFixture {
  private static var launched = false
  let view: WKWebView
  let window: NSWindow
  init() {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.regular)
    if !Self.launched { NSApp.finishLaunching(); Self.launched = true }
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    view = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 400), configuration: configuration)
    window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = view
    window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
  }
  func load() async throws {
    view.loadHTMLString("<!doctype html><title>Native WebAuthn test</title><p>Only synthetic credential data.</p>", baseURL: URL(string: "http://localhost/"))
    for _ in 0..<200 {
      if !view.isLoading, view.title == "Native WebAuthn test" { break }
      try await Task.sleep(for: .milliseconds(25))
    }
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(view)
    NSApp.activate(ignoringOtherApps: true)
    for _ in 0..<100 {
      if try await javascript("document.hasFocus()") == "1" { return }
      try await Task.sleep(for: .milliseconds(25))
    }
    throw FIDOError.protocolViolation("Test page did not acquire keyboard focus")
  }
  func javascript(_ script: String) async throws -> String {
    try await withCheckedThrowingContinuation { continuation in
      view.evaluateJavaScript(script) { value, error in
        if let error { continuation.resume(throwing: error) }
        else { continuation.resume(returning: String(describing: value ?? "undefined")) }
      }
    }
  }
  func result() async throws -> String {
    for _ in 0..<300 {
      let result = try await javascript("window.result || 'pending'")
      if result != "pending" { return result }
      try await Task.sleep(for: .milliseconds(25))
    }
    throw FIDOError.timedOut
  }
  func close() { BRWebAuthnUnregister(view); view.stopLoading(); window.close() }
}
