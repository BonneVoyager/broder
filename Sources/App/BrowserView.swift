import AppKit
import Browser
import SwiftUI
import WebKit
import UniformTypeIdentifiers

struct BrowserView: View {
  @ObservedObject var browser: BrowserStore
  @State private var draggingTabID: UUID?
  @State private var titleBarControls: [CGRect] = []
  @State private var commandPressed = false
  @State private var tabFrames: [UUID: CGRect] = [:]
  @State private var tabBarFrame: CGRect = .zero
  @State private var hoveredTabID: UUID?
  @State private var previewTabID: UUID?
  @State private var thumbnail: NSImage?
  nonisolated private static let tabDragType = UTType(exportedAs: "org.libred.broder.tab")

  var body: some View {
    ZStack(alignment: .top) {
      VStack(spacing: 0) {
        HStack(spacing: 6) {
          Color.clear.frame(width: 76)
          ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
              HStack(spacing: 5) {
                ForEach(browser.tabs) { tab in
                  TabButton(tab: tab, selected: tab.id == browser.selectedID, commandPressed: commandPressed,
                    shortcutNumber: shortcutNumber(for: tab.id),
                    select: { if tab.id == browser.selectedID { browser.focusAddress() } else { browser.selectTab(tab.id) } },
                    close: { browser.closeTab(tab.id) },
                    closeOthers: { browser.closeOtherTabs(keeping: tab.id) },
                    moveToWindow: { browser.onMoveTabToWindow?(tab.id) },
                    hover: { hovering in
                      if hovering { hoveredTabID = tab.id }
                      else if hoveredTabID == tab.id { hoveredTabID = nil }
                    })
                    .titleBarControl()
                    .background(GeometryReader { geometry in
                      Color.clear.preference(key: TabFrames.self, value: [tab.id: geometry.frame(in: .named("TitleBar"))])
                    })
                    .id(tab.id)
                    .onDrag {
                      hoveredTabID = nil; previewTabID = nil
                      draggingTabID = tab.id
                      return Self.tabProvider(id: tab.id)
                    }
                    .onDrop(of: [Self.tabDragType], delegate: TabDropDelegate(
                      tabID: tab.id, browser: browser, draggingID: $draggingTabID))
                }
                Button { browser.presentNewTabPalette() } label: {
                  Image(systemName: "plus").frame(width: 24, height: 24)
                }.buttonStyle(.plain).help("New Tab (⌘T)").accessibilityLabel("New Tab")
                  .titleBarControl().id("new-tab-button")
              }.padding(.horizontal, 2)
            }
            .background(GeometryReader { geometry in
              Color.clear.preference(key: TabBarFrame.self, value: geometry.frame(in: .named("TitleBar")))
            })
            .onAppear {
              if let id = browser.selectedID {
                if id == browser.tabs.last?.id { proxy.scrollTo("new-tab-button", anchor: .trailing) }
                else { proxy.scrollTo(id) }
              }
            }
            .onChange(of: browser.selectedID) { _, id in
              if let id {
                if id == browser.tabs.last?.id { proxy.scrollTo("new-tab-button", anchor: .trailing) }
                else { proxy.scrollTo(id) }
              }
            }
          }
        }
        .padding(.trailing, 12)
        .frame(height: 32)
        .background(.bar)
        .coordinateSpace(name: "TitleBar")
        .overlay(WindowDragRegion(exclusions: titleBarControls, enabled: !browser.isCommandPalettePresented && !browser.isDialogPresented))
        .background(CommandKeyObserver(pressed: $commandPressed).allowsHitTesting(false))
        .background(TabBarMouseRegion(tabFrames: tabFrames, visibleTabRect: tabBarFrame,
          enabled: !browser.isCommandPalettePresented && !browser.isDialogPresented, closeTab: { id in
            hoveredTabID = nil; previewTabID = nil
            browser.closeTab(id)
          }))
        .onPreferenceChange(TitleBarControlFrames.self) { titleBarControls = $0 }
        .onPreferenceChange(TabFrames.self) { tabFrames = $0 }
        .onPreferenceChange(TabBarFrame.self) { tabBarFrame = $0 }
        Divider()
        ZStack {
          AttachedWebViews(browser: browser)
          if let tab = browser.selectedTab {
            switch tab.kind {
            case .web: TabPage(browser: browser, tab: tab).id(tab.id)
            case .history: HistoryView(browser: browser)
            case .downloads: DownloadsView(downloads: browser.downloads)
            case .settings: SettingsView(browser: browser)
            }
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      }.accessibilityHidden(browser.isDialogPresented)
      if browser.isCommandPalettePresented {
        Color.black.opacity(0.2).contentShape(Rectangle())
          .onTapGesture {
            browser.dismissCommandPalette()
            browser.selectedWebTab?.webView.window?.makeFirstResponder(browser.selectedWebTab?.webView)
          }
        GeometryReader { geometry in
          let top = min(84, geometry.size.height * 0.1)
          CommandPalette(browser: browser)
            .id(browser.paletteRequest)
            .frame(width: min(750, geometry.size.width - 48), height: min(475, geometry.size.height - top - 24))
            .frame(maxWidth: .infinity)
            .padding(.top, top)
        }
      }
      BrowserDialogsOverlay(browser: browser)
    }
    .overlay(alignment: .topLeading) {
      GeometryReader { geometry in
        if !browser.isCommandPalettePresented, !browser.isDialogPresented,
          let id = previewTabID, let tab = browser.tabs.first(where: { $0.id == id }), let rect = tabFrames[id] {
          TabPreview(tab: tab, thumbnail: thumbnail)
            .offset(x: min(max(8, rect.minX), max(8, geometry.size.width - 328)), y: 38)
        }
      }.allowsHitTesting(false)
    }
    .task(id: hoveredTabID) {
      previewTabID = nil; thumbnail = nil
      guard let id = hoveredTabID, let tab = browser.tabs.first(where: { $0.id == id }),
        tab.kind == .web, !tab.urlString.isEmpty, NSEvent.pressedMouseButtons == 0 else { return }
      do { try await Task.sleep(for: .milliseconds(550)) } catch { return }
      guard !Task.isCancelled else { return }
      thumbnail = tab.cachedPreview; previewTabID = id
      let image = await tab.requestPreview()
      guard !Task.isCancelled else { return }
      thumbnail = image
    }
    .ignoresSafeArea(.container, edges: .top)
    .frame(minWidth: 680, minHeight: 480)
  }

