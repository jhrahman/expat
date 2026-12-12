import Foundation

/// Writing a color down. Pure, so it can be tested.
enum ColorRules {
    struct RGB: Equatable {
        /// 0 to 1, in sRGB.
        var red, green, blue: Double
    }

    enum Format: String, CaseIterable, Identifiable {
        case hex, rgb, hsl, swiftUI
        var id: String { rawValue }
        var label: String { self == .swiftUI ? "SwiftUI" : rawValue.uppercased() }
    }

    static func text(_ color: RGB, _ format: Format, uppercase: Bool = true) -> String {
        let byte = { (v: Double) in Int((min(max(v, 0), 1) * 255).rounded()) }
        switch format {
        case .hex:
            return String(format: uppercase ? "#%02X%02X%02X" : "#%02x%02x%02x", byte(color.red), byte(color.green), byte(color.blue))
        case .rgb:
            return "rgb(\(byte(color.red)), \(byte(color.green)), \(byte(color.blue)))"
        case .hsl:
            let (h, s, l) = hsl(color)
            return "hsl(\(Int(h.rounded()) % 360), \(Int((s * 100).rounded()))%, \(Int((l * 100).rounded()))%)"
        case .swiftUI:
            return String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)", color.red, color.green, color.blue)
        }
    }

    /// Hue in degrees, saturation and lightness 0 to 1.
    static func hsl(_ c: RGB) -> (h: Double, s: Double, l: Double) {
        let high = max(c.red, c.green, c.blue), low = min(c.red, c.green, c.blue)
        let light = (high + low) / 2, spread = high - low
        guard spread > 0.000_01 else { return (0, 0, light) }
        let saturation = spread / (1 - abs(2 * light - 1))
        var hue: Double
        if high == c.red { hue = (c.green - c.blue) / spread }
        else if high == c.green { hue = (c.blue - c.red) / spread + 2 }
        else { hue = (c.red - c.green) / spread + 4 }
        hue *= 60
        return (hue < 0 ? hue + 360 : hue, min(saturation, 1), light)
    }

    /// "#RRGGBB" back into a color, for the history.
    static func parse(_ hex: String) -> RGB? {
        let digits = hex.drop { $0 == "#" }
        guard digits.count == 6, let value = Int(digits, radix: 16) else { return nil }
        return RGB(red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}
