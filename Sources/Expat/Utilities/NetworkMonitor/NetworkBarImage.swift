import Cocoa

/// The menu bar picture of the traffic. Pure drawing, with a fixed width for each style, so neighbouring
/// icons do not shift as the numbers change.
enum NetworkBarImage {
    static let height: CGFloat = 22
    static let graphSamples = 20

    /// The room kept for a value: enough for the widest one there is.
    static func valueWidth(_ font: NSFont) -> CGFloat {
        ["99.9 MB/s", "99.9 Mb/s", "99.9 GB/s", "999 MB/s", "999 Mb/s"].map { ReadoutDrawing.width($0, font) }.max()!
    }

    static func make(_ style: NetworkBarStyle, down: String, up: String, downHistory: [Double], upHistory: [Double]) -> NSImage {
        // Monochrome images are templates: macOS colors them to suit the menu bar.
        let plate = style.background
        let template = !style.colored && style.font.textColor == nil && !plate.isFilled
        let ink: NSColor = template ? .black : (plate.isFilled ? plate.ink : .labelColor)
        let words = style.font.textColor ?? ink
        let downColor = style.colored ? style.downColor.color : words
        let upColor = style.colored ? style.upColor.color : words

        var lines: [(value: String, color: NSColor, symbol: String?)] = []
        if style.show != .up { lines.append((down, downColor, style.icons.symbol(down: true))) }
        if style.show != .down { lines.append((up, upColor, style.icons.symbol(down: false))) }

        let side = style.layout == .side
        let two = lines.count == 2 && !side
        // Two lines have half the height each.
        let points = CGFloat(style.font.size) - (style.compact ? 1.5 : 0)
        let font = style.font.font(two ? min(max(points * 0.75, 7), 11) : points)
        let icon: CGFloat = style.icons == .none ? 0 : (two ? (style.compact ? 7 : 8) : (style.compact ? 9 : 11))
        let gap: CGFloat = icon > 0 ? 2 : 0
        let value = valueWidth(font)
        let column = icon + gap + value
        let text: CGFloat = style.layout == .graph ? 0 : side ? column * CGFloat(lines.count) + CGFloat(lines.count - 1) * 6 : column
        let graph: CGFloat = style.layout == .graph || style.layout == .graphValues ? (style.compact ? 26 : 36) : 0
        let pad = plate.padding
        let content = graph + (graph > 0 && text > 0 ? 4 : 0) + text
        let width = content + 2 * pad

        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            if plate.isFilled {
                plate.fill.setFill()
                plate.path(in: NSRect(x: 0, y: 2, width: width, height: height - 4)).fill()
            }
            if graph > 0 {
                let rect = NSRect(x: pad, y: 4, width: graph, height: height - 8)
                // Both directions share the scale, so they can be compared.
                let shown = (style.show != .up ? Array(downHistory.suffix(graphSamples)) : [])
                    + (style.show != .down ? Array(upHistory.suffix(graphSamples)) : [])
                let top = max(shown.max() ?? 0, 100_000)
                ink.withAlphaComponent(0.25).setFill()
                NSRect(x: pad, y: rect.minY - 1, width: graph, height: 0.5).fill()
                if style.show != .up {
                    ReadoutDrawing.graph(downHistory, capacity: graphSamples, ceiling: top, color: downColor, fill: true, in: rect)
                }
                if style.show != .down {
                    ReadoutDrawing.graph(upHistory, capacity: graphSamples, ceiling: top, color: upColor, fill: false, in: rect)
                }
            }
            guard text > 0 else { return true }
            var x = width - pad - text
            for (i, line) in lines.enumerated() {
                let midY = two ? (i == 0 ? height * 0.73 : height * 0.27) : height / 2
                if let symbol = line.symbol {
                    let size = style.icons == .dots ? icon * 0.7 : icon
                    ReadoutDrawing.symbol(symbol, size: size, color: line.color,
                                          in: NSRect(x: x, y: midY - size / 2, width: icon, height: size))
                }
                ReadoutDrawing.text(line.value, font: font, color: words, right: x + column, midY: midY)
                if side { x += column + 6 }
            }
            return true
        }
        image.isTemplate = template
        return image
    }
}
