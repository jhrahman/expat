import Cocoa

// What people actually do, beyond the happy path of each setting.

private func attribute(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
}

private func axWindows(_ pid: pid_t) -> [AXUIElement] {
    attribute(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement] ?? []
}

private func axFrame(_ e: AXUIElement) -> CGRect {
    var p = CGPoint.zero, s = CGSize.zero
    if let v = attribute(e, kAXPositionAttribute) { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
    if let v = attribute(e, kAXSizeAttribute) { AXValueGetValue(v as! AXValue, .cgSize, &s) }
    return CGRect(origin: p, size: s)
}

private func find(_ e: AXUIElement, where match: (AXUIElement) -> Bool) -> AXUIElement? {
    if match(e) { return e }
    for child in attribute(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
        if let found = find(child, where: match) { return found }
    }
    return nil
}

/// Menu bar items of the dev app's own menus, with their shortcut letters.
private func mainMenuItem(_ title: String) -> AXUIElement? {
    guard let bar = attribute(AXUIElementCreateApplication(devPID), kAXMenuBarAttribute) else { return nil }
    return find(bar as! AXUIElement) { attribute($0, kAXRoleAttribute) as? String == "AXMenuItem" && attribute($0, kAXTitleAttribute) as? String == title }
}

func journeySuite() {
    let topOfMain = CGPoint(x: main.midX, y: main.minY)
    let start = CGRect(x: main.minX + 300, y: main.minY + 250, width: 600, height: 400)
    let title = CGPoint(x: start.midX, y: start.minY + 12)
    let snapOn = ["enabled": "-bool false", "snap.enabled": "-bool true"]
    let dockOn = ["enabled": "-bool false", "dock.enabled": "-bool true"]
    let scrollOn = ["enabled": "-bool false", "scroll.enabled": "-bool true"]

    func fresh(_ specs: [String] = ["J1:300,250,600,400"]) throws -> Probe {
        closeProbes()
        wait(0.5)
        // Positions are relative to the main display, which starts at 0,0.
        let p = launchProbe("ProbeA", specs)
        wait(0.8)
        click(point(main, 600, 450))
        try require(eventually { frontmostPID() == p.pid }, "could not activate the probe")
        return p
    }

    func dockClick(settle: TimeInterval = 1.5) throws {
        try require(clickDockIcon("ProbeA"), "could not find the probe's Dock icon")
        wait(settle)
    }

    func dragTitle(from: CGPoint, to: CGPoint) {
        move(from)
        press(from)
        dragPath(from: from, to: to)
        wait(0.4)
        release(to)
        wait(0.8)
    }

    // MARK: Dock Click

    /// A second click soon after the first, with the pointer still on the icon.
    func clickAgain(after pause: TimeInterval) {
        wait(pause)
        let here = cursor()
        CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: here, mouseButton: .left)!.post(tap: .cghidEventTap)
        wait(0.08)
        release(here)
    }

    for (name, specs) in [("one window", ["J1:300,250,600,400"]), ("three windows", ["J3:500,350,600,400", "J2:400,300,600,400", "J1:300,250,600,400"])] {
        test("journey: dock, a quick second click brings \(name) straight back") {
            launchDev(dockOn)
            let p = try fresh(specs)
            try dockClick(settle: 0)
            clickAgain(after: 0.25)
            wait(3)
            try expect(p.minimized.isEmpty, "left minimized: \(p.minimized.sorted())")
        }

        test("journey: dock, a quick third click puts \(name) away again") {
            launchDev(dockOn)
            let p = try fresh(specs)
            try dockClick(settle: 0)
            clickAgain(after: 1.5)
            clickAgain(after: 0.25)
            wait(3)
            try expect(p.minimized.count == specs.count, "minimized only \(p.minimized.sorted())")
        }
    }

    test("journey: dock, a window brought back by hand minimizes again on the next click") {
        launchDev(dockOn)
        let p = try fresh()
        try dockClick()
        try require(p.minimized == ["J1"], "not minimized first")
        AXUIElementSetAttributeValue(axWindows(p.pid)[0], kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        wait(1.5)
        try dockClick()
        try expect(p.minimized == ["J1"], "not minimized again")
    }

    test("journey: dock, a full screen app is left alone") {
        launchDev(dockOn)
        let p = try fresh()
        AXUIElementSetAttributeValue(axWindows(p.pid)[0], "AXFullScreen" as CFString, kCFBooleanTrue)
        wait(2.5)
        forgetPointer()
        dockEdge = CGPoint(x: main.midX, y: main.maxY - 1)
        let clicked = clickDockIcon("ProbeA")
        dockEdge = nil
        wait(1.5)
        let minimized = p.minimized
        AXUIElementSetAttributeValue(axWindows(p.pid)[0], "AXFullScreen" as CFString, kCFBooleanFalse)
        wait(2.5)
        forgetPointer()
        try require(clicked, "the Dock did not appear over the full screen app")
        try expect(minimized.isEmpty, "minimized a full screen window")
    }

    // MARK: Window Snap

    test("journey: snap, a dialog is left alone") {
        launchDev(snapOn)
        let p = try fresh(["J1:300,250,600,400:dialog"])
        dragTitle(from: title, to: topOfMain)
        try expect(p.frame("J1")!.size == start.size, "a dialog was resized")
    }

    test("journey: snap, resizing a filled window by hand makes that its new size") {
        launchDev(snapOn)
        let p = try fresh()
        dragTitle(from: title, to: topOfMain)
        try require(close(p.frame("J1"), visibleFrame(main)), "did not snap")
        var size = CGSize(width: 900, height: 600)
        AXUIElementSetAttributeValue(axWindows(p.pid)[0], kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &size)!)
        wait(0.8)
        let f = p.frame("J1")!
        dragTitle(from: CGPoint(x: f.minX + 300, y: f.minY + 12), to: CGPoint(x: f.minX + 500, y: main.minY + 400))
        try expect(p.frame("J1")!.size == f.size, "went back to an old size: \(p.frame("J1")!.size)")
    }

    test("journey: snap, only the dragged window of an app moves") {
        launchDev(snapOn)
        let p = try fresh(["J2:1000,550,500,300", "J1:300,250,600,400"])
        let other = p.frame("J2")!
        dragTitle(from: title, to: topOfMain)
        try expect(close(p.frame("J1"), visibleFrame(main)), "did not snap")
        try expect(p.frame("J2") == other, "the other window moved")
    }

    // MARK: Scrolling

    let inA = point(main, 250, 450)
    let inB = point(main, 800, 450)
    func scrollProbes() throws -> (Probe, Probe) {
        closeProbes()
        wait(0.5)
        let a = launchProbe("ProbeA", ["J1:" + rect(main, 40, 200, 420, 450)])
        let b = launchProbe("ProbeB", ["J2:" + rect(main, 600, 200, 420, 450)])
        wait(0.8)
        try require(topWindow(at: inA)?.pid == a.pid && topWindow(at: inB)?.pid == b.pid, "a probe window is covered")
        return (a, b)
    }

    test("journey: scroll, quick notches add up") {
        launchDev(scrollOn)
        let (a, _) = try scrollProbes()
        move(inA)
        a.forget()
        for _ in 0..<5 {
            scroll(inA, dy: 1)
        }
        let total = scrolled(a).reduce(0) { $0 + $1.y }
        try expect(abs(abs(total) - 240) <= 4, "five notches travelled \(total), wanted 240")
    }

    test("journey: scroll, moving to another window does not carry the glide there") {
        launchDev(scrollOn.merging(["scroll.duration": "-float 5", "scroll.speed": "-float 10"]) { $1 })
        let (a, b) = try scrollProbes()
        move(inA)
        a.forget()
        b.forget()
        scroll(inA, dy: 5)
        wait(0.1)
        move(inB)
        let spilled = scrolled(b)
        try expect(spilled.count <= 1, "\(spilled.count) events landed in the other window")
    }

    test("journey: scroll works on the other display, and after sleep or a display change") {
        launchDev(scrollOn)
        closeProbes()
        wait(0.5)
        let screen = second ?? main
        let p = launchProbe("ProbeA", ["J1:" + rect(screen, 100, 200, 500, 450)])
        wait(0.8)
        let spot = point(screen, 300, 450)
        try require(topWindow(at: spot)?.pid == p.pid, "the probe window is covered")
        move(spot)
        p.forget()
        scroll(spot, dy: 1)
        try expect(scrolled(p).count > 3, "no glide on that display")
        DistributedNotificationCenter.default().postNotificationName(Notification.Name("com.hoverfocus.app.dev.reset"),
                                                                     object: nil, userInfo: nil, deliverImmediately: true)
        wait(0.5)
        p.forget()
        scroll(spot, dy: 1)
        try expect(scrolled(p).count > 3, "no glide after the reset")
    }

    // MARK: Settings window

    func settingsWindow() -> AXUIElement? { axWindows(devPID).first }

    /// How far below the top of the window a page title sits.
    func titleOffset(_ text: String) -> CGFloat? {
        guard let w = settingsWindow() else { return nil }
        let frame = axFrame(w)
        // The sidebar has the same words, so only look right of it.
        let label = find(w) {
            attribute($0, kAXRoleAttribute) as? String == "AXStaticText" && attribute($0, kAXValueAttribute) as? String == text
                && axFrame($0).minX > frame.minX + 180
        }
        return label.map { axFrame($0).minY - frame.minY }
    }

    test("journey: settings, each tab opens at its top") {
        launchDev(["enabled": "-bool false"], window: "scroll")
        wait(1)
        let bar = settingsWindow().flatMap { find($0) { attribute($0, kAXRoleAttribute) as? String == "AXScrollBar" } }
        try require(bar != nil, "no scroll bar on the long tab")
        AXUIElementSetAttributeValue(bar!, kAXValueAttribute as CFString, 1 as CFNumber)
        wait(0.5)
        try require(pressControl(control("AXButton", "Dock Click")), "no sidebar button")
        let offset = titleOffset("Dock Click")
        try expect(offset.map { $0 > 0 && $0 < 90 } == true, "the title sits at \(String(describing: offset))")
    }

    test("journey: settings, standard menu shortcuts exist and Close works") {
        launchDev(["enabled": "-bool false", "showDockIcon": "-bool true"], window: "general")
        wait(1)
        for (name, key) in [("Settings…", ","), ("Close", "W"), ("Minimize", "M"), ("Quit Expat", "Q")] {
            let item = mainMenuItem(name)
            try expect(item != nil, "no \(name) menu item")
            let shortcut = (attribute(item!, kAXMenuItemCmdCharAttribute) as? String)?.uppercased()
            try expect(shortcut == key.uppercased(), "\(name) has shortcut \(shortcut ?? "none")")
        }
        pressControl(mainMenuItem("Close"))
        try expect(eventually { settingsWindow() == nil }, "the window did not close")
        try require(pressMenuItem("Settings…"), "could not use the menu bar menu")
        try expect(eventually { settingsWindow() != nil }, "the window did not come back")
    }

    test("journey: settings, the window comes back where you left it") {
        launchDev(["enabled": "-bool false"], window: "general")
        wait(1)
        try require(settingsWindow() != nil, "no window")
        var wanted = CGPoint(x: 90, y: 120)
        AXUIElementSetAttributeValue(settingsWindow()!, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &wanted)!)
        wait(0.5)
        let moved = axFrame(settingsWindow()!).origin
        let button = attribute(settingsWindow()!, kAXCloseButtonAttribute)
        pressControl(button.map { $0 as! AXUIElement })
        try require(eventually { settingsWindow() == nil }, "did not close")
        // Reopened while working on the other display, it still goes back to where it was.
        move(point(second ?? main, 300, 300))
        try require(pressMenuItem("Settings…"), "could not use the menu")
        try require(eventually { settingsWindow() != nil }, "did not reopen")
        let back = axFrame(settingsWindow()!).origin
        try expect(abs(back.x - moved.x) < 3 && abs(back.y - moved.y) < 3, "came back at \(back), was \(moved)")
    }

    test("journey: settings, a switch in the window is reflected in the sidebar and menu") {
        launchDev(["enabled": "-bool false"], window: "snap")
        wait(1)
        try require(pressControl(control("AXCheckBox", "Enable Window Snap")), "no switch")
        try expect(control("AXButton", "Window Snap, On") != nil, "the sidebar still says off")
        try require(pressMenuItem("Window Snap"), "could not use the menu")
        wait(0.5)
        try expect(control("AXButton", "Window Snap, Off") != nil, "the sidebar did not follow the menu")
    }

    test("journey: settings, removing an excluded app applies at once") {
        launchDev(dockOn.merging(["dock.excluded": "-array com.hoverfocus.probe.probea"]) { $1 }, window: "dock")
        closeProbes()
        wait(0.5)
        let p = launchProbe("ProbeA", ["J1:" + rect(main, 40, 200, 500, 400)])
        wait(0.8)
        try require(pressControl(control("AXButton", "Remove")), "no remove button")
        click(point(main, 200, 420))
        try require(eventually { frontmostPID() == p.pid }, "could not activate the probe")
        try dockClick()
        try expect(p.minimized == ["J1"], "still treated as excluded")
    }
}
