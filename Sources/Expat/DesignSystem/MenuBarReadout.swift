import Cocoa

/// A utility's own menu bar item: a drawn image which opens the panel on the utility's tab.
final class MenuBarReadout: NSObject {
    private let tab: String
    private var item: NSStatusItem?
    private var drawn = ""

    init(tab: String) {
        self.tab = tab
    }

    /// `key` describes what the image shows: the same key is not drawn again.
    func show(key: String, label: String, image: () -> NSImage) {
        if item == nil {
            let new = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            new.autosaveName = "expat.\(tab)"
            new.button?.target = self
            new.button?.action = #selector(clicked)
            item = new
            drawn = ""
        }
        guard key != drawn else { return }
        drawn = key
        item?.button?.image = image()
        item?.button?.setAccessibilityLabel(label)
    }

    func hide() {
        if let item { NSStatusBar.system.removeStatusItem(item) }
        item = nil
    }

    @objc private func clicked() {
        SettingsRouter.shared.showPanel(tab, item?.button)
    }
}

/// Drawing shared by the menu bar images.
enum ReadoutDrawing {
    /// Colors a user can give a readout.
    enum Tint: String, CaseIterable, Identifiable {
        case blue, green, orange, red, purple, pink, teal
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        var color: NSColor {
            switch self {
            case .blue: return .systemBlue
            case .green: return .systemGreen
            case .orange: return .systemOrange
            case .red: return .systemRed
            case .purple: return .systemPurple
            case .pink: return .systemPink
            case .teal: return .systemTeal
            }
        }
    }

    static func font(_ size: CGFloat) -> NSFont { .monospacedDigitSystemFont(ofSize: size, weight: .medium) }

    static func width(_ text: String, _ font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// Text centred on `midY`, starting at `x` or ending at `right`.
    static func text(_ text: String, font: NSFont, color: NSColor, x: CGFloat? = nil, right: CGFloat? = nil, midY: CGFloat) {
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(at: NSPoint(x: x ?? (right ?? size.width) - size.width, y: midY - size.height / 2),
                                withAttributes: attributes)
    }

    static func symbol(_ name: String, size: CGFloat, color: NSColor, in rect: NSRect) {
        let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: .bold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return }
        let s = image.size, scale = min(1, rect.width / s.width, rect.height / s.height)
        image.draw(in: NSRect(x: rect.midX - s.width * scale / 2, y: rect.midY - s.height * scale / 2,
                              width: s.width * scale, height: s.height * scale))
    }

    static func graph(_ values: [Double], capacity: Int, ceiling: Double, color: NSColor, fill: Bool, in rect: NSRect) {
        let shown = Array(values.suffix(capacity))
        guard shown.count > 1, ceiling > 0 else { return }
        let step = rect.width / CGFloat(capacity - 1)
        let points = shown.enumerated().map { i, value in
            NSPoint(x: rect.maxX - CGFloat(shown.count - 1 - i) * step,
                    y: rect.minY + rect.height * CGFloat(min(max(value / ceiling, 0), 1)))
        }
        if fill {
            let area = NSBezierPath()
            area.move(to: NSPoint(x: points[0].x, y: rect.minY))
            points.forEach { area.line(to: $0) }
            area.line(to: NSPoint(x: points[points.count - 1].x, y: rect.minY))
            color.withAlphaComponent(0.3).setFill()
            area.fill()
        }
        let line = NSBezierPath()
        line.move(to: points[0])
        points.dropFirst().forEach { line.line(to: $0) }
        line.lineWidth = 1
        line.lineJoinStyle = .round
        color.setStroke()
        line.stroke()
    }
}
