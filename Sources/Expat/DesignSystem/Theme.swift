import SwiftUI

/// Brand colors. Graphite in dark mode, a neutral light grey in light mode, with the icon's blue as the accent.
enum Theme {
    static let window = adaptive(dark: 0x1B1C1E, light: 0xF4F4F3)
    static let card = adaptive(dark: 0x27292C, light: 0xFFFFFF)
    static let sidebar = adaptive(dark: 0x232426, light: 0xE9E9E7)
    /// A fine line around cards and fields.
    static let hairline = adaptive(dark: 0x33363A, light: 0xE0E0DD)
    /// Under the pointer, or a search result that is selected.
    static let hover = adaptive(dark: 0x2F3236, light: 0xDCDCD9)
    static let radius: CGFloat = 10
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
