import Cocoa

// Dock position, auto-hide, magnification, native tiling and display arrangement.
// e2e.sh saves the settings before this runs and restores them however it ends.

private func setDock(_ orientation: String, autohide: Bool = false, magnification: Bool = true) {
    run("/usr/bin/defaults", ["write", "com.apple.dock", "orientation", "-string", orientation])
    run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide", "-bool", "\(autohide)"])
    run("/usr/bin/defaults", ["write", "com.apple.dock", "magnification", "-bool", "\(magnification)"])
    run("/usr/bin/killall", ["Dock"])
    wait(4)
}

/// Display frames and visible frames as a new process sees them, in CG coordinates.
private func screens() -> [(frame: CGRect, visible: CGRect)] {
    let p = Process()
    let pipe = Pipe()
    p.executableURL = out.appendingPathComponent("driver")
    p.arguments = [root.path, "--frames"]
    p.standardOutput = pipe
    try! p.run()
    let text = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)!
    return text.split(separator: "\n").map { line in
        let n = line.split(separator: " ").map { CGFloat(Double($0)!) }
        return (CGRect(x: n[0], y: n[1], width: n[2], height: n[3]), CGRect(x: n[4], y: n[5], width: n[6], height: n[7]))
    }
}

/// Opens a probe window on `screen`, drags it to the top and says where it ended up.
private func snapOn(_ screen: CGRect) throws -> CGRect {
    closeProbes()
    wait(0.5)
    let start = CGRect(x: screen.minX + 300, y: screen.minY + 250, width: 600, height: 400)
    let p = launchProbe("ProbeA", ["X1:\(Int(start.minX)),\(Int(start.minY)),600,400"])
    wait(0.8)
    try require(close(p.frame("X1"), start), "the probe window did not open where asked")
    let title = CGPoint(x: start.midX, y: start.minY + 12)
    let top = CGPoint(x: screen.midX, y: screen.minY)
    click(CGPoint(x: start.midX, y: start.midY))
    wait(0.8)
    move(title)
    press(title)
    dragPath(from: title, to: top)
    wait(0.8)
    release(top)
    wait(1.2)
    return p.frame("X1") ?? .zero
}

/// The display the Dock is on. An auto-hidden one waits just off its screen.
private func dockScreen() -> CGRect {
    let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")[0].processIdentifier
    var children: CFTypeRef?, position: CFTypeRef?
    AXUIElementCopyAttributeValue(AXUIElementCreateApplication(dock), kAXChildrenAttribute as CFString, &children)
    AXUIElementCopyAttributeValue((children as! [AXUIElement])[0], kAXPositionAttribute as CFString, &position)
    var origin = CGPoint.zero
    AXValueGetValue(position as! AXValue, .cgPoint, &origin)
    return origin.x < main.minX ? (second ?? main) : main
}

private func dockRoundTrip() throws {
    closeProbes()
    wait(1)
    // Dock Click is about the windows on the Dock's own screen.
    let screen = dockScreen()
    let p = launchProbe("ProbeA", ["X2:" + rect(screen, 600, 250, 600, 400)])
    wait(1)
    click(point(screen, 900, 450))
    try require(eventually { frontmostPID() == p.pid }, "could not activate the probe")
    try require(clickDockIcon("ProbeA"), "could not find the probe's Dock icon")
    wait(2)
    try expect(p.minimized == ["X2"], "did not minimize")
    try require(clickDockIcon("ProbeA"), "could not find the Dock icon again")
    wait(2)
    try expect(p.minimized.isEmpty, "did not restore")
}

