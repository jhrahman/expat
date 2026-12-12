import Cocoa

/// The 0.4.1 features with a real pointer: the close button, and the menu bar panel.
func featureSuite() {
    let q1 = "Q1:" + rect(main, 220, 160, 560, 380), q2 = "Q2:" + rect(main, 840, 220, 520, 360)

    func launch(_ extra: [String: String] = [:]) {
        var settings = ["enabled": "-bool false", "quitOnClose.enabled": "-bool true",
                        "quitOnClose.apps": "-array com.hoverfocus.probe.probea"]
        settings.merge(extra) { $1 }
        launchDev(settings)
    }

    func running(_ p: Probe) -> Bool { NSRunningApplication(processIdentifier: p.pid)?.isTerminated == false }

    /// A probe old enough to be past the launch grace.
    func fresh(_ specs: [String], _ app: String = "ProbeA") -> Probe {
        closeProbes()
        wait(0.5)
        let p = launchProbe(app, specs)
        wait(9)
        return p
    }

    func clickClose(_ p: Probe, _ window: String) throws {
        guard let frame = p.frame(window) else { throw Failure(reason: "no window \(window)", skip: true) }
        click(CGPoint(x: frame.minX + 14, y: frame.minY + 14))
    }

    test("feature: clicking the close button of the last window quits the app") {
        launch()
        let p = fresh([q1])
        try clickClose(p, "Q1")
        try expect(eventually(6) { !running(p) }, "still running")
    }

    test("feature: closing one of two windows leaves the app running") {
        launch()
        let p = fresh([q1, q2])
        try clickClose(p, "Q2")
        wait(3)
        try expect(running(p), "quit with a window still open")
        try clickClose(p, "Q1")
        try expect(eventually(6) { !running(p) }, "still running after the last window")
    }

    test("feature: an app that is not chosen stays") {
        launch()
        let p = fresh([q1], "ProbeB")
        try clickClose(p, "Q1")
        wait(3)
        try expect(running(p), "quit")
    }

    test("feature: quit on close works with the other utilities on") {
        launch(["enabled": "-bool true", "snap.enabled": "-bool true", "dock.enabled": "-bool true", "taskbar.enabled": "-bool true"])
        let p = fresh([q1])
        try clickClose(p, "Q1")
        try expect(eventually(6) { !running(p) }, "still running")
    }

    test("feature: the panel opens, stays while the pointer travels, and closes on a click elsewhere") {
        launch(["enabled": "-bool true", "delayMs": "-int 100", "quitOnClose.enabled": "-bool false"])
        let p = fresh([q1])
        try require(pressStatusItem(), "could not press the menu bar icon")
        try expect(panelButton("Window Snap") != nil, "the panel did not open")
        move(CGPoint(x: p.frame("Q1")!.midX, y: p.frame("Q1")!.midY))
        wait(1)
        try expect(panelButton("Window Snap") != nil, "focus moving closed the panel")
        click(CGPoint(x: p.frame("Q1")!.midX, y: p.frame("Q1")!.midY))
        try expect(eventually(2) { panelButton("Window Snap") == nil }, "still open after a click elsewhere")
    }

    test("feature: a tile in the panel switches its utility") {
        launch(["quitOnClose.enabled": "-bool false"])
        try require(pressStatusItem(), "could not press the menu bar icon")
        try require(pressControl(panelButton("Quit on Close")), "no tile")
        let p = fresh([q1])
        try clickClose(p, "Q1")
        try expect(eventually(6) { !running(p) }, "switched on from the panel, but the app stayed")
    }

    // The panel once left Expat the active app with no window, and hover focus heard nothing until a click.
    for (name, close) in [("its icon", false), ("a tile", true)] {
        test("feature: hover focus still works after the panel is closed by \(name)") {
            launch(["enabled": "-bool true", "delayMs": "-int 100", "quitOnClose.enabled": "-bool false"])
            let p = fresh([q1, q2])
            click(CGPoint(x: p.frame("Q1")!.midX, y: p.frame("Q1")!.midY))
            try require(pressStatusItem(), "could not press the menu bar icon")
            if close { try require(pressControl(panelButton("Window Snap")), "no tile") }
            try require(pressStatusItem(), "could not close the panel")
            wait(0.5)
            p.forget()
            move(CGPoint(x: p.frame("Q2")!.midX, y: p.frame("Q2")!.midY))
            try expect(p.saw("key Q2"), "no focus after the panel")
        }
    }

    test("feature: hover focus moves on while the panel is open") {
        launch(["enabled": "-bool true", "delayMs": "-int 100", "quitOnClose.enabled": "-bool false"])
        let p = fresh([q1, q2])
        click(CGPoint(x: p.frame("Q1")!.midX, y: p.frame("Q1")!.midY))
        try require(pressStatusItem(), "could not press the menu bar icon")
        p.forget()
        // Its left edge: the panel hangs over the middle.
        move(CGPoint(x: p.frame("Q2")!.minX + 60, y: p.frame("Q2")!.maxY - 60))
        try expect(p.saw("key Q2"), "no focus with the panel open")
        try expect(panelButton("Window Snap") != nil, "and the panel closed")
    }

    /// Whether macOS lists the dev app as holding the Mac awake.
    func holdingAwake() -> Bool {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g", "assertions"]
        process.standardOutput = pipe
        try? process.run()
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return text.split(separator: "\n").contains { $0.contains("pid \(devPID)(") && $0.contains("Expat keeps awake") }
    }

    test("feature: the Keep Awake tile holds the Mac awake and lets go") {
        launch(["quitOnClose.enabled": "-bool false", "keepAwake.enabled": "-bool false", "keepAwake.lowBattery": "-bool false"])
        try require(pressStatusItem(), "could not press the menu bar icon")
        try require(pressControl(panelButton("Keep Awake")), "no tile")
        try expect(eventually(3) { holdingAwake() }, "not held awake")
        try require(pressControl(panelButton("Keep Awake")), "no tile")
        try expect(eventually(3) { !holdingAwake() }, "still held")
        _ = pressStatusItem()
    }

    test("feature: a color picked from the panel is copied") {
        launch(["quitOnClose.enabled": "-bool false"])
        let p = fresh([q1])
        // The user's clipboard, put back afterwards.
        let board = NSPasteboard.general
        let kept = board.string(forType: .string)
        defer {
            board.clearContents()
            if let kept { board.setString(kept, forType: .string) }
        }
        board.clearContents()
        try require(pressStatusItem(), "could not press the menu bar icon")
        try require(pressControl(panelButton("Pick color")), "no button")
        wait(1.5)
        try expect(panelButton("Window Snap") == nil, "the panel stayed in the way")
        // The magnifier takes this click, and it is over a probe window in any case.
        click(CGPoint(x: p.frame("Q1")!.midX, y: p.frame("Q1")!.midY))
        try expect(eventually(4) { board.string(forType: .string)?.hasPrefix("#") == true },
                   "nothing was copied: \(board.string(forType: .string) ?? "empty")")
        try expect(eventually(3) { panelButton("Window Snap") != nil }, "the panel did not come back with the color")
        _ = pressStatusItem()
    }

    test("feature: Clean up and Uninstall in the panel open their pages") {
        launch(["quitOnClose.enabled": "-bool false"])
        for (button, page) in [("Clean up", "Scan"), ("Uninstall", "Search apps")] {
            try require(pressStatusItem(), "could not press the menu bar icon")
            try require(pressControl(panelButton(button)), "no \(button) button")
            wait(1.5)
            try expect(panelButton("Window Snap") == nil, "the panel stayed open over the window")
            var windows: CFTypeRef?
            AXUIElementCopyAttributeValue(AXUIElementCreateApplication(devPID), kAXWindowsAttribute as CFString, &windows)
            try expect((windows as? [AXUIElement])?.isEmpty == false, "no settings window for \(page)")
        }
        try expect(panelButton("Scan") != nil || panelButton("Enable Uninstaller") != nil, "not on the tool's page")
    }
}
