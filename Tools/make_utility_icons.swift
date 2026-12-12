// Draws the 64 px tab icons of the newer utilities: a dark rounded tile, frosted grey shapes, one blue accent.
// Usage: swift Tools/make_utility_icons.swift
import Cocoa

let blue = NSColor(srgbRed: 0.18, green: 0.50, blue: 0.93, alpha: 1)
let lightBlue = NSColor(srgbRed: 0.45, green: 0.72, blue: 1, alpha: 1)
let grey = NSColor(white: 0.62, alpha: 0.55)

func glow(_ path: NSBezierPath, stroke: CGFloat? = nil) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = blue.withAlphaComponent(0.9)
    shadow.shadowBlurRadius = 6
    shadow.set()
    if let stroke {
        lightBlue.setStroke(); path.lineWidth = stroke; path.lineCapStyle = .round; path.lineJoinStyle = .round; path.stroke()
    } else {
        NSGradient(starting: lightBlue, ending: blue)!.draw(in: path, angle: -90)
    }
    NSGraphicsContext.restoreGraphicsState()
}

func line(_ points: [(CGFloat, CGFloat)]) -> NSBezierPath {
    let p = NSBezierPath()
    p.move(to: NSPoint(x: points[0].0, y: points[0].1))
    for q in points.dropFirst() { p.line(to: NSPoint(x: q.0, y: q.1)) }
    return p
}

func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
}

func icon(_ path: String, _ draw: () -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let tile = box(2, 2, 60, 60, 14)
    NSGradient(starting: NSColor(white: 0.24, alpha: 1), ending: NSColor(white: 0.11, alpha: 1))!.draw(in: tile, angle: -90)
    NSColor(white: 1, alpha: 0.12).setStroke()
    tile.lineWidth = 1
    tile.stroke()
    draw()
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let root = "Sources/Expat/Utilities"
// A window with its close button.
icon("\(root)/QuitOnClose/utility-quit.png") {
    grey.setFill()
    box(12, 14, 40, 36, 7).fill()
    NSColor(white: 0.75, alpha: 0.5).setFill()
    box(12, 39, 40, 11, 5).fill()
    glow(NSBezierPath(ovalIn: NSRect(x: 30, y: 10, width: 24, height: 24)))
    NSColor.white.setStroke()
    for p in [line([(38, 18), (46, 26)]), line([(38, 26), (46, 18)])] { p.lineWidth = 3; p.lineCapStyle = .round; p.stroke() }
}
// Traffic up and down.
icon("\(root)/NetworkMonitor/utility-network.png") {
    let up = line([(23, 16), (23, 46), (15, 38)])
    up.move(to: NSPoint(x: 23, y: 46)); up.line(to: NSPoint(x: 31, y: 38))
    grey.withAlphaComponent(0.85).setStroke(); up.lineWidth = 6; up.lineCapStyle = .round; up.lineJoinStyle = .round; up.stroke()
    let down = line([(42, 48), (42, 18), (34, 26)])
    down.move(to: NSPoint(x: 42, y: 18)); down.line(to: NSPoint(x: 50, y: 26))
    glow(down, stroke: 6)
}
// A heartbeat on a screen.
icon("\(root)/SystemMonitor/utility-system.png") {
    grey.setFill()
    box(10, 16, 44, 34, 7).fill()
    glow(line([(13, 30), (22, 30), (27, 43), (35, 21), (40, 34), (51, 34)]), stroke: 4)
}
// An app tile going into the Trash.
icon("\(root)/Uninstaller/utility-uninstall.png") {
    grey.setFill()
    let can = line([(18, 32), (46, 32), (42, 10), (22, 10)])
    can.close()
    can.fill()
    box(15, 32, 34, 6, 3).fill()
    glow(box(23, 40, 18, 16, 5))
}
// A cup, for staying awake.
icon("\(root)/KeepAwake/utility-awake.png") {
    grey.setFill()
    let cup = line([(14, 34), (42, 34), (39, 15), (17, 15)])
    cup.close()
    cup.fill()
    box(10, 10, 36, 4, 2).fill()
    let handle = NSBezierPath()
    handle.appendArc(withCenter: NSPoint(x: 43, y: 26), radius: 7, startAngle: -100, endAngle: 100)
    grey.setStroke(); handle.lineWidth = 4; handle.stroke()
    for x in [CGFloat(21), 30] {
        let steam = NSBezierPath()
        steam.move(to: NSPoint(x: x, y: 39))
        steam.curve(to: NSPoint(x: x, y: 54), controlPoint1: NSPoint(x: x + 8, y: 44), controlPoint2: NSPoint(x: x - 8, y: 49))
        glow(steam, stroke: 3.5)
    }
}
// Three sliders.
icon("\(root)/VolumeMixer/utility-mixer.png") {
    for (x, y, lit) in [(CGFloat(18), CGFloat(22), false), (32, 40, true), (46, 28, false)] {
        grey.setFill()
        box(x - 2, 12, 4, 40, 2).fill()
        let knob = box(x - 6, y - 4, 12, 8, 3)
        if lit { glow(knob) } else { NSColor(white: 0.8, alpha: 0.9).setFill(); knob.fill() }
    }
}
// An eyedropper.
icon("\(root)/ColorPicker/utility-color.png") {
    let body = line([(17, 17), (36, 36)])
    grey.withAlphaComponent(0.85).setStroke(); body.lineWidth = 9; body.lineCapStyle = .round; body.stroke()
    let collar = line([(31, 45), (45, 31)])
    NSColor(white: 0.8, alpha: 0.9).setStroke(); collar.lineWidth = 6; collar.lineCapStyle = .round; collar.stroke()
    let bulb = line([(41, 41), (47, 47)])
    grey.withAlphaComponent(0.9).setStroke(); bulb.lineWidth = 12; bulb.lineCapStyle = .round; bulb.stroke()
    glow(NSBezierPath(ovalIn: NSRect(x: 9, y: 9, width: 11, height: 11)))
}
// Sparkles: something made clean.
icon("\(root)/Cleaner/utility-cleaner.png") {
    func star(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: x, y: y + r))
        for (dx, dy) in [(1.0, 0.0), (0, -1), (-1, 0), (0, 1)] {
            p.curve(to: NSPoint(x: x + CGFloat(dx) * r, y: y + CGFloat(dy) * r),
                    controlPoint1: NSPoint(x: x, y: y), controlPoint2: NSPoint(x: x, y: y))
        }
        p.close()
        return p
    }
    glow(star(27, 29, 19))
    NSColor(white: 0.8, alpha: 0.9).setFill()
    star(47, 46, 10).fill()
    grey.setFill()
    star(45, 16, 8).fill()
}
// A monitor with a sun.
icon("\(root)/Displays/utility-display.png") {
    grey.setFill()
    box(10, 19, 44, 32, 6).fill()
    box(26, 11, 12, 9, 2).fill()
    box(20, 9, 24, 4, 2).fill()
    glow(NSBezierPath(ovalIn: NSRect(x: 26, y: 29, width: 12, height: 12)))
    for k in 0..<8 {
        let a = CGFloat(k) * .pi / 4
        glow(line([(32 + cos(a) * 9, 35 + sin(a) * 9), (32 + cos(a) * 12, 35 + sin(a) * 12)]), stroke: 2)
    }
}
