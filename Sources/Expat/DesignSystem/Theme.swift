import SwiftUI

/// Brand colors. Ash in dark mode, with a light counterpart for light mode.
enum Theme {
    static let window = adaptive(dark: 0x202225, light: 0xF4F5F7)
    static let card = adaptive(dark: 0x2B2E32, light: 0xFFFFFF)
    static let sidebar = adaptive(dark: 0x2B2E32, light: 0xE6E8EC)
    /// The blue of the icons.
    static let accent = adaptive(dark: 0x2F7FEE, light: 0x2F7FEE)
    static let selection = adaptive(dark: 0x2563C9, light: 0x2563C9)

    private static func adaptive(dark: Int, light: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }

    private static var images: [String: NSImage] = [:]

    /// A PNG or SVG from the app bundle, read once: views ask again on every redraw. Main thread.
    static func image(_ name: String) -> NSImage {
        if let found = images[name] { return found }
        let url = ["png", "svg"].lazy.compactMap { Bundle.main.url(forResource: name, withExtension: $0) }.first
        let image = url.flatMap { NSImage(contentsOf: $0) } ?? NSImage()
        images[name] = image
        return image
    }
}
