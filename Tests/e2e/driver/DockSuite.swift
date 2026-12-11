import Cocoa

func dockSuite() {
    // Overlapping, so the stacking order after a restore is visible. D1 is in front after the click below.
    let specs = ["D2:" + rect(main, 350, 250, 600, 400), "D1:" + rect(main, 200, 150, 600, 400)]
    let inD1 = point(main, 250, 220)

    func launch(_ extra: [String: String] = [:]) {
        var settings = ["enabled": "-bool false", "dock.enabled": "-bool true"]
        if let ms = ProcessInfo.processInfo.environment["EXPAT_DOCK_DELAY"] { settings["dock.delayMs"] = "-int \(ms)" }
        settings.merge(extra) { $1 }
        launchDev(settings)
    }

    /// Fresh probe with two windows, active, D1 in front.
    func fresh() throws -> Probe {
        closeProbes()
        wait(0.5)
        let p = launchProbe("ProbeA", specs)
        wait(0.8)
        try require(topWindow(at: inD1)?.pid == p.pid, "D1 is covered by another window")
        click(inD1)
        try require(eventually { frontmostPID() == p.pid }, "could not activate the probe")
        return p
    }

    func clickIcon(flags: CGEventFlags = [], hold: TimeInterval = 0) throws {
        try require(clickDockIcon("ProbeA", flags: flags, hold: hold), "could not find the probe's Dock icon")
        // Long enough for the Dock to have had its say too.
        wait(1.5)
    }

    test("dock: clicking the active app minimizes all its windows") {
        launch()
        let p = try fresh()
        try clickIcon()
        try expect(p.minimized == ["D1", "D2"], "minimized: \(p.minimized.sorted())")
    }

    // AXMinimized only turns true when macOS has finished its animation, so the start is what we time:
    // the moment the window first leaves its place.
    test("dock: windows start minimizing quickly after the click") {
        launch()
        let p = try fresh()
        let place = p.frame("D1")
        try require(clickDockIcon("ProbeA"), "could not find the probe's Dock icon")
        let released = Date()
        try expect(eventually(2) { p.frame("D1") != place }, "never moved")
        let start = Int(Date().timeIntervalSince(released) * 1000)
        try expect(eventually(2) { p.minimized.count == 2 }, "not minimized")
        let end = Int(Date().timeIntervalSince(released) * 1000)
        print("      click to animation start: \(start) ms, to finished: \(end) ms")
        try expect(start < 250, "took \(start) ms to start")
        wait(1)
        try expect(p.minimized.count == 2, "something brought a window back")
    }

    test("dock: clicking again restores them in the same order") {
        launch()
        let p = try fresh()
        try clickIcon()
        try require(p.minimized.count == 2, "not minimized first")
        try clickIcon()
        try expect(p.minimized.isEmpty, "still minimized: \(p.minimized.sorted())")
        try expect(eventually { (p.depth("D1") ?? 99) < (p.depth("D2") ?? 0) }, "D2 ended up in front of D1")
    }

    test("dock: front window mode minimizes one and restores it") {
        launch(["dock.mode": "-string front"])
        let p = try fresh()
        try clickIcon()
        try expect(p.minimized == ["D1"], "minimized: \(p.minimized.sorted())")
        try clickIcon()
        try expect(p.minimized == ["D1", "D2"], "the second window should follow: \(p.minimized.sorted())")
        try clickIcon()
        try expect(p.minimized.count < 2, "nothing came back")
    }

    test("dock: an app that is not active is only activated") {
        launch()
        let p = try fresh()
        let other = launchProbe("ProbeB", ["O1:" + rect(main, 1100, 200, 500, 350)])
        wait(0.8)
        click(point(main, 1300, 350))
        try require(eventually { frontmostPID() == other.pid }, "could not activate the other probe")
        try clickIcon()
        try expect(p.minimized.isEmpty, "minimized an inactive app: \(p.minimized.sorted())")
        try expect(frontmostPID() == p.pid, "the Dock did not activate it")
    }

    test("dock: excluded apps are left alone") {
        launch(["dock.excluded": "-array com.hoverfocus.probe.probea"])
        let p = try fresh()
        try clickIcon()
        try expect(p.minimized.isEmpty, "minimized: \(p.minimized.sorted())")
    }

    test("dock: shift-click is ignored") {
        launch()
        let p = try fresh()
        try clickIcon(flags: .maskShift)
        try expect(p.minimized.isEmpty, "minimized: \(p.minimized.sorted())")
    }

    test("dock: off does nothing") {
        launch(["dock.enabled": "-bool false"])
        let p = try fresh()
        try clickIcon()
        try expect(p.minimized.isEmpty, "minimized: \(p.minimized.sorted())")
    }

    // These would open Dock menus or rearrange the user's Dock, so only the rule is unit tested.
    untested("dock: long press, right click and icon drag")
    untested("dock: full screen windows, folders and Trash")
}
