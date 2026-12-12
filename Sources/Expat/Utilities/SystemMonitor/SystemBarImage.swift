import Cocoa

/// The menu bar picture of the system figures. Pure drawing, with a fixed width for each style.
enum SystemBarImage {
    struct Reading {
        let metric: SystemRules.Metric
        let text: String
        /// nil when this Mac cannot say.
        let fraction: Double?
        let history: [Double]
    }

    static let height: CGFloat = 22

    static func color(_ fraction: Double, of metric: SystemRules.Metric) -> NSColor {
        switch SystemRules.level(fraction, of: metric) {
        case .normal: return .systemBlue
        case .high: return .systemOrange
        case .critical: return .systemRed
        }
    }

    /// The room kept for a value: enough for the widest one of that kind.
    static func valueWidth(_ metric: SystemRules.Metric, _ font: NSFont) -> CGFloat {
        let widest: String
        switch metric {
        case .temperature: widest = "888°"
        case .power: widest = "188 W"
        default: widest = "100%"
        }
        return ReadoutDrawing.width(widest, font)
    }

    static func make(_ style: SystemBarStyle, readings: [Reading]) -> NSImage {
        let template = !style.colored && style.font.textColor == nil
        let ink: NSColor = template ? .black : .labelColor
        let plain = style.font.textColor ?? ink
        let compact = style.compact
        let points = CGFloat(style.font.size) - (compact ? 2 : 0)
        let font = style.font.font(points)
        // A label over a value share the bar's height.
        let small = style.font.font(min(max(points * 0.66, 6.5), 9))
        let over = style.font.font(min(max(points * 0.83, 8), 12))
        let gap: CGFloat = compact ? 5 : 8
        let gauge: CGFloat = style.layout == .bars ? (compact ? 4 : 6) : style.layout == .rings ? (compact ? 13 : 16)
            : style.layout == .graph ? (compact ? 18 : 26) : 0

        func markWidth(_ metric: SystemRules.Metric) -> CGFloat {
            guard style.layout != .labelValue else { return 0 }
            switch style.marks {
            case .symbols: return compact ? 11 : 13
            case .labels: return ReadoutDrawing.width(metric.short, small)
            case .none: return 0
            }
        }
        let widths: [CGFloat] = readings.map { reading in
            let mark = markWidth(reading.metric)
            let lead = mark > 0 ? mark + 2 : 0
            switch style.layout {
            case .iconValue: return lead + valueWidth(reading.metric, font)
            case .labelValue: return max(valueWidth(reading.metric, over), ReadoutDrawing.width(reading.metric.short, small))
            case .bars, .rings, .graph: return lead + gauge
            }
        }
        let width = max(16, widths.reduce(0, +) + gap * CGFloat(max(readings.count - 1, 0)))

        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            guard !readings.isEmpty else {
                ReadoutDrawing.symbol("gauge", size: 13, color: ink, in: NSRect(x: 0, y: 3, width: 16, height: 16))
                return true
            }
            var x: CGFloat = 0
            for (reading, slot) in zip(readings, widths) {
                let tint = style.colored ? color(reading.fraction ?? 0, of: reading.metric) : plain
                // Text keeps its own color until something needs attention.
                let words = !style.colored || reading.fraction.map { SystemRules.level($0, of: reading.metric) == .normal } ?? true
                    ? plain : tint
                if style.layout == .labelValue {
                    let middle = x + slot / 2
                    ReadoutDrawing.text(reading.metric.short, font: small, color: plain.withAlphaComponent(0.7),
                                        x: middle - ReadoutDrawing.width(reading.metric.short, small) / 2, midY: height * 0.76)
                    ReadoutDrawing.text(reading.text, font: over, color: words,
                                        x: middle - ReadoutDrawing.width(reading.text, over) / 2, midY: height * 0.3)
                } else {
                    var at = x
                    let mark = markWidth(reading.metric)
                    if mark > 0 {
                        if style.marks == .symbols {
                            ReadoutDrawing.symbol(reading.metric.symbol, size: mark - 2, color: ink,
                                                  in: NSRect(x: at, y: (height - mark) / 2, width: mark, height: mark))
                        } else {
                            ReadoutDrawing.text(reading.metric.short, font: small, color: ink, x: at, midY: height / 2)
                        }
                        at += mark + 2
                    }
                    let fraction = min(max(reading.fraction ?? 0, 0), 1)
                    switch style.layout {
                    case .iconValue:
                        ReadoutDrawing.text(reading.text, font: font, color: words, right: x + slot, midY: height / 2)
                    case .bars:
                        let track = NSRect(x: at, y: 3, width: gauge, height: height - 6)
                        ink.withAlphaComponent(0.22).setFill()
                        NSBezierPath(roundedRect: track, xRadius: 1.5, yRadius: 1.5).fill()
                        tint.setFill()
                        NSBezierPath(roundedRect: NSRect(x: at, y: 3, width: gauge, height: max(1, track.height * fraction)),
                                     xRadius: 1.5, yRadius: 1.5).fill()
                    case .rings:
                        let center = NSPoint(x: at + gauge / 2, y: height / 2)
                        let ring = NSBezierPath()
                        ring.appendArc(withCenter: center, radius: gauge / 2 - 1.5, startAngle: 0, endAngle: 360)
                        ring.lineWidth = 2.5
                        ink.withAlphaComponent(0.22).setStroke()
                        ring.stroke()
                        if fraction > 0 {
                            let arc = NSBezierPath()
                            arc.appendArc(withCenter: center, radius: gauge / 2 - 1.5, startAngle: 90,
                                          endAngle: 90 - 360 * CGFloat(fraction), clockwise: true)
                            arc.lineWidth = 2.5
                            arc.lineCapStyle = .round
                            tint.setStroke()
                            arc.stroke()
                        }
                    case .graph:
                        ink.withAlphaComponent(0.25).setFill()
                        NSRect(x: at, y: 3, width: gauge, height: 0.5).fill()
                        ReadoutDrawing.graph(reading.history, capacity: 20, ceiling: 1, color: tint, fill: true,
                                             in: NSRect(x: at, y: 4, width: gauge, height: height - 8))
                    case .labelValue:
                        break
                    }
                }
                x += slot + gap
            }
            return true
        }
        image.isTemplate = template
        return image
    }
}