  private func shortcutNumber(for id: UUID) -> Int? {
    guard let index = browser.tabs.firstIndex(where: { $0.id == id }) else { return nil }
    if index < 8 { return index + 1 }
    return index == browser.tabs.count - 1 ? 9 : nil
  }

  nonisolated private static func tabProvider(id: UUID) -> NSItemProvider {
    let provider = NSItemProvider()
    let data = Data(id.uuidString.utf8)
    provider.registerDataRepresentation(forTypeIdentifier: tabDragType.identifier, visibility: .ownProcess) { completion in
      Task { @MainActor in completion(data, nil) }
      return nil
    }
    return provider
  }
}

private struct TitleBarControlFrames: PreferenceKey {
  static let defaultValue: [CGRect] = []
  static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) { value += nextValue() }
}

private struct TabFrames: PreferenceKey {
  static let defaultValue: [UUID: CGRect] = [:]
  static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
    value.merge(nextValue(), uniquingKeysWith: { _, new in new })
  }
}

private struct TabBarFrame: PreferenceKey {
  static let defaultValue: CGRect = .zero
  static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

private struct TabBarMouseRegion: NSViewRepresentable {
  let tabFrames: [UUID: CGRect]
  let visibleTabRect: CGRect
  let enabled: Bool
  let closeTab: (UUID) -> Void
  func makeNSView(context: Context) -> TabBarMouseView { TabBarMouseView() }
  func updateNSView(_ view: TabBarMouseView, context: Context) {
    view.tabFrames = tabFrames
    view.visibleTabRect = visibleTabRect
    view.enabled = enabled
    view.closeTab = closeTab
  }
  static func dismantleNSView(_ view: TabBarMouseView, coordinator: ()) { view.stop() }
}

private extension View {
  func titleBarControl() -> some View {
    background(GeometryReader { geometry in
      Color.clear.preference(key: TitleBarControlFrames.self, value: [geometry.frame(in: .named("TitleBar"))])
    })
  }
}

private struct WindowDragRegion: NSViewRepresentable {
  let exclusions: [CGRect]
  let enabled: Bool
  func makeNSView(context: Context) -> WindowDragView { WindowDragView() }
  func updateNSView(_ view: WindowDragView, context: Context) {
    view.exclusions = [CGRect(x: 0, y: 0, width: 76, height: 32)] + exclusions
    view.enabled = enabled
  }
}

private struct TabButton: View {
  @ObservedObject var tab: BrowserTab
  let selected: Bool
  let commandPressed: Bool
  let shortcutNumber: Int?
  let select: () -> Void
  let close: () -> Void
  let closeOthers: () -> Void
  let moveToWindow: () -> Void
  let hover: (Bool) -> Void
  @State private var hovering = false

