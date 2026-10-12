import AppKit
import Browser
import SwiftUI

struct CommandPalette: View {
  @ObservedObject var browser: BrowserStore
  @Environment(\.colorScheme) private var colorScheme
  @State private var query: String
  @State private var searchRows: [BrowserSearchResult]
  @State private var scrollFraction = 0.0
  @State private var thumbFraction = 1.0
  @State private var selectedIndex = 0

  init(browser: BrowserStore) {
    self.browser = browser
    _query = State(initialValue: browser.paletteInitialText)
    _searchRows = State(initialValue: browser.search(browser.paletteInitialText))
  }

  private var results: [BrowserSearchResult] {
    let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = Address.resolve(text) else { return searchRows }
    let search = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
      .contains { $0.name == "q" && $0.value == text } == true && url.host == "duckduckgo.com"
    let suggestion = BrowserSearchResult(id: "navigate", title: search ? "Search for “\(text)”" : "Go to \(text)",
      subtitle: browser.paletteOpensNewTab ? "New tab · \(search ? "DuckDuckGo" : url.absoluteString)"
        : search ? "DuckDuckGo" : url.absoluteString, symbol: search ? "magnifyingglass" : "arrow.right",
      action: "navigate", address: url.absoluteString)
    // Like a launcher, matching tabs and commands precede the web-search fallback.
    return search ? searchRows + [suggestion] : [suggestion] + searchRows
  }

  private var selectedResult: BrowserSearchResult? {
    results.indices.contains(selectedIndex) ? results[selectedIndex] : nil
  }

  private var actionTitle: String {
    guard let result = selectedResult else { return "Open" }
    if result.action == "tab" { return "Switch to Tab" }
    if result.address == nil { return "Run Command" }
    if result.symbol == "magnifyingglass" { return "Search Web" }
    return browser.paletteOpensNewTab ? "Open New Tab" : "Open"
  }

  var body: some View {
    VStack(spacing: 0) { header; resultList; footer }.paletteSurface()
  }

  private var header: some View {
    HStack(spacing: 12) {
      Image(systemName: "magnifyingglass")
        .font(.system(size: 20)).foregroundStyle(PaletteStyle.secondary)
        .frame(width: PaletteStyle.iconSize)
      PaletteInput(text: Binding(get: { query }, set: { updateQuery($0) }), newTab: browser.paletteOpensNewTab,
        colorScheme: colorScheme, submit: activate, move: moveSelection, complete: completeSelection, dismiss: dismiss)
        .frame(height: 32)
      Button(action: dismiss) { PaletteKeycap(text: "esc") }
        .buttonStyle(.plain).help("Dismiss Command Palette")
        .accessibilityLabel("Dismiss Command Palette")
    }
    .padding(.horizontal, 20)
    .frame(height: 68)
  }

