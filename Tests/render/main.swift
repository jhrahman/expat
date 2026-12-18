// Draws the Taskbar offscreen and checks the buttons really fit.
import Cocoa

var failures = 0
func check(_ condition: Bool, _ what: String) {
    print("\(condition ? "PASS" : "FAIL")  \(what)")
    if !condition { failures += 1 }
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
_ = NSApplication.shared
let icon = NSWorkspace.shared.icon(forFile: "/System/Applications/TextEdit.app")
let titles = ["CaptureDeck: Capture more. Explain better.", "Facebook", "Untitled", "", "A very long window title that cannot possibly fit anywhere"]

func items(_ count: Int) -> [BarItem] {
    (0..<count).map { i in
        BarItem(id: CGWindowID(i + 1), appName: "TextEdit", title: titles[i % titles.count], icon: icon,
                focused: i == 0, minimized: i == 2, hidden: i == 4)
    }
}

// An icon file with different small artwork, as Postman's has: red when small, green when large.
func rep(_ pixels: Int, _ color: NSColor) -> NSBitmapImageRep {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    color.setFill()
    NSRect(x: 0, y: 0, width: pixels, height: pixels).fill()
    NSGraphicsContext.restoreGraphicsState()
    return r
}
let twoFaced = NSImage(size: NSSize(width: 128, height: 128))
twoFaced.addRepresentation(rep(32, .red))
twoFaced.addRepresentation(rep(64, .red))
twoFaced.addRepresentation(rep(256, .green))
let made = DockIcon.make(from: twoFaced).representations.first as! NSBitmapImageRep
let middle = made.colorAt(x: made.pixelsWide / 2, y: made.pixelsHigh / 2)!
check(middle.greenComponent > 0.8 && middle.redComponent < 0.3, "icons are drawn from the large artwork, as in the Dock")

// Buttons placed left, center and right in a wide bar.
func firstX(_ position: TaskbarRules.Position) -> CGFloat {
    let bar = TaskbarBarView(frame: NSRect(x: 0, y: 0, width: 1470, height: TaskbarRules.barHeight))
    bar.update(items(2), style: .both, position: position)
    return bar.subviews.map(\.frame.minX).min()!
}
check(firstX(.left) == 6 && abs(firstX(.center) - 513) < 2 && firstX(.right) > 1000, "buttons follow the chosen position")

// The window switcher's tiles: wrapping when the screen is narrow, and one tile alone.
let tileItems = (0..<9).map { SwitcherTile(title: titles[$0 % titles.count], appName: "TextEdit", icon: icon) }
for (name, count, width) in [("wide", 5, CGFloat(1600)), ("wrapped", 9, 700), ("single", 1, 700)] {
    if let rep = SwitcherPanel.render(Array(tileItems.prefix(count)), selection: min(1, count - 1), maxWidth: width) {
        try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("switcher-\(name).png"))
        check(rep.pixelsWide > 100 && Double(rep.pixelsWide) / (name == "wide" ? 1.0 : 1.0) > 0, "the switcher draws \(name)")
    } else {
        check(false, "the switcher draws \(name)")
    }
}
let badged = tileItems.prefix(4).enumerated().map { SwitcherTile(title: $1.title, appName: $1.appName, icon: $1.icon, display: $0 % 2 + 1) }
if let rep = SwitcherPanel.render(badged, selection: 1, maxWidth: 1600) {
    try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("switcher-badges.png"))
}
// Large tiles with window pictures, and the fallback when they would not fit.
let picture = NSImage(size: NSSize(width: 400, height: 240), flipped: false) { rect in
    NSColor(calibratedRed: 0.2, green: 0.45, blue: 0.85, alpha: 1).setFill()
    rect.fill()
    NSColor.white.withAlphaComponent(0.8).setFill()
    NSRect(x: 20, y: 190, width: 360, height: 30).fill()
    return true
}
let pictured = tileItems.prefix(5).enumerated().map {
    SwitcherTile(title: $1.title, appName: $1.appName, icon: $1.icon, display: nil, preview: $0 == 3 ? nil : picture)
}
if let rep = SwitcherPanel.render(pictured, selection: 1, maxWidth: 1600, large: true) {
    try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("switcher-previews.png"))
    let compact = SwitcherPanel.render(pictured, selection: 1, maxWidth: 1600)!
    check(rep.pixelsHigh > compact.pixelsHigh, "tiles with previews are larger than the icon tiles")
} else {
    check(false, "the switcher draws previews")
}
let narrow = SwitcherPanel.render(Array(tileItems), selection: 0, maxWidth: 700)!
let wideOne = SwitcherPanel.render(Array(tileItems), selection: 0, maxWidth: 1600)!
check(narrow.pixelsWide < wideOne.pixelsWide && narrow.pixelsHigh > wideOne.pixelsHigh, "a narrow screen wraps the tiles into rows")

