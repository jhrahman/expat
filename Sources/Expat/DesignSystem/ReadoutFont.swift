import SwiftUI

/// The lettering of a menu bar item: family, size, weight, slant and color. Digits always keep one width,
/// so a changing figure does not shift.
struct ReadoutFont: Equatable {
    enum Weight: String, CaseIterable, Identifiable {
        case light, regular, medium, semibold, bold, heavy
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        var value: NSFont.Weight {
            switch self {
            case .light: return .light
            case .regular: return .regular
            case .medium: return .medium
            case .semibold: return .semibold
            case .bold: return .bold
            case .heavy: return .heavy
            }
        }
        /// NSFontManager's 0 to 15 scale, for installed families.
        var managerValue: Int { [.light: 3, .regular: 5, .medium: 6, .semibold: 8, .bold: 9, .heavy: 11][self]! }
    }

    /// The system's own designs; any other family name is an installed font.
    static let designs = ["System", "Rounded", "Monospaced", "Serif"]
    static let sizes = 8.0...16.0

    var family = "System"
    /// Points, for a figure on one line; stacked lines are drawn smaller in proportion.
    var size = 12.0
    var weight = Weight.medium
    var italic = false
    /// "#RRGGBB", or empty to follow the menu bar.
    var color = ""

    /// The font at a given drawn size.
    func font(_ points: CGFloat) -> NSFont {
        var font: NSFont
        if Self.designs.contains(family) {
            font = .systemFont(ofSize: points, weight: weight.value)
            let design: NSFontDescriptor.SystemDesign = family == "Rounded" ? .rounded : family == "Monospaced" ? .monospaced
                : family == "Serif" ? .serif : .default
            if let designed = font.fontDescriptor.withDesign(design), let next = NSFont(descriptor: designed, size: points) { font = next }
        } else {
            font = NSFontManager.shared.font(withFamily: family, traits: [], weight: weight.managerValue, size: points)
                ?? .systemFont(ofSize: points, weight: weight.value)
        }
        if italic {
            let slanted = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.italic))
            // Fonts without an italic of their own are leaned by hand.
            if let next = NSFont(descriptor: slanted, size: points), next.fontDescriptor.symbolicTraits.contains(.italic) {
                font = next
            } else {
                // The descriptor already carries the size: only the slant goes in the matrix.
                let lean = AffineTransform(m11: 1, m12: 0, m21: 0.2, m22: 1, tX: 0, tY: 0)
                font = NSFont(descriptor: font.fontDescriptor, textTransform: lean) ?? font
            }
        }
        let steady = font.fontDescriptor.addingAttributes([.featureSettings: [[
            NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
            NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector,
        ]]])
        return NSFont(descriptor: steady, size: italic ? 0 : points) ?? font
    }

    var textColor: NSColor? { NSColor(hex: color) }

    var stored: [String: Any] {
        ["family": family, "size": size, "weight": weight.rawValue, "italic": italic, "color": color]
    }

    init() {}

    init(stored: [String: Any]?) {
        guard let stored else { return }
        family = stored["family"] as? String ?? family
        size = min(max(stored["size"] as? Double ?? size, Self.sizes.lowerBound), Self.sizes.upperBound)
        weight = (stored["weight"] as? String).flatMap(Weight.init) ?? weight
        italic = stored["italic"] as? Bool ?? italic
        color = stored["color"] as? String ?? color
    }
}

extension NSColor {
    /// "#RRGGBB" in sRGB; nil for anything else.
    convenience init?(hex: String) {
        let digits = hex.drop { $0 == "#" }
        guard hex.hasPrefix("#"), digits.count == 6, let value = Int(digits, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    var hexString: String {
        guard let c = usingColorSpace(.sRGB) else { return "" }
        let byte = { (v: CGFloat) in Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }
}

/// The font rows on a monitor's settings page.
struct ReadoutFontRows: View {
    @Binding var font: ReadoutFont

    /// Listed once: there can be hundreds.
    private static let installed = NSFontManager.shared.availableFontFamilies

    var body: some View {
        SettingRow("Font", "") {
            Picker("Font", selection: $font.family) {
                ForEach(ReadoutFont.designs, id: \.self) { Text($0).tag($0) }
                Divider()
                ForEach(Self.installed, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden().controlSize(.small).frame(width: 190)
        }
        Divider()
        SettingRow("Font size", "Stacked lines are drawn smaller to fit the menu bar") {
            HStack(spacing: 6) {
                Text("\(Int(font.size)) pt").monospacedDigit()
                Stepper("Font size", value: $font.size, in: ReadoutFont.sizes, step: 1).labelsHidden()
            }
        }
        Divider()
        SettingRow("Weight", "") {
            HStack {
                Picker("Weight", selection: $font.weight) {
                    ForEach(ReadoutFont.Weight.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().controlSize(.small).fixedSize()
                Toggle("Italic", isOn: $font.italic)
            }
        }
        Divider()
        SettingRow("Text color", font.color.isEmpty ? "Follows the menu bar" : font.color) {
            HStack {
                if !font.color.isEmpty { Button("Automatic") { font.color = "" }.controlSize(.small) }
                ColorPicker("Text color", selection: Binding(
                    get: { Color(nsColor: font.textColor ?? .labelColor) },
                    set: { font.color = NSColor($0).hexString }), supportsOpacity: false)
                    .labelsHidden()
            }
        }
        if font != ReadoutFont() {
            Divider()
            SettingRow("Lettering", "") { Button("Reset") { font = ReadoutFont() } }
        }
    }
}
