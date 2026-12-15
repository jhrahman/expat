import SwiftUI

/// A plate behind a menu bar item: none, so it sits on the menu bar as it is, or a solid color with a shape and
/// a see-through amount. Pure drawing choices, shared by the monitors.
struct ReadoutBackground: Equatable {
    enum Preset: String, CaseIterable, Identifiable {
        case none, black, white, graphite, blue, green, orange, red, purple, custom
        var id: String { rawValue }
        var label: String { self == .none ? "Transparent" : rawValue.capitalized }
    }

    enum Shape: String, CaseIterable, Identifiable {
        case rounded, capsule, square
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    var preset = Preset.none
    /// "#RRGGBB", used when the preset is custom.
    var custom = "#2F7FEE"
    /// 1 is solid.
    var opacity = 1.0
    var shape = Shape.rounded

    static let opacities = 0.2...1.0

    var isFilled: Bool { preset != .none }

    /// The plate's color without its see-through amount.
    var base: NSColor {
        switch preset {
        case .none: return .clear
        case .black: return NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        case .white: return NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        case .graphite: return NSColor(srgbRed: 0.17, green: 0.18, blue: 0.20, alpha: 1)
        case .blue: return NSColor(srgbRed: 0.18, green: 0.50, blue: 0.93, alpha: 1)
        case .green: return NSColor(srgbRed: 0.20, green: 0.66, blue: 0.33, alpha: 1)
        case .orange: return NSColor(srgbRed: 0.96, green: 0.55, blue: 0.10, alpha: 1)
        case .red: return NSColor(srgbRed: 0.88, green: 0.24, blue: 0.22, alpha: 1)
        case .purple: return NSColor(srgbRed: 0.60, green: 0.36, blue: 0.86, alpha: 1)
        case .custom: return NSColor(hex: custom) ?? NSColor(srgbRed: 0.18, green: 0.50, blue: 0.93, alpha: 1)
        }
    }

    var fill: NSColor { base.withAlphaComponent(CGFloat(min(max(opacity, Self.opacities.lowerBound), 1))) }

    /// Lettering that can be read on the plate: dark on light colors, light on dark ones. A mostly see-through
    /// plate lets the menu bar decide, as it would without one.
    var ink: NSColor {
        guard isFilled, opacity >= 0.55 else { return .labelColor }
        return Self.isLight(base) ? NSColor(srgbRed: 0.06, green: 0.06, blue: 0.07, alpha: 1) : .white
    }

    /// Whether dark lettering reads better on this color (relative luminance above the middle).
    static func isLight(_ color: NSColor) -> Bool {
        guard let c = color.usingColorSpace(.sRGB) else { return false }
        func linear(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
        return luminance > 0.36
    }

    func path(in rect: NSRect) -> NSBezierPath {
        switch shape {
        case .square: return NSBezierPath(rect: rect)
        case .rounded: return NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)
        case .capsule: return NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        }
    }

    /// Room around the item for the plate.
    var padding: CGFloat { isFilled ? (shape == .capsule ? 8 : 6) : 0 }

    var stored: [String: Any] {
        ["preset": preset.rawValue, "custom": custom, "opacity": opacity, "shape": shape.rawValue]
    }

    init() {}

    init(stored: [String: Any]?) {
        guard let stored else { return }
        preset = (stored["preset"] as? String).flatMap(Preset.init) ?? preset
        custom = stored["custom"] as? String ?? custom
        opacity = min(max(stored["opacity"] as? Double ?? opacity, Self.opacities.lowerBound), 1)
        shape = (stored["shape"] as? String).flatMap(Shape.init) ?? shape
    }
}

/// The background rows on a monitor's settings page.
struct ReadoutBackgroundRows: View {
    @Binding var background: ReadoutBackground

    var body: some View {
        SettingRow("Background", "Behind the item in the menu bar") {
            Picker("Background", selection: $background.preset) {
                ForEach(ReadoutBackground.Preset.allCases) { Text($0.label).tag($0) }
            }
            .labelsHidden().controlSize(.small).fixedSize()
        }
        if background.isFilled {
            if background.preset == .custom {
                Divider()
                SettingRow("Background color", background.custom) {
                    ColorPicker("Background color", selection: Binding(
                        get: { Color(nsColor: NSColor(hex: background.custom) ?? .systemBlue) },
                        set: { background.custom = NSColor($0).hexString }), supportsOpacity: false)
                        .labelsHidden()
                }
            }
            Divider()
            SettingRow("Shape", "") {
                Picker("Shape", selection: $background.shape) {
                    ForEach(ReadoutBackground.Shape.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
            }
            Divider()
            SettingRow("Opacity", "\(Int((background.opacity * 100).rounded())) %") {
                Slider(value: $background.opacity, in: ReadoutBackground.opacities).controlSize(.small).frame(width: 150)
                    .accessibilityLabel("Background opacity")
            }
        }
    }
}
