import SwiftUI

/// Brand colors. Ash in dark mode, with a light counterpart for light mode.
enum Theme {
    static let window = adaptive(dark: 0x202225, light: 0xF4F5F7)
    static let card = adaptive(dark: 0x2B2E32, light: 0xFFFFFF)
    static let sidebar = adaptive(dark: 0x2B2E32, light: 0xE6E8EC)
    static let teal = adaptive(dark: 0x1D87A9, light: 0x1D87A9)
    static let selection = adaptive(dark: 0x166C88, light: 0x166C88)

    private static func adaptive(dark: Int, light: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }

    /// An SVG from the app bundle.
    static func image(_ name: String) -> NSImage {
        Bundle.main.url(forResource: name, withExtension: "svg").flatMap { NSImage(contentsOf: $0) } ?? NSImage()
    }
}
