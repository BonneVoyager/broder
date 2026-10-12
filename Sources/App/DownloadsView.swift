import AppKit
import Browser
import SwiftUI

struct DownloadsView: View {
  @ObservedObject var downloads: DownloadStore

  var body: some View {
    NativePage(title: "Downloads", symbol: "arrow.down.circle") {
      HStack {
        Text(downloads.directory.path).font(.callout).foregroundStyle(.secondary).lineLimit(1)
        Spacer()
        Button("Show Folder") { NSWorkspace.shared.open(downloads.directory) }
        Button("Clear Finished") { downloads.clearFinished() }
      }.padding(.horizontal, 24).padding(.bottom, 16)
      Divider()
      if downloads.items.isEmpty {
        ContentUnavailableView("No Downloads", systemImage: "arrow.down.circle",
          description: Text("Files you download will appear here."))
          .frame(maxHeight: .infinity)
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(downloads.items) { item in
              DownloadRow(item: item, downloads: downloads)
              Divider().padding(.leading, 24)
            }
          }
        }
      }
      if let error = downloads.errorMessage {
        Text(error).foregroundStyle(.red).padding(16)
      }
    }
  }
}

private struct DownloadRow: View {
  @ObservedObject var item: DownloadItem
  let downloads: DownloadStore

  var body: some View {
    HStack(spacing: 16) {
      Image(systemName: item.status == .completed ? "doc" : "arrow.down.doc")
        .font(.title2).foregroundStyle(.secondary).frame(width: 32)
      VStack(alignment: .leading, spacing: 6) {
        Text(item.name.isEmpty ? "Download" : item.name).font(.headline).lineLimit(1)
        if item.status == .downloading {
          if item.totalBytes > 0 { ProgressView(value: item.fractionCompleted) }
          else { ProgressView().progressViewStyle(.linear) }
          Text("\(bytes(item.receivedBytes))\(item.totalBytes > 0 ? " of \(bytes(item.totalBytes))" : "")")
            .font(.caption).foregroundStyle(.secondary)
        } else {
          Text(item.errorMessage ?? item.status.title)
            .font(.caption).foregroundStyle(item.status == .failed ? .red : .secondary)
        }
        if let source = item.source?.host {
          Text(source).font(.caption).foregroundStyle(.tertiary)
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
      if item.status == .downloading {
        Button("Cancel") { downloads.cancel(item) }
      } else {
        if item.status == .completed, let destination = item.destination {
          Button("Open") {
            if !NSWorkspace.shared.open(destination) { downloads.errorMessage = "This file couldn't be opened. It may have been moved or deleted." }
          }
          Button { NSWorkspace.shared.activateFileViewerSelecting([destination]) } label: {
            Image(systemName: "magnifyingglass")
          }.help("Show in Finder").accessibilityLabel("Show \(item.name) in Finder")
        }
        if item.canRetry { Button("Retry") { downloads.retry(item) } }
        Button { downloads.remove(item) } label: { Image(systemName: "xmark") }
          .buttonStyle(.plain).help("Remove from list").accessibilityLabel("Remove \(item.name)")
      }
    }.padding(24)
  }

  private func bytes(_ count: Int64) -> String { ByteCountFormatter.string(fromByteCount: count, countStyle: .file) }
}