  private var resultList: some View {
    let rows = results
    return ScrollViewReader { proxy in
      ScrollView {
        VStack(spacing: 2) {
          Color.clear.frame(height: 0).id("palette-top")
          ForEach(Array(rows.enumerated()), id: \.element.id) { index, result in
            if index == 0 || sectionTitle(result) != sectionTitle(rows[index - 1]) {
              Text(sectionTitle(result))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(PaletteStyle.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.top, index == 0 ? 0 : 12).padding(.bottom, 4)
            }
            PaletteResultRow(result: result, selected: selectedIndex == index,
              favicon: result.tabID.flatMap { id in browser.tabs.first { $0.id == id }?.favicon }) {
                selectedIndex = index
                activate(NSEvent.modifierFlags)
              }
              .id(result.id)
          }
        }.padding(.horizontal, 8).padding(.vertical, 12)
      }
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: Double.self) { geometry in
          max(0, min(1, geometry.visibleRect.minY / max(1, geometry.contentSize.height - geometry.containerSize.height)))
        } action: { _, value in scrollFraction = value }
        .onScrollGeometryChange(for: Double.self) { geometry in
          min(1, geometry.containerSize.height / max(1, geometry.contentSize.height))
        } action: { _, value in thumbFraction = value }
        .overlay(alignment: .trailing) {
          GeometryReader { geometry in
            let height = max(18, geometry.size.height * thumbFraction)
            Capsule().fill(PaletteStyle.ink.opacity(0.25)).frame(width: 3, height: height)
              .offset(x: geometry.size.width - 5, y: (geometry.size.height - height) * scrollFraction)
              .opacity(thumbFraction < 1 ? 1 : 0)
          }.allowsHitTesting(false)
        }
        .mask {
          GeometryReader { geometry in
            let edge = min(0.1, 8 / max(1, geometry.size.height))
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: edge),
              .init(color: .black, location: 1 - edge), .init(color: .clear, location: 1)],
              startPoint: .top, endPoint: .bottom)
          }
        }
        .frame(maxHeight: .infinity)
        .onChange(of: selectedIndex) { _, index in
          if rows.indices.contains(index) { proxy.scrollTo(rows[index].id) }
        }
        .onChange(of: query) { _, _ in proxy.scrollTo("palette-top", anchor: .top) }
    }
  }

  private var footer: some View {
    HStack(spacing: 18) {
      HStack(spacing: 6) {
        HStack(spacing: 4) { PaletteKeycap(symbol: "arrow.up"); PaletteKeycap(symbol: "arrow.down") }
        Text("Select")
      }
      if selectedResult?.address != nil {
        HStack(spacing: 6) { PaletteKeycap(symbol: "arrow.right.to.line"); Text("Complete") }
      }
      Spacer(minLength: 8)
      HStack(spacing: 12) {
        if selectedResult?.address != nil {
          Button { activate(.command) } label: {
            HStack(spacing: 10) { Text("Background Tab"); PaletteShortcut(shortcut: "⌘↵") }
              .padding(.horizontal, 14).frame(height: 36).contentShape(Capsule())
          }.buttonStyle(.plain).accessibilityLabel("Open in Background Tab")
        }
        Button { activate([]) } label: {
          HStack(spacing: 8) {
            Text(actionTitle).fontWeight(.medium).foregroundStyle(PaletteStyle.ink)
            PaletteKeycap(symbol: "return")
          }.padding(.horizontal, 14).frame(height: 36).contentShape(Capsule())
        }.buttonStyle(.plain).disabled(selectedResult == nil)
      }
      .padding(.horizontal, 6).padding(.vertical, 4)
      .background(.ultraThinMaterial, in: Capsule())
      .overlay(Capsule().strokeBorder(PaletteStyle.ink.opacity(0.12)).allowsHitTesting(false))
    }
    .font(.system(size: 13)).foregroundStyle(PaletteStyle.secondary).lineLimit(1)
    .padding(.horizontal, 16).frame(height: 64)
  }

  private func sectionTitle(_ result: BrowserSearchResult) -> String {
    if result.id == "navigate" { return result.symbol == "magnifyingglass" ? "Search Web" : "Navigation" }
    if result.action == "tab" { return "Open Tabs" }
    return result.address == nil ? "Commands" : "History"
  }

  private func updateQuery(_ text: String) {
    query = text
    selectedIndex = 0
    // The SQLite query is already synchronous and limited to 14 rows. Updating
    // together avoids an empty list and an arrow/Return race during a debounce.
    searchRows = browser.search(text)
  }

  private func moveSelection(_ delta: Int) {
    guard !results.isEmpty else { return }
    selectedIndex = (selectedIndex + delta + results.count) % results.count
  }

  private func completeSelection() -> String? {
    guard let address = selectedResult?.address else { return nil }
    updateQuery(address)
    return address
  }

  private func activate(_ modifiers: NSEvent.ModifierFlags) {
    guard results.indices.contains(selectedIndex) else { return }
    let result = results[selectedIndex]
    browser.dismissCommandPalette()
    if result.action == "tab", let id = result.tabID, let windowID = result.windowID {
      if modifiers.contains(.command), let address = result.address, let url = URL(string: address) {
        if modifiers.contains(.option) { browser.onNewWindow?(url) }
        else { browser.addTab(url: url, select: modifiers.contains(.shift)) }
      } else if windowID == browser.windowID { browser.selectTab(id) }
      else { browser.onSelectTabInWindow?(windowID, id) }
    } else if let address = result.address, let url = URL(string: address) {
      if modifiers.contains([.command, .option]) { browser.onNewWindow?(url) }
      else if modifiers.contains(.command) { browser.addTab(url: url, select: modifiers.contains(.shift)) }
      else { browser.navigateFromPalette(url) }
    } else { perform(result.action) }
    if !browser.isCommandPalettePresented {
      browser.selectedWebTab?.webView.window?.makeFirstResponder(browser.selectedWebTab?.webView)
    }
  }

  private func perform(_ command: String) {
    switch command {
    case "newTab": browser.presentNewTabPalette()
    case "newWindow": browser.onNewWindow?(nil)
    case "history": browser.openNativeTab(.history)
    case "downloads": browser.openNativeTab(.downloads)
    case "settings": browser.openNativeTab(.settings)
    case "reload": browser.selectedWebTab?.webView.reload()
    case "back": browser.selectedWebTab?.webView.goBack()
    case "forward": browser.selectedWebTab?.webView.goForward()
    case "reopen": browser.reopenClosedTab()
    case "find": browser.showFind()
    case "inspector": browser.showWebInspector()
    case "quit": NSApp.terminate(nil)
    default: break
    }
  }

  private func dismiss() {
    browser.dismissCommandPalette()
    browser.selectedWebTab?.webView.window?.makeFirstResponder(browser.selectedWebTab?.webView)
  }
}

private struct PaletteShortcut: View {
  let shortcut: String
  var body: some View {
    HStack(spacing: 4) {
      ForEach(Array(shortcut.enumerated()), id: \.offset) { _, key in
        if key == "↵" { PaletteKeycap(symbol: "return") }
        else { PaletteKeycap(text: String(key)) }
      }
    }
  }
}

