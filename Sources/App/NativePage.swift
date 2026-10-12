import SwiftUI

struct NativePage<Content: View>: View {
  let title: String
  let symbol: String
  @ViewBuilder let content: () -> Content

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Image(systemName: symbol).font(.title2).foregroundStyle(.secondary)
        Text(title).font(.title2.weight(.semibold))
        Spacer()
      }.padding(24)
      content()
    }
    .frame(maxWidth: 960, maxHeight: .infinity)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color(nsColor: .windowBackgroundColor))
  }
}