  var body: some View {
    HStack(spacing: 5) {
      ZStack {
        if commandPressed, let shortcutNumber {
          Text(String(shortcutNumber)).font(.system(size: 9, weight: .medium, design: .monospaced))
            .frame(width: 14, height: 14)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.primary.opacity(0.3)))
            .allowsHitTesting(false)
        } else if hovering {
          Button {
            if NSEvent.modifierFlags.contains(.option) { closeOthers() } else { close() }
          } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).frame(width: 18, height: 24) }
            .buttonStyle(.plain).accessibilityLabel("Close \(tab.title)")
        } else if tab.isLoading {
          ProgressView().controlSize(.mini).frame(width: 12, height: 12)
        } else if let icon = tab.favicon, tab.kind == .web {
          Image(nsImage: icon).resizable().frame(width: 14, height: 14).allowsHitTesting(false)
        } else {
          Image(systemName: tab.kind == .web ? (tab.urlString.isEmpty ? "plus.square" : "globe")
            : tab.kind == .history ? "clock" : tab.kind == .downloads ? "arrow.down.circle" : "gearshape")
            .foregroundStyle(.secondary).allowsHitTesting(false)
        }
      }.frame(width: 18, height: 24)
      Button(action: select) {
        Text(tab.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
          .frame(height: 24).contentShape(Rectangle())
      }.buttonStyle(.plain)
    }
    .font(.system(size: 11, weight: .medium))
    .padding(.horizontal, 8)
    .frame(width: 154, height: 24)
    .background(Color(nsColor: .controlBackgroundColor).opacity(selected ? 1 : 0.35),
      in: RoundedRectangle(cornerRadius: 6))
    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(selected ? 0.14 : 0.06)))
    .onHover { hovering = $0; hover($0) }
    .contextMenu {
      Button("Move Tab to New Window", action: moveToWindow)
      Button("Close Tab", action: close)
      Button("Close Other Tabs", action: closeOthers)
      Divider()
      Button("Copy Address") {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(tab.urlString, forType: .string)
      }.disabled(tab.urlString.isEmpty)
    }
  }
}

private struct TabPreview: View {
  @ObservedObject var tab: BrowserTab
  let thumbnail: NSImage?
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let thumbnail {
        Image(nsImage: thumbnail).resizable().scaledToFill()
          .frame(width: 320, height: 180, alignment: .top).clipped()
      }
      VStack(alignment: .leading, spacing: 6) {
        Text(tab.title).font(.system(size: 13, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
        Text(tab.urlString).font(.system(size: 11)).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }.padding(12)
    }.frame(width: 320)
      .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
      .clipShape(RoundedRectangle(cornerRadius: 9))
      .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.12)))
      .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
  }
}

/// Observe modifier state only in this app; never consume website key events.
private struct CommandKeyObserver: NSViewRepresentable {
  @Binding var pressed: Bool
  func makeNSView(context: Context) -> ObserverView { ObserverView() }
  func updateNSView(_ view: ObserverView, context: Context) { view.changed = { pressed = $0 } }
  static func dismantleNSView(_ view: ObserverView, coordinator: ()) { view.stop() }
  final class ObserverView: NSView {
    var changed: ((Bool) -> Void)?
    private var monitor: Any?
    private var resignObserver: NSObjectProtocol?
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      stop()
      guard window != nil else { return }
      monitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
        if self?.window?.isKeyWindow == true { self?.changed?(event.modifierFlags.contains(.command)) }
        return event
      }
      resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification,
        object: window, queue: .main) { [weak self] _ in
          MainActor.assumeIsolated { self?.changed?(false) }
        }
    }
    func stop() {
      if let monitor { NSEvent.removeMonitor(monitor) }
      if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
      monitor = nil; resignObserver = nil
    }
  }
}

