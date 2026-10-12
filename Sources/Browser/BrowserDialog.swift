import Combine
import Foundation

public struct BrowserDialogField: Identifiable, Sendable {
  public let id: String
  public let label: String
  public let value: String
  public let isSecure: Bool

  public init(_ id: String, label: String, value: String = "", isSecure: Bool = false) {
    self.id = id; self.label = label; self.value = value; self.isSecure = isSecure
  }
}

public struct BrowserDialogAction: Identifiable, Sendable {
  public let id: String
  public let title: String
  public let isDestructive: Bool

  public init(_ id: String, title: String, isDestructive: Bool = false) {
    self.id = id; self.title = title; self.isDestructive = isDestructive
  }
}

public struct BrowserDialogRequest: Identifiable, Sendable {
  public let id = UUID()
  public let title: String
  public var message: String
  public let origin: String?
  public let symbol: String
  public let fields: [BrowserDialogField]
  public let primary: BrowserDialogAction
  public let secondary: [BrowserDialogAction]
  public let cancelAction: String
  public let rememberLabel: String?
  public var qrCode: String?
  public let choices: [BrowserDialogAction]

  public init(title: String, message: String, origin: String? = nil, symbol: String = "text.bubble",
    fields: [BrowserDialogField] = [], primary: BrowserDialogAction = .init("accept", title: "OK"),
    secondary: [BrowserDialogAction] = [], cancelAction: String = "cancel", rememberLabel: String? = nil,
    qrCode: String? = nil, choices: [BrowserDialogAction] = []) {
    self.title = title; self.message = message; self.origin = origin; self.symbol = symbol
    self.fields = fields; self.primary = primary; self.secondary = secondary
    self.cancelAction = cancelAction; self.rememberLabel = rememberLabel
    self.qrCode = qrCode
    self.choices = choices
  }
}

public struct BrowserDialogResponse: Sendable {
  public let action: String
  public let values: [String: String]
  public let remember: Bool

  public init(action: String, values: [String: String] = [:], remember: Bool = false) {
    self.action = action; self.values = values; self.remember = remember
  }
}

/// Pending WebKit callbacks belong to their tab; window-level dialogs use a
/// separate instance. Closing a tab resolves every callback exactly once.
@MainActor
public final class BrowserDialogStore: ObservableObject {
  @Published public private(set) var current: BrowserDialogRequest?
  var onChange: (() -> Void)?
  private struct Pending {
    var request: BrowserDialogRequest
    let completion: (BrowserDialogResponse) -> Void
  }
  private var pending: [Pending] = []
  private var invalidated = false

  public init() {}

  public func present(_ request: BrowserDialogRequest, completion: @escaping (BrowserDialogResponse) -> Void) {
    guard !invalidated else { completion(.init(action: request.cancelAction)); return }
    pending.append(Pending(request: request, completion: completion))
    if pending.count == 1 { publishCurrent() }
  }

  public func ask(_ request: BrowserDialogRequest) async -> BrowserDialogResponse {
    await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        guard !Task.isCancelled else { continuation.resume(returning: .init(action: request.cancelAction)); return }
        present(request) { continuation.resume(returning: $0) }
      }
    } onCancel: {
      Task { @MainActor in self.cancel(request.id) }
    }
  }

  public func respond(to id: UUID, with response: BrowserDialogResponse) {
    guard let first = pending.first, first.request.id == id,
      ([first.request.primary.id, first.request.cancelAction] + first.request.secondary.map(\.id)
        + first.request.choices.map(\.id)).contains(response.action)
    else { return }
    pending.removeFirst()
    publishCurrent()
    first.completion(response)
  }

  public func cancel(_ id: UUID) {
    guard let index = pending.firstIndex(where: { $0.request.id == id }) else { return }
    let request = pending.remove(at: index)
    if index == 0 { publishCurrent() }
    request.completion(.init(action: request.request.cancelAction))
  }

  func update(_ id: UUID, message: String, qrCode: String?) {
    guard let index = pending.firstIndex(where: { $0.request.id == id }) else { return }
    pending[index].request.message = message
    pending[index].request.qrCode = qrCode
    if index == 0 { publishCurrent() }
  }

  public func cancelAll() {
    let cancelled = pending
    pending.removeAll()
    publishCurrent()
    for request in cancelled { request.completion(.init(action: request.request.cancelAction)) }
  }

  func invalidate() { invalidated = true; cancelAll() }

  private func publishCurrent() {
    current = pending.first?.request
    onChange?()
  }
}
