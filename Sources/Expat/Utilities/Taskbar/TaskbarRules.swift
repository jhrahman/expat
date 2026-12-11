import Foundation

/// The decisions behind the Taskbar, kept free of AppKit and Accessibility so they can be tested.
/// Coordinates are CG: top-left origin, y grows downwards.
enum TaskbarRules {
    static let barHeight: CGFloat = 52
    /// Space around a floating bar.
    static let floatGap: CGFloat = 6

    enum Shape: String, CaseIterable, Identifiable {
        case floating, full
        var id: String { rawValue }
        var title: String { self == .floating ? "Floating" : "Full width" }
    }

    enum Position: String, CaseIterable, Identifiable {
        case left, center, right
        var id: String { rawValue }
        var title: String { self == .left ? "Left" : self == .center ? "Center" : "Right" }
        /// How much of the spare room goes before the buttons.
        var share: CGFloat { self == .left ? 0 : self == .center ? 0.5 : 1 }
    }

    enum Background: String, CaseIterable, Identifiable {
        case glass, clear, color
        var id: String { rawValue }
        var title: String { self == .glass ? "Glass" : self == .clear ? "Clear" : "Color" }
    }

    enum Style: String, CaseIterable, Identifiable {
        case both, icon, label
        var id: String { rawValue }
        var title: String { self == .both ? "Icon and name" : self == .icon ? "Icon" : "Name" }
        var preferredWidth: CGFloat { self == .icon ? 44 : self == .both ? 220 : 190 }
        var minimumWidth: CGFloat { self == .icon ? 36 : self == .both ? 96 : 84 }
    }

    enum Screens: String, CaseIterable, Identifiable {
        case withoutDock, every
        var id: String { rawValue }
        var title: String { self == .withoutDock ? "Without the Dock" : "Every screen" }
    }

    /// The displays that get a bar.
    static func barDisplays(count: Int, dockDisplay: Int?, screens: Screens) -> [Int] {
        (0..<count).filter { screens == .every || $0 != (dockDisplay ?? 0) }
    }

    /// The strip along the bottom of the display's visible area (so above a Dock on the same screen) that
    /// the bar takes up. Windows are kept clear of all of it, whatever the bar's shape.
    static func strip(visible: CGRect, shape: Shape) -> CGRect {
        let height = barHeight + (shape == .floating ? floatGap : 0)
        return CGRect(x: visible.minX, y: visible.maxY - height, width: visible.width, height: height)
    }

    /// Where the bar's window goes. A floating bar is only as wide as its buttons.
    static func barFrame(visible: CGRect, shape: Shape, position: Position, contentWidth: CGFloat) -> CGRect {
        guard shape == .floating else { return strip(visible: visible, shape: shape) }
        let width = min(contentWidth, visible.width - floatGap * 2)
        return CGRect(x: (visible.minX + floatGap + (visible.width - floatGap * 2 - width) * position.share).rounded(),
                      y: visible.maxY - floatGap - barHeight, width: width, height: barHeight)
    }

    /// The width the buttons need when `available` is the most they may have.
    static func contentWidth(available: CGFloat, count: Int, style: Style) -> CGFloat {
        let l = layout(width: available, count: count, style: style)
        let end = l.overflow.map { $0 + overflowWidth } ?? l.buttons.last.map { $0.x + $0.width } ?? 0
        return end + margin
    }

    /// Whether dark text reads better on this background.
    static func isLight(red: CGFloat, green: CGFloat, blue: CGFloat) -> Bool {
        0.299 * red + 0.587 * green + 0.114 * blue > 0.6
    }

    /// "#RRGGBB" or "#RRGGBBAA" as components, or nil.
    static func components(hex: String) -> (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat)? {
        let digits = hex.drop { $0 == "#" }
        guard digits.count == 6 || digits.count == 8, let value = UInt64(digits, radix: 16) else { return nil }
        let full = digits.count == 6 ? value << 8 | 0xFF : value
        let part = { (shift: UInt64) in CGFloat(full >> shift & 0xFF) / 255 }
        return (part(24), part(16), part(8), part(0))
    }

    enum Click: Equatable { case show, restore, minimize, focus }

    /// What a click on a window's button does, as on a Windows taskbar.
    static func click(isMinimized: Bool, isAppHidden: Bool, isFocused: Bool) -> Click {
        if isAppHidden { return .show }
        if isMinimized { return .restore }
        return isFocused ? .minimize : .focus
    }

    /// How strongly a button is magnified, by its distance from the pointer: 1 right under it, easing to 0.
    static let magnifyRange: CGFloat = 110

    static func influence(distance: CGFloat) -> CGFloat {
        let d = abs(distance)
        return d >= magnifyRange ? 0 : (cos(d / magnifyRange * .pi) + 1) / 2
    }

    static let margin: CGFloat = 6
    static let spacing: CGFloat = 4
    static let overflowWidth: CGFloat = 44

    /// Button positions along the bar. Buttons narrow as windows are added; those that no longer fit go
    /// behind an overflow button, placed last.
    static func layout(width: CGFloat, count: Int, style: Style) -> (buttons: [(x: CGFloat, width: CGFloat)], overflow: CGFloat?) {
        guard count > 0 else { return ([], nil) }
        let room = width - margin * 2
        var each = min(style.preferredWidth, ((room + spacing) / CGFloat(count) - spacing).rounded(.down))
        var shown = count
        if each < style.minimumWidth {
            each = style.minimumWidth
            shown = max(Int((room - overflowWidth) / (each + spacing)), 0)
        }
        let buttons = (0..<shown).map { (x: margin + CGFloat($0) * (each + spacing), width: each) }
        return (buttons, shown < count ? margin + CGFloat(shown) * (each + spacing) : nil)
    }

    /// A window reaching under the bar is shortened to end above it. Nil if it should be left alone: clear of
    /// the bar, starting inside it, or too short to be usable afterwards.
    static func movedUp(_ window: CGRect, bar: CGRect) -> CGRect? {
        guard window.maxY > bar.minY + 1, window.minY < bar.minY, window.midX >= bar.minX, window.midX < bar.maxX else { return nil }
        let height = bar.minY - window.minY
        return height >= 150 ? CGRect(x: window.minX, y: window.minY, width: window.width, height: height) : nil
    }
}
