// The monitors' menu bar pictures, in every style: fixed widths, and a sheet of each in both appearances.
import Cocoa

/// Draws the images as the menu bar would, one under another, on a light or dark strip.
func sheet(_ images: [NSImage], dark: Bool, to url: URL) {
    let width = (images.map(\.size.width).max() ?? 0) + 24, row: CGFloat = 26
    let scale: CGFloat = 3
    let size = NSSize(width: width, height: row * CGFloat(images.count))
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        (dark ? NSColor(white: 0.13, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
        NSRect(origin: .zero, size: size).fill()
        for (i, image) in images.enumerated() {
            var shown = image
            if image.isTemplate {
                // macOS tints templates to suit the bar.
                shown = NSImage(size: image.size, flipped: false) { rect in
                    image.draw(in: rect)
                    (dark ? NSColor.white : NSColor.black).set()
                    rect.fill(using: .sourceAtop)
                    return true
                }
            }
            shown.draw(in: NSRect(x: 12, y: size.height - row * CGFloat(i + 1) + 2, width: image.size.width, height: image.size.height))
        }
        NSGraphicsContext.restoreGraphicsState()
    }
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
}

func readoutChecks() {
    let history = (0..<20).map { 300_000 + 1_500_000 * abs(sin(Double($0) / 3)) }
    let quiet = history.map { $0 / 5 }
    var steady = true
    var samples: [NSImage] = []
    for layout in NetworkBarStyle.Layout.allCases {
        for show in NetworkBarStyle.Show.allCases {
            for icons in NetworkBarStyle.Icons.allCases {
                for colored in [true, false] {
                    for compact in [false, true] {
                        let style = NetworkBarStyle(show: show, layout: layout, icons: icons, colored: colored, compact: compact)
                        let small = NetworkBarImage.make(style, down: "0 KB/s", up: "0 KB/s", downHistory: [], upHistory: [])
                        let large = NetworkBarImage.make(style, down: "999 MB/s", up: "99.9 GB/s", downHistory: history, upHistory: quiet)
                        if small.size != large.size || small.size.width < 10 || small.size.height > 22 { steady = false }
                        // One of each on the sheet: every layout and icon set.
                        if show == .both && !compact && (colored || icons == .arrows) {
                            samples.append(NetworkBarImage.make(style, down: "12.4 MB/s", up: "830 KB/s",
                                                                downHistory: history, upHistory: quiet))
                        }
                    }
                }
            }
        }
    }
    // A plate behind the item: every color, shape and amount, and the width does not depend on the figures.
    var plated = true
    var plates: [NSImage] = []
    for preset in ReadoutBackground.Preset.allCases where preset != .none {
        for shape in ReadoutBackground.Shape.allCases {
            for opacity in [1.0, 0.4] {
                var plate = ReadoutBackground()
                plate.preset = preset
                plate.shape = shape
                plate.opacity = opacity
                let style = NetworkBarStyle(colored: false, background: plate)
                let small = NetworkBarImage.make(style, down: "0 KB/s", up: "0 KB/s", downHistory: [], upHistory: [])
                let large = NetworkBarImage.make(style, down: "999 MB/s", up: "99.9 GB/s", downHistory: history, upHistory: quiet)
                if small.size != large.size || large.size.height > 22 || small.isTemplate { plated = false }
                if shape == .rounded && opacity == 1 || (preset == .blue && opacity < 1) {
                    plates.append(NetworkBarImage.make(style, down: "12.4 MB/s", up: "830 KB/s", downHistory: history, upHistory: quiet))
                }
            }
        }
    }
    check(plated, "menu bar items with a background keep their width and fit the bar")
    check(NetworkBarImage.make(NetworkBarStyle(background: ReadoutBackground()), down: "1", up: "1", downHistory: [], upHistory: []).size.width
          < NetworkBarImage.make(NetworkBarStyle(background: { var b = ReadoutBackground(); b.preset = .black; return b }()), down: "1", up: "1",
                                 downHistory: [], upHistory: []).size.width, "a background adds room around the item")
    for dark in [true, false] {
        sheet(plates, dark: dark, to: out.appendingPathComponent("readout-network-plates-\(dark ? "dark" : "light").png"))
    }
    let rates = stride(from: 0.0, through: 11.0, by: 0.001).map { pow(10, $0) }
    let font = ReadoutDrawing.font(9)
    check(rates.allSatisfy { value in [false, true].allSatisfy {
        ReadoutDrawing.width(NetworkRules.rate(value, bits: $0), font) <= NetworkBarImage.valueWidth(font) } },
          "every rate from nothing to 100 GB/s fits its place")
    check(steady, "network menu bar styles keep their width whatever the figures, and fit the bar")
    for dark in [true, false] {
        sheet(samples, dark: dark, to: out.appendingPathComponent("readout-network-\(dark ? "dark" : "light").png"))
    }
}

func systemReadoutChecks() {
    let history = (0..<20).map { 0.2 + 0.6 * abs(sin(Double($0) / 3)) }
    func readings(_ fraction: Double, _ texts: [String]) -> [SystemBarImage.Reading] {
        zip([SystemRules.Metric.cpu, .memory, .temperature, .power, .battery], texts).map {
            .init(metric: $0, text: $1, fraction: fraction, history: history)
        }
    }
    var steady = true
    var samples: [NSImage] = []
    for layout in SystemBarStyle.Layout.allCases {
        for marks in SystemBarStyle.Marks.allCases {
            for colored in [true, false] {
                for compact in [false, true] {
                    let style = SystemBarStyle(layout: layout, marks: marks, colored: colored, compact: compact)
                    let small = SystemBarImage.make(style, readings: readings(0.02, ["2%", "2%", "8°", "1.0 W", "2%"]))
                    let large = SystemBarImage.make(style, readings: readings(1, ["100%", "100%", "212°", "188 W", "100%"]))
                    if small.size != large.size || small.size.height > 22 { steady = false }
                    if !compact && (colored || marks == .symbols) {
                        samples.append(SystemBarImage.make(style, readings: readings(0.4, ["27%", "64%", "48°", "8.4 W", "82%"])))
                        if colored && marks == .symbols {
                            samples.append(SystemBarImage.make(style, readings: readings(0.93, ["93%", "91%", "97°", "56 W", "93%"])))
                        }
                    }
                }
            }
        }
    }
    check(steady, "system menu bar styles keep their width whatever the figures, and fit the bar")
    for dark in [true, false] {
        sheet(samples, dark: dark, to: out.appendingPathComponent("readout-system-\(dark ? "dark" : "light").png"))
    }
}

func fontChecks() {
    var steady = true, fits = true, round = true
    var samples: [NSImage] = []
    let families = ReadoutFont.designs + ["Helvetica Neue", "Menlo"]
    for family in families {
        for weight in ReadoutFont.Weight.allCases {
            for italic in [false, true] {
                for size in [8.0, 12, 16] {
                    var font = ReadoutFont()
                    (font.family, font.weight, font.italic, font.size) = (family, weight, italic, size)
                    if ReadoutFont(stored: font.stored) != font { round = false }
                    // Figures of one width, so the item never jitters.
                    let f = font.font(12)
                    if abs(ReadoutDrawing.width("111.1", f) - ReadoutDrawing.width("888.8", f)) > 1.5 { steady = false }
                    for style in [NetworkBarStyle(font: font), NetworkBarStyle(layout: .side, font: font)] {
                        let a = NetworkBarImage.make(style, down: "1.1 MB/s", up: "1 KB/s", downHistory: [], upHistory: [])
                        let b = NetworkBarImage.make(style, down: "99.9 MB/s", up: "888 KB/s", downHistory: [], upHistory: [])
                        if a.size != b.size || a.size.height > 22 { steady = false }
                    }
                    // The tallest glyphs stay within the bar.
                    let line = font.font(CGFloat(size))
                    if line.capHeight + abs(line.descender) > 20 { fits = false; print("tall", family, weight, italic, size, line.fontName, line.pointSize, line.capHeight, line.descender) }
                    if size == 12 && weight == .medium {
                        var system = SystemBarStyle(font: font)
                        system.metrics = [.cpu, .memory]
                        samples.append(NetworkBarImage.make(NetworkBarStyle(font: font), down: "12.4 MB/s", up: "830 KB/s",
                                                            downHistory: [], upHistory: []))
                        samples.append(SystemBarImage.make(system, readings: [.init(metric: .cpu, text: "27%", fraction: 0.27, history: []),
                                                                             .init(metric: .memory, text: "64%", fraction: 0.64, history: [])]))
                    }
                }
            }
        }
    }
    check(round, "every font choice is kept")
    check(steady, "items keep their width in every font, weight, slant and size")
    check(fits, "every size fits the menu bar")
    var red = ReadoutFont()
    red.color = "#FF0000"
    check(red.textColor != nil && !NetworkBarImage.make(NetworkBarStyle(colored: false, font: red), down: "1 KB/s", up: "1 KB/s",
                                                        downHistory: [], upHistory: []).isTemplate, "a chosen text color is used")
    sheet(samples, dark: true, to: out.appendingPathComponent("readout-fonts.png"))
}