// The first time the panel is drawn has to be quick: 40 windows, the most it ever lists.
let forty = (0..<40).map { SwitcherTile(title: titles[$0 % titles.count], appName: "TextEdit", icon: icon) }
let began = Date()
_ = SwitcherPanel.render(forty, selection: 1, maxWidth: 1500)
let took = Date().timeIntervalSince(began) * 1000
check(took < 50, String(format: "the switcher draws 40 windows the first time in %.0f ms", took))

// Many windows: the render allows any height, so large tiles stay, but a short screen turns them compact in the panel.
let panelLarge = SwitcherPanel.render(Array(forty.prefix(12)), selection: 0, maxWidth: 1500, large: true)
check(panelLarge != nil, "twelve large tiles draw")

// Magnification, drawn with the pointer over the second icon.
func drawn(_ view: NSView) -> NSBitmapImageRep {
    let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: image)
    return image
}
let solid = NSImage(size: NSSize(width: 128, height: 128))
solid.addRepresentation(rep(256, .green))
let icons = (1...6).map { BarItem(id: CGWindowID($0), appName: "App", title: "W\($0)", icon: DockIcon.make(from: solid),
                                  focused: $0 == 1, minimized: false, hidden: false) }
func greenRows(_ magnified: Bool) -> [Int] {
    let bar = TaskbarBarView(frame: NSRect(x: 0, y: 0, width: 312, height: TaskbarRules.barHeight))
    bar.update(icons, style: .icon)
    let buttons = bar.subviews.sorted { $0.frame.minX < $1.frame.minX }
    if magnified { bar.point(at: buttons[1].frame.midX, animated: false) }
    return buttons.map { button in
        let image = drawn(button)
        return (0..<image.pixelsHigh).filter { y in
            let c = image.colorAt(x: image.pixelsWide / 2, y: y)
            return (c?.greenComponent ?? 0) > 0.7 && (c?.redComponent ?? 1) < 0.5
        }.count
    }
}
let away = TaskbarBarView(frame: NSRect(x: 0, y: 0, width: 60, height: TaskbarRules.barHeight))
away.update([BarItem(id: 1, appName: "App", title: "W", icon: DockIcon.make(from: solid), focused: false, minimized: true, hidden: false)],
            style: .icon)
let faded = drawn(away.subviews[0])
check(faded.colorAt(x: faded.pixelsWide / 2, y: faded.pixelsHigh / 2)!.greenComponent > 0.9, "a minimized window's icon keeps its full color")

let flat = greenRows(false), grown = greenRows(true)
check(grown[1] > flat[1] + 10 && grown[0] > flat[0] && grown[2] > flat[2] && grown[1] > grown[2] && grown[5] == flat[5],
      "the icon under the pointer grows most, its neighbours a little, far ones not at all")

var fit = true, named = true
for (appearance, name) in [(NSAppearance.Name.darkAqua, "dark"), (.aqua, "light")] {
    for style in TaskbarRules.Style.allCases {
        for count in [1, 5, 40] {
            let bar = TaskbarBarView(frame: .zero)
            bar.appearance = NSAppearance(named: appearance)
            bar.frame = NSRect(x: 0, y: 0, width: 1470, height: TaskbarRules.barHeight)
            bar.update(items(count), style: style)
            let buttons = bar.subviews.sorted { $0.frame.minX < $1.frame.minX }
            if buttons.contains(where: { !bar.bounds.contains($0.frame) })
                || zip(buttons, buttons.dropFirst()).contains(where: { $0.frame.maxX > $1.frame.minX }) { fit = false }
            let labels = buttons.compactMap { $0.accessibilityLabel() }
            if labels.count != buttons.count || labels.contains(where: { $0.isEmpty }) { named = false }

            // Draw over the kind of background the bar sits on.
            let back = NSBox(frame: bar.frame)
            back.appearance = bar.appearance
            back.boxType = .custom
            back.borderWidth = 0
            back.fillColor = appearance == .darkAqua ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)
            back.contentView = bar
            bar.frame = back.bounds
            guard let image = back.bitmapImageRepForCachingDisplay(in: back.bounds) else { continue }
            back.cacheDisplay(in: back.bounds, to: image)
            try! image.representation(using: .png, properties: [:])!
                .write(to: out.appendingPathComponent("bar-\(name)-\(style.rawValue)-\(count).png"))
        }
    }
}
check(fit, "drawn buttons stay inside the bar and never overlap")
check(named, "every drawn button has a VoiceOver name")
readoutChecks()
systemReadoutChecks()
fontChecks()
exit(failures == 0 ? 0 : 1)