private struct PaletteResultRow: View {
  let result: BrowserSearchResult
  let selected: Bool
  let favicon: NSImage?
  let activate: () -> Void
  @State private var hovered = false

  // Native tabs have no URL, but their subtitle is still descriptive text.
  private var isCommand: Bool { result.action != "tab" && result.address == nil }

  var body: some View {
    Button(action: activate) {
      HStack(spacing: 12) {
        Group {
          if let favicon {
            Image(nsImage: favicon).resizable().scaledToFit().padding(3)
          } else {
            Image(systemName: result.symbol)
              .font(.system(size: 15)).foregroundStyle(PaletteStyle.secondary)
          }
        }.frame(width: PaletteStyle.iconSize, height: PaletteStyle.iconSize)
        VStack(alignment: .leading, spacing: 3) {
          Text(result.title).font(.system(size: 14, weight: .medium))
            .foregroundStyle(PaletteStyle.ink).lineLimit(1)
          if !isCommand {
            Text(result.subtitle).font(.system(size: 12))
              .foregroundStyle(PaletteStyle.secondary).lineLimit(1).truncationMode(.middle)
          }
        }
        Spacer(minLength: 8)
        if isCommand, !result.subtitle.isEmpty {
          PaletteShortcut(shortcut: result.subtitle)
        } else if selected {
          PaletteKeycap(symbol: "return")
        }
      }
      .padding(.horizontal, 12)
      .frame(height: isCommand ? 40 : 54)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(selected ? PaletteStyle.selection : hovered ? PaletteStyle.hover : .clear,
        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .focusable(false)
    .onHover { hovered = $0 }
    .accessibilityElement(children: .combine)
    .accessibilityLabel(result.title)
    .accessibilityValue(result.subtitle)
    .accessibilityAddTraits(selected ? [.isSelected] : [])
  }
}

/// Use the field editor's command handling so arrows/Tab/modified Return work
/// while typing, without global event monitors that capture website shortcuts.
private struct PaletteInput: NSViewRepresentable {
  @Binding var text: String
  let newTab: Bool
  let colorScheme: ColorScheme
  let submit: (NSEvent.ModifierFlags) -> Void
  let move: (Int) -> Void
  let complete: () -> String?
  let dismiss: () -> Void

  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeNSView(context: Context) -> PaletteTextField {
    let field = PaletteTextField()
    field.isBordered = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.usesSingleLineMode = true
    field.maximumNumberOfLines = 1
    field.lineBreakMode = .byClipping
    field.cell?.wraps = false
    field.cell?.isScrollable = true
    field.font = .systemFont(ofSize: 20)
    field.setAccessibilityLabel("Command Palette Input")
    field.delegate = context.coordinator
    field.submit = submit
    field.stringValue = text
    return field
  }
  func updateNSView(_ field: PaletteTextField, context: Context) {
    context.coordinator.parent = self
    field.submit = submit
    field.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
    field.textColor = .labelColor
    field.placeholderAttributedString = NSAttributedString(
      string: newTab ? "Search or enter a URL for a new tab…" : "Search tabs, history and commands…",
      attributes: [.font: NSFont.systemFont(ofSize: 20), .foregroundColor: NSColor.labelColor.withAlphaComponent(0.5)])
    if field.stringValue != text {
      field.stringValue = text
      if let editor = field.currentEditor() as? NSTextView, !editor.hasMarkedText() {
        editor.string = text
        editor.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
      }
    }
  }

  final class Coordinator: NSObject, NSTextFieldDelegate {
    var parent: PaletteInput
    init(_ parent: PaletteInput) { self.parent = parent }
    func controlTextDidChange(_ notification: Notification) {
      if let field = notification.object as? NSTextField { parent.text = field.stringValue }
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
      guard !textView.hasMarkedText() else { return false }
      switch NSStringFromSelector(selector) {
      case "insertNewline:": parent.submit(NSApp.currentEvent?.modifierFlags ?? [])
      case "moveDown:": parent.move(1)
      case "moveUp:": parent.move(-1)
      case "insertTab:":
        if let address = parent.complete() {
          control.stringValue = address
          textView.string = address
          textView.setSelectedRange(NSRange(location: (address as NSString).length, length: 0))
        }
      case "cancelOperation:": parent.dismiss()
      default: return false
      }
      return true
    }
  }
}

private final class PaletteTextField: NSTextField {
  var submit: ((NSEvent.ModifierFlags) -> Void)?
  private var didFocusInitially = false

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    guard window != nil, !didFocusInitially else { return }
    // Wait until SwiftUI has attached the field and the window can own focus.
    DispatchQueue.main.async { [weak self] in
      guard let self, let window = self.window, !self.didFocusInitially else { return }
      guard window.makeFirstResponder(self) else { return }
      self.didFocusInitially = true
      self.selectText(nil)
    }
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if [36, 76].contains(event.keyCode), event.modifierFlags.contains(.command),
      (currentEditor() as? NSTextView)?.hasMarkedText() != true {
      submit?(event.modifierFlags)
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
}
