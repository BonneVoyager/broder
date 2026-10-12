import AppKit
import SwiftUI

// Design references: Tinycast's Theme, AppRow and KeyCapChip, and Droidective's
// PaletteWindowView. Keep the implementation native to Broder; no dependencies.
enum PaletteStyle {
  static let cornerRadius: CGFloat = 26
  static let iconSize: CGFloat = 24
  static let ink = Color(nsColor: .labelColor)
  static let secondary = ink.opacity(0.65)
  static let selection = ink.opacity(0.10)
  static let hover = ink.opacity(0.05)
}

private struct PaletteBackdrop: NSViewRepresentable {
  let colorScheme: ColorScheme
  func makeNSView(context: Context) -> NSVisualEffectView {
    let view = NSVisualEffectView()
    view.material = .hudWindow
    // This palette lives over a WebKit page inside the browser window.
    view.blendingMode = .withinWindow
    view.state = .active
    return view
  }
  func updateNSView(_ view: NSVisualEffectView, context: Context) {
    view.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
  }
}

struct PaletteKeycap: View {
  private let text: String?
  private let symbol: String?

  init(text: String) { self.text = text; symbol = nil }
  init(symbol: String) { text = nil; self.symbol = symbol }

  var body: some View {
    Group {
      if let symbol {
        Image(systemName: symbol).font(.system(size: 11, weight: .medium))
      } else if let text {
        Text(text).font(.system(size: 11, weight: .medium, design: .monospaced))
      }
    }
      .foregroundStyle(PaletteStyle.secondary)
      .padding(.horizontal, text == nil ? 0 : 5).frame(minWidth: 22, minHeight: 22)
      .background(PaletteStyle.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(PaletteStyle.ink.opacity(0.16)))
      .accessibilityHidden(true)
  }
}

private struct PaletteSurface: ViewModifier {
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  func body(content: Content) -> some View {
    content
      .foregroundStyle(PaletteStyle.ink)
      .background {
        if reduceTransparency { Color(nsColor: .windowBackgroundColor) }
        else {
          (colorScheme == .dark ? Color.black.opacity(0.50) : Color.white.opacity(0.70))
            .background(PaletteBackdrop(colorScheme: colorScheme))
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: PaletteStyle.cornerRadius, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: PaletteStyle.cornerRadius, style: .continuous)
          .strokeBorder(PaletteStyle.ink.opacity(0.12)).allowsHitTesting(false)
      }
      .shadow(color: .black.opacity(0.25), radius: 30, y: 14)
  }
}

extension View {
  func paletteSurface() -> some View { modifier(PaletteSurface()) }
}
