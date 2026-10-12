import AppKit
import Browser
import SwiftUI

struct SettingsView: View {
  let browser: BrowserStore
  @ObservedObject private var permissions: PermissionStore
  @ObservedObject private var downloads: DownloadStore
  @ObservedObject private var blocker: AdBlockStore
  @ObservedObject private var zoom: ZoomStore
  @ObservedObject private var linkHandlers: LinkHandlerStore
  @ObservedObject private var passkeys: PasskeyAccess

  init(browser: BrowserStore) {
    self.browser = browser
    permissions = browser.permissions
    downloads = browser.downloads
    blocker = browser.blocker
    zoom = browser.zoom
    linkHandlers = browser.linkHandlers
    passkeys = browser.passkeys
  }

  var body: some View {
    NativePage(title: "Settings", symbol: "gearshape") {
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          GroupBox("Passkeys") {
            VStack(alignment: .leading, spacing: 12) {
              switch passkeys.state {
              case .unavailable:
                Text("This build can’t use saved passkeys.")
              case .notDetermined:
                Text("Allow Broder to use your saved passkeys to sign in to websites.")
                Button("Allow Passkey Access…") { passkeys.requestAccess() }
                  .disabled(passkeys.isRequesting)
              case .authorized:
                Label("Passkey access allowed", systemImage: "checkmark.circle")
              case .denied:
                Text("Passkey access is blocked. You can allow Broder in Privacy & Security → Passkeys Access for Web Browsers.")
                Button("Open Privacy & Security") {
                  NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security")!)
                }
              }
              if passkeys.isRequesting {
                HStack { ProgressView().controlSize(.small); Text("Waiting for macOS…") }
              }
              Text("macOS and your selected credential provider manage your passkeys and authentication.")
                .font(.callout).foregroundStyle(.secondary)
            }.padding(12)
          }

          GroupBox("Zoom") {
            VStack(alignment: .leading, spacing: 12) {
              HStack {
                Text("Default zoom")
                Spacer()
                zoomPicker("Default zoom", value: Binding(get: { zoom.defaultLevel }, set: { zoom.setDefaultLevel($0) }))
              }
              Text("Use ⌘ + scroll or ⌘+/⌘− to zoom. Changes are remembered for each website.")
                .font(.callout).foregroundStyle(.secondary)
              if !zoom.origins.isEmpty {
                Divider()
                Text("Website zoom levels").font(.headline)
                ForEach(zoom.origins, id: \.self) { origin in
                  HStack {
                    Text(origin).lineLimit(1).textSelection(.enabled)
                    Spacer()
                    zoomPicker(origin, value: Binding(
                      get: { zoom.level(forOrigin: origin) },
                      set: { zoom.setLevel($0, forOrigin: origin) }
                    ))
                    Button("Reset") { zoom.remove(origin: origin) }.help("Use the default zoom for this website")
                  }
                }
              }
              if let error = zoom.errorMessage { Text(error).foregroundStyle(.red) }
            }.padding(12)
          }

          GroupBox("Links to Apps") {
            VStack(alignment: .leading, spacing: 12) {
              Text("Ask before opening links in registered apps. Links opened in a new tab stay in Broder.")
                .font(.callout).foregroundStyle(.secondary)
              ForEach(linkHandlers.preferences) { preference in
                HStack {
                  VStack(alignment: .leading, spacing: 3) {
                    Text(preference.scope).lineLimit(1)
                    Text("\(preference.appName) · \(preference.decision.title)").font(.caption).foregroundStyle(.secondary)
                  }
                  Spacer()
                  Button("Reset") { linkHandlers.reset(scope: preference.scope) }
                }
              }
              if let error = linkHandlers.errorMessage { Text(error).foregroundStyle(.red) }
            }.padding(12)
          }

          GroupBox("Ad Blocking") {
            VStack(alignment: .leading, spacing: 12) {
              HStack {
                Toggle("Enable EasyList", isOn: Binding(get: { blocker.enabled }, set: { blocker.setEnabled($0) }))
                  .disabled(!blocker.isInstalled)
                Spacer()
                Button(blocker.isInstalled ? "Update EasyList" : "Install EasyList") {
                  Task { await blocker.updateManually() }
                }.disabled(blocker.isUpdating)
              }
              if blocker.isUpdating {
                HStack { ProgressView().controlSize(.small); Text(blocker.statusMessage ?? "Updating…") }
              }
              if let date = blocker.updatedAt {
                Text("\(blocker.ruleCount.formatted()) rules · Updated \(date.formatted(date: .abbreviated, time: .shortened))")
                  .font(.caption).foregroundStyle(.secondary)
              }
              Text("Install and update manually here. Changes apply when pages are reloaded.")
                .font(.callout).foregroundStyle(.secondary)
              if let error = blocker.errorMessage { Text(error).font(.callout).foregroundStyle(.red) }
            }.padding(12)
          }

          GroupBox("Website Permissions") {
            VStack(alignment: .leading, spacing: 16) {
              Text("Default permissions for websites").font(.headline)
              ForEach(PermissionKind.allCases, id: \.self) { kind in
                permissionPicker(kind, origin: nil)
              }
              Text("macOS may also ask for access. Manage system permissions in Privacy & Security.")
                .font(.callout).foregroundStyle(.secondary)
              Button("Open Privacy & Security") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security")!)
              }
              if !permissions.origins.isEmpty {
                Divider()
                Text("Website Overrides").font(.headline)
                ForEach(permissions.origins, id: \.self) { origin in
                  VStack(alignment: .leading, spacing: 10) {
                    HStack {
                      Text(origin).font(.headline).textSelection(.enabled)
                      Spacer()
                      Button("Reset") { permissions.remove(origin: origin) }
                    }
                    ForEach(PermissionKind.allCases, id: \.self) { kind in
                      permissionPicker(kind, origin: origin)
                    }
                  }
                  Divider()
                }
              }
              if let error = permissions.errorMessage { Text(error).foregroundStyle(.red) }
            }.padding(12)
          }

          GroupBox("Downloads") {
            HStack {
              VStack(alignment: .leading, spacing: 6) {
                Text("Save files to").font(.headline)
                Text(downloads.directory.path).foregroundStyle(.secondary).textSelection(.enabled)
              }
              Spacer()
              Button("Choose Folder…") {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                panel.canCreateDirectories = true
                panel.directoryURL = downloads.directory
                if panel.runModal() == .OK, let url = panel.url { downloads.setDirectory(url) }
              }
            }.padding(12)
          }

          GroupBox("Browser Data") {
            HStack {
              Text("History, permissions, and download records are saved on this Mac.")
                .font(.callout).foregroundStyle(.secondary)
              Spacer()
              Button("Show Profile Folder") { NSWorkspace.shared.open(browser.profile.directory) }
            }.padding(12)
          }
        }.padding(.horizontal, 24).padding(.bottom, 24)
      }
    }
  }

  private func permissionPicker(_ kind: PermissionKind, origin: String?) -> some View {
    HStack {
      Label(kind.title, systemImage: kind.symbol)
      Spacer()
      Picker(kind.title, selection: Binding(
        get: { origin.map { permissions.decision(for: kind, origin: $0) } ?? permissions.defaultDecision(for: kind) },
        set: { permissions.set($0, for: kind, origin: origin) }
      )) {
        ForEach(PermissionDecision.allCases, id: \.self) { Text($0.title).tag($0) }
      }
      .labelsHidden()
      .frame(width: 130)
      .accessibilityLabel("\(origin ?? "Default") \(kind.title)")
    }
  }

  private func zoomPicker(_ label: String, value: Binding<Double>) -> some View {
    let current = Int((value.wrappedValue * 100).rounded())
    let percentages = Array(Set([50, 67, 75, 80, 90, 100, 110, 125, 150, 175, 200, 250, 300, current])).sorted()
    return Picker(label, selection: value) {
      ForEach(percentages, id: \.self) { percent in Text("\(percent)%").tag(Double(percent) / 100) }
    }.labelsHidden().frame(width: 100).accessibilityLabel("\(label) zoom")
  }
}
