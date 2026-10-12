import Browser
import SwiftUI

struct HistoryView: View {
  @ObservedObject var browser: BrowserStore

  var body: some View {
    NativePage(title: "History", symbol: "clock") {
      TextField("Search history", text: $browser.historyQuery)
        .textFieldStyle(.roundedBorder)
        .accessibilityLabel("Search history")
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
      Divider()
      if browser.historyEntries.isEmpty {
        ContentUnavailableView(
          browser.historyQuery.isEmpty ? "No History Yet" : "No Results",
          systemImage: "clock",
          description: Text(browser.historyQuery.isEmpty
            ? "Pages you visit will appear here." : "Try a different title or address.")
        ).frame(maxHeight: .infinity)
      } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(browser.historyEntries) { entry in
              Button { browser.openHistoryEntry(entry) } label: {
                VStack(alignment: .leading, spacing: 4) {
                  Text(entry.title).font(.callout.weight(.medium)).lineLimit(1)
                    .foregroundStyle(.primary)
                  Text(entry.url).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                  Text(entry.visitedAt, format: .dateTime.month().day().hour().minute())
                    .font(.caption2).foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .contextMenu {
                Button("Open in New Tab") { browser.openHistoryEntry(entry) }
                Button("Delete Visit", role: .destructive) { browser.removeHistoryEntry(entry) }
              }
              Divider().padding(.leading, 16)
            }
            if browser.hasMoreHistory {
              Button("Load More") { browser.loadMoreHistory() }
                .frame(maxWidth: .infinity).padding(12)
            }
          }
        }
      }
      Divider()
      HStack {
        Text("\(browser.historyEntries.count) visits shown").font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button("Clear History…") {
          browser.dialogs.present(.init(title: "Clear Browsing History?",
            message: "This deletes all recorded visits. Website cookies and data are kept.", symbol: "clock",
            primary: .init("clear", title: "Clear History", isDestructive: true),
            secondary: [.init("cancel", title: "Cancel")])) { response in
              if response.action == "clear" { browser.clearHistory() }
            }
        }
          .disabled(browser.historyEntries.isEmpty && browser.historyQuery.isEmpty)
      }.padding(12)
    }
    .background(.background)
  }
}