func matrixSuite() {
    let both = ["enabled": "-bool false", "snap.enabled": "-bool true", "dock.enabled": "-bool true"]
    let configs: [(String, String, Bool, Bool)] = [
        ("Dock on the left", "left", false, true),
        ("Dock on the right", "right", false, true),
        ("Dock auto-hidden", "bottom", true, true),
        ("magnification off", "bottom", false, false),
    ]
    // Full width, so a bar shows even on a screen with no windows.
    let bars = ["enabled": "-bool false", "taskbar.enabled": "-bool true", "taskbar.shape": "-string full"]
    /// The bar must be on exactly the screens the Dock is not on.
    func barAvoidsTheDock(_ name: String) {
        test("matrix: \(name), the Taskbar takes the screen without the Dock") {
            try require(second != nil, "only one display")
            launchDev(bars)
            let dockOn = dockScreen()
            try expect(eventually(5) { barFrames().count == 1 }, "bars: \(barFrames())")
            try expect(!dockOn.insetBy(dx: 1, dy: 1).contains(CGPoint(x: barFrames()[0].midX, y: barFrames()[0].midY)),
                       "the bar is on the Dock's screen: \(barFrames()[0])")
        }
    }

    for (name, orientation, autohide, magnification) in configs {
        setDock(orientation, autohide: autohide, magnification: magnification)
        // Bottom edge of the main display.
        dockEdge = autohide ? CGPoint(x: main.midX, y: main.maxY - 1) : nil
        test("matrix: \(name), Dock click") {
            launchDev(both)
            try dockRoundTrip()
        }
        test("matrix: \(name), snap fills the free area") {
            launchDev(both)
            move(neutral)
            let wanted = screens()[0].visible
            let got = try snapOn(main)
            try expect(close(got, wanted), "frame is \(got), wanted \(wanted)")
        }
        dockEdge = nil
        barAvoidsTheDock(name)
    }
    setDock("bottom")

    // Is the setting we warn about really the one that fills windows?
    run("/usr/bin/defaults", ["write", "com.apple.WindowManager", "EnableTopTilingByEdgeDrag", "-bool", "true"])
    wait(2)
    test("matrix: macOS menu bar tiling alone fills the screen (so the warning names the right setting)") {
        launchDev(["enabled": "-bool false"])
        let got = try snapOn(main)
        try expect(got.width >= main.width - 40, "macOS left the window at \(got.size); the setting may not apply until logout")
    }
    test("matrix: snap still fills with macOS tiling also on") {
        launchDev(both)
        let wanted = screens()[0].visible
        let got = try snapOn(main)
        try expect(close(got, wanted), "frame is \(got), wanted \(wanted)")
    }
    run("/usr/bin/defaults", ["write", "com.apple.WindowManager", "EnableTopTilingByEdgeDrag", "-bool", "false"])

    guard let second else { return untested("matrix: stacked and mirrored displays (only one connected)") }

    // Mirroring makes it a single screen, which is where the Dock is. Lasts only as long as this process.
    var mirror: CGDisplayConfigRef?
    var active = [CGDirectDisplayID](repeating: 0, count: 8)
    var found: UInt32 = 0
    CGGetActiveDisplayList(8, &active, &found)
    if let extra = active.prefix(Int(found)).first(where: { $0 != CGMainDisplayID() }),
       CGBeginDisplayConfiguration(&mirror) == .success {
        CGConfigureDisplayMirrorOfDisplay(mirror, extra, CGMainDisplayID())
        if CGCompleteDisplayConfiguration(mirror, .forAppOnly) == .success {
            wait(5)
            forgetPointer()
            test("matrix: one screen, no bar by default, and one when asked for every screen") {
                launchDev(bars)
                wait(2)
                try expect(barFrames().isEmpty, "a bar on the Dock's only screen: \(barFrames())")
                launchDev(bars.merging(["taskbar.screens": "-string every"]) { $1 })
                try expect(eventually(5) { barFrames().count == 1 }, "bars: \(barFrames())")
            }
            CGRestorePermanentDisplayConfiguration()
            wait(5)
            forgetPointer()
        } else {
            untested("matrix: mirrored displays")
        }
    }
    // The second display above the main one. This lasts only as long as this process.
    var config: CGDisplayConfigRef?
    var ids = [CGDirectDisplayID](repeating: 0, count: 8)
    var count: UInt32 = 0
    CGGetActiveDisplayList(8, &ids, &count)
    guard let other = ids.prefix(Int(count)).first(where: { $0 != CGMainDisplayID() }),
          CGBeginDisplayConfiguration(&config) == .success else { return untested("matrix: stacked displays") }
    CGConfigureDisplayOrigin(config, other, Int32((main.width - second.width) / 2), Int32(-second.height))
    guard CGCompleteDisplayConfiguration(config, .forAppOnly) == .success else { return untested("matrix: stacked displays") }
    wait(4)
    forgetPointer()
    let above = CGDisplayBounds(other)

    test("matrix: stacked displays, snap at the shared edge fills the lower one") {
        try require(abs(above.maxY - main.minY) < 2, "the displays were not stacked: \(above)")
        launchDev(both)
        let wanted = screens()[0].visible
        let got = try snapOn(main)
        try expect(close(got, wanted), "frame is \(got), wanted \(wanted)")
    }
    test("matrix: stacked displays, snap at the top of the upper one") {
        try require(abs(above.maxY - main.minY) < 2, "the displays were not stacked: \(above)")
        launchDev(both)
        let wanted = screens().first { close($0.frame, above) }?.visible
        let got = try snapOn(above)
        try expect(close(got, wanted ?? .zero), "frame is \(got), wanted \(String(describing: wanted))")
    }
    CGRestorePermanentDisplayConfiguration()
    wait(3)
    forgetPointer()
}