private struct TabDropDelegate: DropDelegate {
  let tabID: UUID
  let browser: BrowserStore
  @Binding var draggingID: UUID?
  func validateDrop(info: DropInfo) -> Bool { draggingID != nil }
  func dropEntered(info: DropInfo) {
    guard let draggingID, draggingID != tabID else { return }
    withAnimation(.easeOut(duration: 0.15)) { browser.reorderTab(draggingID, to: tabID) }
  }
  func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
  func performDrop(info: DropInfo) -> Bool { draggingID = nil; return true }
}

private struct TabPage: View {
  @ObservedObject var browser: BrowserStore
  @ObservedObject var tab: BrowserTab
  @State private var findPresented = false
  @State private var findQuery = ""
  @State private var findMessage = ""
  @FocusState private var findFocused: Bool

  var body: some View {
    ZStack(alignment: .topTrailing) {
      if tab.urlString.isEmpty && !tab.isLoading {
        VStack(spacing: 12) {
          Image(systemName: "command").font(.system(size: 42, weight: .ultraLight)).foregroundStyle(.secondary)
          Text("Where to?").font(.title2.weight(.medium))
          Button("Search or Enter Address  ⌘L") { browser.focusAddress() }
            .buttonStyle(.plain).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Color(nsColor: .windowBackgroundColor))
      }
      VStack(spacing: 0) {
        GeometryReader { geometry in
          Rectangle().fill(tab.isLoading ? Color.accentColor : Color.clear)
            .frame(width: geometry.size.width * tab.progress)
        }.frame(height: tab.isLoading ? 2 : 0)
        if let message = tab.errorMessage {
          HStack {
            Image(systemName: "exclamationmark.triangle")
            Text(message).lineLimit(2)
            Spacer()
            Button("Reload") { tab.webView.reload() }
          }.padding(12).background(Color.orange.opacity(0.12))
        }
        Spacer(minLength: 0)
      }
      if findPresented {
        HStack(spacing: 10) {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField("Find on this page", text: $findQuery).textFieldStyle(.plain)
            .focused($findFocused).accessibilityLabel("Find on this page")
            .onChange(of: findQuery) { _, _ in find() }
            .onSubmit { find(backwards: NSEvent.modifierFlags.contains(.shift)) }
          Text(findMessage).font(.caption).foregroundStyle(.secondary)
          Button { find(backwards: true) } label: { Image(systemName: "chevron.up") }
            .accessibilityLabel("Previous match")
          Button { find() } label: { Image(systemName: "chevron.down") }
            .accessibilityLabel("Next match")
          Button { dismissFind() } label: { Image(systemName: "xmark") }
            .accessibilityLabel("Close Find")
        }
        .buttonStyle(.plain)
        .padding(12).frame(width: 380)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        .padding(12)
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
    .task {
      await Task.yield()
      if browser.selectedID == tab.id, !browser.isCommandPalettePresented, !findPresented {
        tab.webView.window?.makeFirstResponder(tab.webView)
      }
    }
    .onChange(of: browser.findRequest) { _, _ in findPresented = true; findFocused = true }
    .onChange(of: browser.findNextRequest) { _, _ in
      if findQuery.isEmpty { findPresented = true; findFocused = true }
      else { find(backwards: browser.findBackwards) }
    }
    .onExitCommand { dismissFind() }
  }

  private func find(backwards: Bool = false) {
    guard !findQuery.isEmpty else { findMessage = ""; return }
    let configuration = WKFindConfiguration()
    configuration.backwards = backwards
    configuration.caseSensitive = false
    configuration.wraps = true
    let query = findQuery
    tab.webView.find(query, configuration: configuration) { result in
      if query == findQuery { findMessage = result.matchFound ? "" : "No matches" }
    }
  }

  private func dismissFind() {
    findPresented = false
    findFocused = false
    tab.webView.window?.makeFirstResponder(tab.webView)
  }
}

private struct AttachedWebViews: NSViewRepresentable {
  @ObservedObject var browser: BrowserStore
  func makeNSView(context: Context) -> TabWebViewContainer { TabWebViewContainer() }
  func updateNSView(_ view: TabWebViewContainer, context: Context) {
    view.update(tabs: browser.attachedWebTabs, selectedID: browser.selectedID)
  }
  static func dismantleNSView(_ view: TabWebViewContainer, coordinator: ()) {
    view.update(tabs: [], selectedID: nil)
  }
}
