import AppKit
import Browser
import CoreImage.CIFilterBuiltins
import SwiftUI

struct BrowserDialogsOverlay: View {
  @ObservedObject var browser: BrowserStore
  @ObservedObject private var windowDialogs: BrowserDialogStore

  init(browser: BrowserStore) {
    self.browser = browser
    windowDialogs = browser.dialogs
  }

  var body: some View {
    if windowDialogs.current != nil {
      DialogLayer(dialogs: windowDialogs, browser: browser)
    } else if let tab = browser.selectedTab {
      DialogLayer(dialogs: tab.dialogs, browser: browser)
    }
  }
}

private struct DialogLayer: View {
  @ObservedObject var dialogs: BrowserDialogStore
  @ObservedObject var browser: BrowserStore

  var body: some View {
    if let request = dialogs.current {
      GeometryReader { geometry in
        ZStack {
          Color.black.opacity(0.25).contentShape(Rectangle())
          BrowserDialogView(request: request, maxHeight: geometry.size.height - 48) { response in
            dialogs.respond(to: request.id, with: response)
          }
          .id(request.id)
          .frame(maxWidth: 440)
          .padding(24)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
      .onDisappear {
        guard !browser.isDialogPresented, let view = browser.selectedWebTab?.webView else { return }
        view.window?.makeFirstResponder(view)
      }
    }
  }
}

/// One presentation for website dialogs, authentication and browser decisions.
/// Values live only for this request, including the secure password field.
struct BrowserDialogView: View {
  let request: BrowserDialogRequest
  var maxHeight: CGFloat = 600
  let respond: (BrowserDialogResponse) -> Void
  @State private var values: [String: String]
  @State private var remember = false
  @State private var contentHeight: CGFloat = 80
  @State private var headerHeight: CGFloat = 44
  @State private var actionsHeight: CGFloat = 44
  @FocusState private var focusedField: String?

  init(request: BrowserDialogRequest, maxHeight: CGFloat = 600, respond: @escaping (BrowserDialogResponse) -> Void) {
    self.request = request; self.maxHeight = maxHeight; self.respond = respond
    _values = State(initialValue: Dictionary(uniqueKeysWithValues: request.fields.map { ($0.id, $0.value) }))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack(alignment: .top, spacing: 14) {
        Image(systemName: request.symbol).font(.system(size: 20))
          .frame(width: 44, height: 44)
          .background(PaletteStyle.selection, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 6) {
          Text(request.title).font(.system(size: 20, weight: .semibold))
            .fixedSize(horizontal: false, vertical: true)
          if let origin = request.origin {
            Label(origin, systemImage: "globe").font(.system(size: 12))
              .foregroundStyle(PaletteStyle.secondary).lineLimit(2)
              .textSelection(.enabled)
          }
        }
        Spacer(minLength: 0)
      }
      .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          Text(request.message).font(.system(size: 14)).lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
          if let code = request.qrCode, let image = Self.qrImage(code) {
            Image(nsImage: image).interpolation(.none).resizable().scaledToFit()
              .frame(width: 240, height: 240).padding(16).background(.white)
              .clipShape(RoundedRectangle(cornerRadius: 12))
              .frame(maxWidth: .infinity)
              .accessibilityLabel("Scan this passkey QR code with your phone’s camera")
          }
          ForEach(request.fields) { field in
            VStack(alignment: .leading, spacing: 8) {
              Text(field.label).font(.system(size: 12, weight: .medium)).foregroundStyle(PaletteStyle.secondary)
              Group {
                if field.isSecure { SecureField(field.label, text: binding(for: field)) }
                else { TextField(field.label, text: binding(for: field)) }
              }
              .textFieldStyle(.plain).font(.system(size: 16))
              .focused($focusedField, equals: field.id)
              .onSubmit { finish(request.primary.id) }
              .autocorrectionDisabled().writingToolsBehavior(.disabled)
              .padding(.horizontal, 14).frame(height: 48)
              .background(PaletteStyle.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
              .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                  .strokeBorder(PaletteStyle.ink.opacity(focusedField == field.id ? 0.35 : 0.12))
                  .allowsHitTesting(false)
              }
              .accessibilityLabel(field.label)
            }
          }
          if let label = request.rememberLabel {
            Toggle(label, isOn: $remember).toggleStyle(.checkbox).font(.system(size: 13))
          }
          ForEach(request.choices) { action in
            Button { finish(action.id) } label: {
              Label(action.title, systemImage: "person.crop.circle")
                .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                .background(PaletteStyle.selection, in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(.plain)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
      }
      .scrollBounceBehavior(.basedOnSize)
      .frame(height: min(contentHeight, max(40, maxHeight - headerHeight - actionsHeight - 88)))
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 10) {
          ForEach(request.secondary) { action in actionButton(action, primary: false) }
          Spacer(minLength: 0)
          actionButton(request.primary, primary: true)
        }
        VStack(spacing: 10) {
          actionButton(request.primary, primary: true)
          ForEach(request.secondary) { action in actionButton(action, primary: false) }
        }
      }
      .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { actionsHeight = $0 }
    }
    .padding(24)
    .paletteSurface()
    .background(DialogKeyboardScope(takesFocus: request.fields.isEmpty,
      accept: { finish(request.primary.id) }, cancel: { finish(request.cancelAction) }))
    .accessibilityElement(children: .contain)
    .onExitCommand { finish(request.cancelAction) }
    .task { await Task.yield(); focusedField = request.fields.first?.id }
  }

  private func binding(for field: BrowserDialogField) -> Binding<String> {
    Binding(get: { values[field.id] ?? "" }, set: { values[field.id] = $0 })
  }

  private static func qrImage(_ value: String) -> NSImage? {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(value.utf8)
    filter.correctionLevel = "M"
    guard let output = filter.outputImage,
      let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
    return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
  }

  @ViewBuilder
  private func actionButton(_ action: BrowserDialogAction, primary: Bool) -> some View {
    let button = Button { finish(action.id) } label: {
      HStack(spacing: 10) {
        Text(action.title).font(.system(size: 13, weight: primary ? .semibold : .medium))
          .fixedSize(horizontal: true, vertical: false)
        if primary { PaletteKeycap(symbol: "return") }
        else if action.id == request.cancelAction { PaletteKeycap(text: "esc") }
      }
      .padding(.horizontal, 14).frame(minHeight: 44)
      .foregroundStyle(action.isDestructive ? Color.red : PaletteStyle.ink)
      .background(PaletteStyle.ink.opacity(primary ? 0.12 : 0.04),
        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
      .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }.buttonStyle(.plain)
    if primary { button.keyboardShortcut(.defaultAction) }
    else if action.id == request.cancelAction { button.keyboardShortcut(.cancelAction) }
    else { button }
  }

  private func finish(_ action: String) {
    respond(.init(action: action, values: action == request.cancelAction ? [:] : values, remember: remember))
  }
}

/// WebKit can remain first responder behind a confirmation with no text field,
/// so SwiftUI's default-button shortcut alone doesn't receive Return/Escape.
/// Own these two keys only while this overlay is attached to the key window.
struct DialogKeyboardScope: NSViewRepresentable {
  let takesFocus: Bool
  let accept: () -> Void
  let cancel: () -> Void

  func makeNSView(context: Context) -> KeyboardView { KeyboardView() }
  func updateNSView(_ view: KeyboardView, context: Context) {
    view.accept = accept; view.cancel = cancel; view.takesFocus = takesFocus
    view.focusIfNeeded()
  }
  static func dismantleNSView(_ view: KeyboardView, coordinator: ()) { view.stop() }

  final class KeyboardView: NSView {
    var accept: (() -> Void)?
    var cancel: (() -> Void)?
    var takesFocus = false
    private var didTakeFocus = false
    private var monitor: Any?

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      stop()
      guard window != nil else { didTakeFocus = false; return }
      monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
        guard let self else { return event }
        return self.handle(event)
      }
      focusIfNeeded()
    }

    override var acceptsFirstResponder: Bool { true }

    func focusIfNeeded() {
      guard takesFocus, !didTakeFocus, window != nil else { return }
      DispatchQueue.main.async { [weak self] in
        guard let self, self.takesFocus, !self.didTakeFocus, let window = self.window else { return }
        self.didTakeFocus = window.makeFirstResponder(self)
      }
    }

    func handle(_ event: NSEvent) -> NSEvent? {
      guard let window, window.isKeyWindow, event.window == nil || event.window === window,
        event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
        (window.firstResponder as? NSTextView)?.hasMarkedText() != true else { return event }
      switch event.keyCode {
      case 36, 76: accept?(); return nil
      case 53: cancel?(); return nil
      default: return event
      }
    }

    func stop() {
      if let monitor { NSEvent.removeMonitor(monitor) }
      monitor = nil
    }
  }
}
