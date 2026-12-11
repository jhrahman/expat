import Cocoa

private func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
}

private func rectOf(_ e: AXUIElement) -> CGRect {
    var p = CGPoint.zero, s = CGSize.zero
    if let v = attr(e, kAXPositionAttribute) { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
    if let v = attr(e, kAXSizeAttribute) { AXValueGetValue(v as! AXValue, .cgSize, &s) }
    return CGRect(origin: p, size: s)
}

struct BarButton { let label: String; let frame: CGRect }

/// The bars on screen, as the window server sees them.
func barFrames() -> [CGRect] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { w in
        guard w[kCGWindowOwnerPID as String] as? pid_t == devPID,
              w[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.floatingWindow)),
              let b = CGRect(dictionaryRepresentation: w[kCGWindowBounds as String] as! NSDictionary), b.height < 60 else { return nil }
        return b
    }
}

/// Every button on every bar, read as VoiceOver would.
func barButtons() -> [BarButton] {
    func walk(_ e: AXUIElement, into found: inout [BarButton]) {
        if attr(e, kAXRoleAttribute) as? String == "AXButton", let label = attr(e, kAXDescriptionAttribute) as? String, label.contains(": ") {
            found.append(BarButton(label: label, frame: rectOf(e)))
        }
        for child in attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(child, into: &found) }
    }
    var found: [BarButton] = []
    let onScreen = barFrames()
    for window in attr(AXUIElementCreateApplication(devPID), kAXWindowsAttribute) as? [AXUIElement] ?? []
    where onScreen.contains(where: { abs($0.minX - rectOf(window).minX) < 2 && abs($0.width - rectOf(window).width) < 2 }) {
        walk(window, into: &found)
    }
    return found
}

/// How solid each bar is: 1 unless something left it see-through.
func barAlphas() -> [Double] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { w in
        guard w[kCGWindowOwnerPID as String] as? pid_t == devPID,
              w[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.floatingWindow)) else { return nil }
        return w[kCGWindowAlpha as String] as? Double
    }
}

func barButton(_ title: String) -> BarButton? {
    barButtons().first { $0.label.split(separator: ",")[0].hasSuffix(": \(title)") }
}

/// Clicks a bar button, after making sure that is really what is under the pointer.
func clickBar(_ title: String, button: CGMouseButton = .left, settle: TimeInterval = 1.2) -> Bool {
    guard eventually(4, { barButton(title) != nil }), let target = barButton(title) else { return false }
    let p = CGPoint(x: target.frame.midX, y: target.frame.midY)
    move(p)
    var hit: AXUIElement?
    guard AXUIElementCopyElementAtPosition(AXUIElementCreateApplication(devPID), Float(p.x), Float(p.y), &hit) == .success,
          let hit, (attr(hit, kAXDescriptionAttribute) as? String)?.contains(": \(title)") == true else { return false }
    let types: (CGEventType, CGEventType) = button == .left ? (.leftMouseDown, .leftMouseUp)
        : button == .right ? (.rightMouseDown, .rightMouseUp) : (.otherMouseDown, .otherMouseUp)
    for type in [types.0, types.1] {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: button)!.post(tap: .cghidEventTap)
        wait(0.07)
    }
    wait(settle)
    return true
}

/// An item of a menu the bar has open, by the start of its title.
private func openMenuItem(_ title: String) -> AXUIElement? {
    func find(_ e: AXUIElement, depth: Int) -> AXUIElement? {
        let role = attr(e, kAXRoleAttribute) as? String
        // The app's own menu bar has items of the same names.
        if role == "AXMenuBar" { return nil }
        if role == "AXMenuItem", (attr(e, kAXTitleAttribute) as? String)?.hasPrefix(title) == true { return e }
        for child in attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] where depth < 8 {
            if let found = find(child, depth: depth + 1) { return found }
        }
        return nil
    }
    return find(AXUIElementCreateApplication(devPID), depth: 0)
}

/// What is on screen in `rect`, as a bitmap.
private func capture(_ rect: CGRect) -> NSBitmapImageRep? {
    let file = out.appendingPathComponent("capture.png").path
    run("/usr/sbin/screencapture", ["-x", "-R", "\(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.width)),\(Int(rect.height))", file])
    return NSImage(contentsOfFile: file).flatMap { $0.tiffRepresentation }.flatMap(NSBitmapImageRep.init(data:))
}

private func axWindow(_ p: Probe, _ title: String) -> AXUIElement? {
    (attr(AXUIElementCreateApplication(p.pid), kAXWindowsAttribute) as? [AXUIElement] ?? [])
        .first { attr($0, kAXTitleAttribute) as? String == title }
}

private func setFrame(_ window: AXUIElement, _ frame: CGRect) {
    var origin = frame.origin, size = frame.size
    AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &origin)!)
    AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &size)!)
}

func taskbarSuite() {
    guard let other = second else {
        untested("taskbar: (only one display connected)")
        return
    }
    let on = ["enabled": "-bool false", "taskbar.enabled": "-bool true"]
    // One window of A on each display, plus one of B on the other display.
    let t1 = CGRect(x: other.minX + 80, y: other.minY + 120, width: 600, height: 400)
    let t3 = CGRect(x: other.minX + 760, y: other.minY + 160, width: 500, height: 350)
    let t2 = CGRect(x: main.minX + 120, y: main.minY + 150, width: 600, height: 400)
    let spec = { (name: String, r: CGRect) in "\(name):\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))" }
    var b: Probe?

    func fresh() throws -> (Probe, Probe) {
        closeProbes()
        wait(0.5)
        let pa = launchProbe("ProbeA", [spec("T2", t2), spec("T1", t1)])
        let pb = launchProbe("ProbeB", [spec("T3", t3)])
        wait(0.8)
        let over = topWindow(at: CGPoint(x: t1.midX, y: t1.midY))
        try require(over?.pid == pa.pid, "T1 is covered by \(over.flatMap { NSRunningApplication(processIdentifier: $0.pid)?.localizedName } ?? "nothing") at \(String(describing: over?.bounds)); T1 is at \(String(describing: pa.frame("T1"))), wanted \(t1)")
        b = pb
        return (pa, pb)
    }

    func listed(_ names: [String], within: TimeInterval = 5) -> Bool {
        eventually(within) { Set(barButtons().compactMap { button in ["T1", "T2", "T3"].first { button.label.contains(": \($0)") } }) == Set(names) }
    }

    func focusT1(_ p: Probe) throws {
        click(CGPoint(x: t1.midX, y: t1.midY))
        try require(eventually { isFront(p.pid) }, "could not activate the probe")
        try require(eventually { barButton("T1")?.label.hasSuffix("active") == true }, "the bar does not show T1 as active: \(barButtons().map(\.label))")
    }

    test("taskbar: the screen without the Dock lists its own windows only") {
        launchDev(on)
        _ = try fresh()
        try expect(listed(["T1", "T3"]), "listed: \(barButtons().map(\.label))")
        try expect(barFrames().count == 1 && other.contains(barFrames()[0]), "bars at \(barFrames())")
        // Floating by default: just above the bottom edge, in the middle, only as wide as its buttons.
        let f = barFrames()[0]
        try expect(abs(f.maxY - (visibleFrame(other).maxY - 6)) < 3, "not just above the bottom: \(f)")
        // Whoever is running the tests may have windows of their own on that screen, listed too.
        let buttons = barButtons().map(\.frame)
        try expect(abs(f.midX - other.midX) < 3 && abs(f.width - (buttons.map(\.maxX).max()! - buttons.map(\.minX).min()! + 12)) < 3,
                   "not a centred bar as wide as its buttons: \(f), buttons \(buttons)")
    }

    test("taskbar: every screen gives each its own bar") {
        launchDev(on.merging(["taskbar.screens": "-string every"]) { $1 })
        _ = try fresh()
        try expect(listed(["T1", "T2", "T3"]), "listed: \(barButtons().map(\.label))")
        try expect(barFrames().count == 2, "bars: \(barFrames())")
        try expect(barButton("T2").map { main.contains($0.frame) } == true && barButton("T1").map { other.contains($0.frame) } == true,
                   "a window is on the wrong bar")
    }

    test("taskbar: clicking the active window's button minimizes only that window, and again brings it back") {
        launchDev(on)
        let (p, _) = try fresh()
        try focusT1(p)
        try require(clickBar("T1"), "no button")
        try expect(p.minimized == ["T1"], "minimized: \(p.minimized.sorted())")
        try expect(barButton("T1")?.label.hasSuffix("minimized") == true, "the button does not say so")
        p.forget()
        try require(clickBar("T1"), "the button went away")
        try expect(p.minimized.isEmpty, "did not come back")
        try expect(eventually { isFront(p.pid) } && p.saw("key T1"), "it did not get focus")
    }

    test("taskbar: clicking another window's button focuses it and brings it forward") {
        launchDev(on)
        let (p, q) = try fresh()
        // T3 over T1, so raising is visible.
        setFrame(axWindow(q, "T3")!, t3.offsetBy(dx: -400, dy: 0))
        wait(0.8)
        click(CGPoint(x: t3.minX - 400 + 460, y: t3.midY))
        try require(eventually { isFront(q.pid) }, "could not focus T3")
        wait(0.5)
        p.forget()
        try require(clickBar("T1"), "no button")
        try expect(p.minimized.isEmpty, "it minimized instead")
        try expect(eventually { isFront(p.pid) }, "not focused")
        try expect(eventually { (p.depth("T1") ?? 99) < (q.depth("T3") ?? 0) }, "not brought forward")
    }

    // Every second click must minimize, however many times round, and without clicking the window itself.
    for (name, pause) in [("at a normal pace", 1.2), ("briskly", 0.45)] {
        test("taskbar: minimize and restore keep alternating, \(name)") {
            launchDev(on)
            let (p, _) = try fresh()
            try focusT1(p)
            for round in 1...6 {
                try require(clickBar("T1", settle: pause), "no button")
                try expect(eventually(3) { p.minimized == ["T1"] }, "round \(round): did not minimize")
                try require(clickBar("T1", settle: pause), "no button")
                try expect(eventually(3) { p.minimized.isEmpty }, "round \(round): did not restore")
                try expect(eventually(3) { barButton("T1")?.label.hasSuffix("active") == true }, "round \(round): not highlighted after restoring")
            }
        }
    }

    test("taskbar: a window brought forward from the bar minimizes on the next click") {
        launchDev(on)
        let (p, q) = try fresh()
        for round in 1...5 {
            try require(clickBar("T3"), "no T3 button")
            try require(clickBar("T1"), "no T1 button")
            try expect(p.minimized.isEmpty, "round \(round): bringing T1 forward minimized it")
            try require(clickBar("T1"), "no T1 button")
            try expect(eventually(3) { p.minimized == ["T1"] }, "round \(round): the next click did not minimize")
            try require(clickBar("T1"), "no T1 button")
            try expect(eventually(3) { p.minimized.isEmpty }, "round \(round): did not restore")
        }
        _ = q
    }

    test("taskbar: quick repeated clicks keep up") {
        launchDev(on)
        let (p, _) = try fresh()
        try focusT1(p)
        try require(clickBar("T1", settle: 0.1), "no button")
        try require(clickBar("T1", settle: 2), "no button the second time")
        try expect(p.minimized.isEmpty, "left minimized")
    }

    test("taskbar: a middle click closes that window only") {
        launchDev(on)
        let (p, q) = try fresh()
        try require(listed(["T1", "T3"]), "not listed")
        try require(clickBar("T1", button: .center), "no button")
        try expect(p.frame("T1") == nil && p.frame("T2") != nil && q.frame("T3") != nil, "the wrong windows closed")
        try expect(listed(["T3"]), "still listed: \(barButtons().map(\.label))")
    }

    test("taskbar: the right click menu minimizes and closes") {
        launchDev(on)
        let (p, q) = try fresh()
        try require(listed(["T1", "T3"]), "not listed")
        try require(clickBar("T1", button: .right, settle: 0.8), "no button")
        try expect(openMenuItem("Close window") != nil, "no menu appeared")
        pressControl(openMenuItem("Minimize"))
        wait(1)
        try expect(p.minimized == ["T1"], "minimized: \(p.minimized.sorted())")
        try require(clickBar("T1", button: .right, settle: 0.8), "no button")
        try expect(openMenuItem("Restore") != nil, "a minimized window does not offer Restore")
        pressControl(openMenuItem("Close window"))
        try expect(eventually(4) { barButton("T1") == nil }, "still listed")
        try expect(q.frame("T3") != nil, "the wrong window closed")
    }

    test("taskbar: more windows than fit go behind a +N button that still reaches them") {
        launchDev(on)
        closeProbes()
        wait(0.5)
        // Twenty windows, cascaded on the other screen.
        let many = (1...20).map { spec("W\($0)", CGRect(x: other.minX + 60 + CGFloat($0) * 12, y: other.minY + 60 + CGFloat($0) * 10, width: 500, height: 300)) }
        let p = launchProbe("ProbeA", many)
        let mine = { barButtons().filter { $0.label.hasPrefix("ProbeA: W") }.count }
        try expect(eventually(10) { mine() > 6 && mine() < 20 }, "\(mine()) buttons for 20 windows")
        func overflow() -> AXUIElement? {
            func find(_ e: AXUIElement) -> AXUIElement? {
                if attr(e, kAXRoleAttribute) as? String == "AXButton", (attr(e, kAXDescriptionAttribute) as? String)?.hasSuffix("more windows") == true { return e }
                for child in attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                    if let found = find(child) { return found }
                }
                return nil
            }
            return find(AXUIElementCreateApplication(devPID))
        }
        try require(overflow() != nil, "no +N button")
        // The bar grows as the windows arrive; wait until it has stopped.
        wait(1.5)
        // One that did not fit on the bar.
        let shown = Set(barButtons().map(\.label).flatMap { label in (1...20).filter { label.hasPrefix("ProbeA: W\($0),") || label == "ProbeA: W\($0)" } })
        guard let missing = (1...20).first(where: { !shown.contains($0) }).map({ "W\($0)" }) else {
            throw Failure(reason: "every window fits", skip: true)
        }
        AXUIElementPerformAction(AXUIElementCreateApplication(devPID), kAXRaiseAction as CFString)
        let place = rectOf(overflow()!)
        let spot = CGPoint(x: place.midX, y: place.midY)
        move(spot)
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: spot, mouseButton: .left)!.post(tap: .cghidEventTap)
            wait(0.1)
        }
        wait(1)
        try expect(openMenuItem(missing) != nil, "the overflow menu did not open, or lacks \(missing)")
        p.forget()
        pressControl(openMenuItem(missing))
        try expect(p.saw("key \(missing)", within: 3), "picking it did not focus the window")
    }

    test("taskbar: follows windows moving between screens, renaming, closing and opening") {
        launchDev(on)
        let (p, _) = try fresh()
        try require(listed(["T1", "T3"]), "not listed")
        setFrame(axWindow(p, "T2")!, CGRect(x: other.minX + 200, y: other.minY + 300, width: 500, height: 300))
        try expect(listed(["T1", "T2", "T3"]), "a window moved over was not added: \(barButtons().map(\.label))")
        setFrame(axWindow(p, "T2")!, t2)
        try expect(listed(["T1", "T3"]), "a window moved away stayed")
        kill(p.pid, SIGUSR1)
        try expect(eventually(4) { barButtons().contains { $0.label.contains("T3") } && !barButtons().isEmpty }, "bar lost")
        kill(b!.pid, SIGKILL)
        try expect(eventually(5) { barButton("T3") == nil }, "a closed app's window stayed")
        let c = launchProbe("ProbeA2", [spec("T3", t3)])
        try expect(eventually(8) { barButton("T3") != nil }, "a new window did not appear")
        _ = c
    }

    test("taskbar: a renamed window renames its button") {
        launchDev(on)
        closeProbes()
        wait(0.5)
        let p = launchProbe("ProbeA", [spec("T1", t1)])
        try require(eventually(5) { barButton("T1") != nil }, "not listed")
        kill(p.pid, SIGUSR1)
        try expect(eventually(4) { barButton("Renamed") != nil }, "labels: \(barButtons().map(\.label))")
    }

    test("taskbar: hidden apps are marked, and a click shows them") {
        launchDev(on)
        let (p, _) = try fresh()
        try require(listed(["T1", "T3"]), "not listed")
        NSRunningApplication(processIdentifier: p.pid)?.hide()
        try expect(eventually(4) { barButton("T1")?.label.hasSuffix("hidden") == true }, "labels: \(barButtons().map(\.label))")
        try require(clickBar("T1"), "no button")
        try expect(eventually(4) { p.frame("T1") != nil }, "still hidden")
    }

    test("taskbar: excluded apps are left off") {
        launchDev(on.merging(["taskbar.excluded": "-array com.hoverfocus.probe.probea"]) { $1 })
        _ = try fresh()
        try expect(listed(["T3"]), "listed: \(barButtons().map(\.label))")
    }

    test("taskbar: a window reaching under the bar is moved up, unless that is off") {
        launchDev(on)
        let (p, _) = try fresh()
        try require(eventually(4) { !barFrames().isEmpty }, "no bar")
        let bar = barFrames()[0]
        let tall = CGRect(x: t1.minX, y: t1.minY, width: 600, height: bar.maxY - t1.minY)
        setFrame(axWindow(p, "T1")!, tall)
        try expect(eventually(4) { (p.frame("T1")?.maxY ?? 9999) <= bar.minY + 1 }, "still under: \(String(describing: p.frame("T1")))")
        try expect(p.frame("T1")!.width == 600 && p.frame("T1")!.minY == t1.minY, "it did more than shorten: \(p.frame("T1")!)")
        launchDev(on.merging(["taskbar.moveWindows": "-bool false"]) { $1 })
        setFrame(axWindow(p, "T1")!, tall)
        wait(1.5)
        try expect(p.frame("T1")!.maxY > bar.minY + 10, "moved although off")
    }

    test("taskbar: Window Snap fills down to the bar, and the whole screen without it") {
        launchDev(on.merging(["snap.enabled": "-bool true"]) { $1 })
        let (p, _) = try fresh()
        try require(eventually(4) { !barFrames().isEmpty }, "no bar")
        let bar = barFrames()[0]
        func snap() {
            let title = CGPoint(x: p.frame("T1")!.midX, y: p.frame("T1")!.minY + 12)
            move(title)
            press(title)
            dragPath(from: title, to: CGPoint(x: other.midX, y: other.minY))
            wait(0.5)
            release(CGPoint(x: other.midX, y: other.minY))
            wait(1)
        }
        snap()
        try expect(abs(p.frame("T1")!.maxY - bar.minY) < 3, "filled to \(p.frame("T1")!.maxY), bar starts at \(bar.minY)")
        launchDev(["enabled": "-bool false", "snap.enabled": "-bool true"])
        setFrame(axWindow(p, "T1")!, t1)
        wait(0.8)
        snap()
        try expect(close(p.frame("T1"), visibleFrame(other)), "without the bar: \(p.frame("T1")!)")
    }

    test("taskbar: hiding automatically") {
        launchDev(on.merging(["taskbar.autoHide": "-bool true"]) { $1 })
        let (p, _) = try fresh()
        wait(1.5)
        try expect(barFrames().isEmpty, "visible before the pointer got there")
        move(CGPoint(x: other.midX, y: other.maxY - 1))
        try expect(eventually(3) { !barFrames().isEmpty }, "did not appear at the edge")
        wait(1.5)
        try expect(!barFrames().isEmpty, "hid again while the pointer rested at the edge")
        try require(clickBar("T3", settle: 0.6), "no button")
        move(CGPoint(x: other.midX, y: other.midY))
        try expect(eventually(3) { barFrames().isEmpty }, "did not hide again")
        _ = p
    }

    test("taskbar: stays out of a full screen app's way") {
        launchDev(on)
        let (p, _) = try fresh()
        try focusT1(p)
        AXUIElementSetAttributeValue(axWindow(p, "T1")!, "AXFullScreen" as CFString, kCFBooleanTrue)
        wait(3)
        let over = barFrames().filter { other.contains($0) }
        AXUIElementSetAttributeValue(axWindow(p, "T1")!, "AXFullScreen" as CFString, kCFBooleanFalse)
        wait(3)
        forgetPointer()
        try expect(over.isEmpty, "the bar sat on top of a full screen window")
    }

    // A window crossed on the way down takes focus; the click must still mean the window left behind.
    test("taskbar: with Hover Focus on, passing another window still minimizes the one in use") {
        launchDev(["enabled": "-bool true", "delayMs": "-int 100", "taskbar.enabled": "-bool true"])
        let (p, q) = try fresh()
        setFrame(axWindow(q, "T3")!, CGRect(x: other.minX + 60, y: other.minY + 600, width: 400, height: 220))
        wait(0.8)
        try focusT1(p)
        wait(0.5)
        try require(eventually { barButton("T1") != nil }, "no button")
        q.forget()
        glide(from: CGPoint(x: t1.midX, y: t1.midY), to: CGPoint(x: other.minX + 200, y: other.minY + 700), duration: 0.8)
        try require(q.saw("key T3"), "the other window never took focus")
        try require(clickBar("T1"), "no button")
        try expect(p.minimized == ["T1"], "minimized: \(p.minimized.sorted())")
    }

    test("taskbar: every setting changed in the window applies at once") {
        launchDev(on, window: "taskbar")
        _ = try fresh()
        // A hiding bar stays while the pointer rests on it, so keep the pointer away.
        move(neutral)
        try require(listed(["T1", "T3"]), "not listed")
        try require(choose("Icon", in: "Buttons show"), "no style control")
        try expect(eventually { (barButton("T1")?.frame.width ?? 999) < 50 }, "icons only did not narrow the buttons")
        try require(choose("Name", in: "Buttons show"), "no style control")
        try expect(eventually { (barButton("T1")?.frame.width ?? 0) > 80 }, "names did not widen them again")
        try require(choose("Every screen", in: "Show on"), "no screens control")
        try expect(eventually(4) { barFrames().count == 2 }, "no second bar")
        try require(choose("Without the Dock", in: "Show on"), "no screens control")
        try expect(eventually(4) { barFrames().count == 1 }, "the second bar stayed")
        try require(pressControl(control("AXCheckBox", "Hide automatically")), "no hide switch")
        try expect(eventually { barFrames().isEmpty }, "did not hide")
        try require(pressControl(control("AXCheckBox", "Hide automatically")), "no hide switch")
        try expect(eventually { barFrames().count == 1 }, "did not come back")
        try require(pressControl(control("AXCheckBox", "Enable Taskbar")), "no on/off switch")
        try expect(eventually { barFrames().isEmpty }, "stayed after switching off")
    }

    test("taskbar: no CPU while nothing changes, and nothing left when it stops") {
        launchDev(on)
        _ = try fresh()
        try require(listed(["T1", "T3"]), "not listed")
        move(neutral)
        wait(4)
        let before = cpuSeconds(devPID)
        wait(12)
        let used = cpuSeconds(devPID) - before
        print("      CPU time in 12 idle seconds with the bar showing: \(String(format: "%.4f", used)) s")
        try expect(used < 0.05, "used \(used) s")
        try require(pressMenuItem("Taskbar"), "could not use the menu")
        try expect(eventually { barFrames().isEmpty }, "bar left behind")
        try require(pressMenuItem("Taskbar"), "could not use the menu")
        try expect(listed(["T1", "T3"]), "did not come back")
        killDev()
        wait(0.5)
        let leftOver = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        try expect(!leftOver.contains { $0[kCGWindowOwnerName as String] as? String == "Expat Dev" }, "a window outlived the app")
    }

    test("taskbar: all utilities on together") {
        launchDev(["enabled": "-bool true", "snap.enabled": "-bool true", "dock.enabled": "-bool true",
                   "scroll.enabled": "-bool true", "taskbar.enabled": "-bool true"])
        let (p, _) = try fresh()
        try focusT1(p)
        p.forget()
        scroll(CGPoint(x: t1.midX, y: t1.midY), dy: 1)
        try expect(scrolled(p).count > 3, "no smooth scrolling")
        try require(clickBar("T1"), "no button")
        try expect(p.minimized == ["T1"], "the bar did not minimize")
        try require(clickBar("T1"), "no button")
        try expect(p.minimized.isEmpty, "the bar did not restore")
        // T2 is the app's window on the Dock's screen.
        click(CGPoint(x: t2.midX, y: t2.midY))
        try require(eventually { isFront(p.pid) }, "could not activate")
        try require(clickDockIcon("ProbeA"), "no Dock icon")
        wait(1.5)
        try expect(p.minimized == ["T2"], "Dock Click minimized \(p.minimized.sorted())")
    }

    // Windows arriving one after another keep moving the bar while it is still fading in.
    test("taskbar: the bar ends up fully solid, even when windows change as it appears") {
        closeProbes()
        wait(0.5)
        launchDev(on)
        var opened: [Probe] = []
        for (i, app) in ["ProbeA", "ProbeB", "ProbeA2"].enumerated() {
            opened.append(launchProbe(app, [spec("T\(i + 1)", CGRect(x: other.minX + 80 + CGFloat(i) * 60, y: other.minY + 120, width: 500, height: 300))]))
        }
        try require(eventually(8) { barButton("T3") != nil }, "not listed")
        wait(1.5)
        try expect(!barAlphas().isEmpty && barAlphas().allSatisfy { $0 > 0.99 }, "see-through: \(barAlphas())")
        launchDev(on.merging(["taskbar.autoHide": "-bool true"]) { $1 })
        wait(1.5)
        move(CGPoint(x: other.midX, y: other.maxY - 1))
        wait(0.05)
        kill(opened[0].pid, SIGKILL)
        wait(1.5)
        try expect(!barAlphas().isEmpty && barAlphas().allSatisfy { $0 > 0.99 }, "see-through after sliding in: \(barAlphas())")
    }

    test("taskbar: position and shape change live") {
        launchDev(on, window: "taskbar")
        _ = try fresh()
        move(neutral)
        try require(listed(["T1", "T3"]), "not listed")
        let bar = { barFrames().first ?? .zero }
        try require(choose("Left", in: "Position"), "no position control")
        try expect(eventually { abs(bar().minX - (other.minX + 6)) < 3 }, "not on the left: \(bar())")
        try require(choose("Right", in: "Position"), "no position control")
        try expect(eventually { abs(bar().maxX - (other.maxX - 6)) < 3 }, "not on the right: \(bar())")
        try require(choose("Full width", in: "Shape"), "no shape control")
        try expect(eventually { abs(bar().width - other.width) < 3 }, "not full width: \(bar())")
        try expect(eventually { (barButtons().map(\.frame.maxX).max() ?? 0) > other.maxX - 20 }, "buttons did not stay on the right")
        try require(choose("Center", in: "Position"), "no position control")
        try expect(eventually {
            let buttons = barButtons().map(\.frame)
            return abs((buttons.map(\.minX).min()! + buttons.map(\.maxX).max()!) / 2 - other.midX) < 6
        }, "buttons not centred: \(barButtons().map(\.frame))")
        try require(choose("Floating", in: "Shape"), "no shape control")
        try expect(eventually { abs(bar().midX - other.midX) < 3 && bar().width < other.width - 40 }, "not floating again: \(bar())")
    }

    test("taskbar: the chosen background color is what shows, and clear shows the desktop") {
        launchDev(on.merging(["taskbar.shape": "-string full"]) { $1 }, window: "taskbar")
        _ = try fresh()
        move(neutral)
        try require(listed(["T1", "T3"]), "not listed")
        let bar = barFrames()[0]
        // A patch of bar with no buttons on it.
        let patch = CGRect(x: bar.minX + 8, y: bar.minY + 8, width: 10, height: 10)
        func colorNow() -> NSColor? {
            capture(patch)?.colorAt(x: 5, y: 5)?.usingColorSpace(.sRGB)
        }
        try require(choose("Center", in: "Position"), "no position control")
        try require(choose("Color", in: "Background"), "no background control")
        try require(pressControl(control("AXButton", "Blue bar")), "no color swatches")
        wait(0.5)
        let blue = colorNow()
        try expect(blue.map { $0.blueComponent > $0.redComponent + 0.2 } == true, "not blue: \(String(describing: blue))")
        try require(pressControl(control("AXButton", "Light bar")), "no color swatches")
        wait(0.5)
        try expect(colorNow().map { $0.redComponent > 0.75 } == true, "not light: \(String(describing: colorNow()))")
        try require(choose("Clear", in: "Background"), "no background control")
        wait(0.5)
        try expect(colorNow().map { $0.redComponent < 0.7 || $0.blueComponent > 0.8 } == true, "still painted: \(String(describing: colorNow()))")
    }

    test("taskbar: icons magnify under the pointer, and settle again") {
        launchDev(on.merging(["taskbar.style": "-string icon", "taskbar.background": "-string color", "taskbar.color": "-string #000000"]) { $1 })
        _ = try fresh()
        move(neutral)
        try require(listed(["T1", "T3"]), "not listed")
        wait(0.8)
        let button = barButton("T1")!.frame
        /// How many pixels of the button are not the black bar.
        func inked() -> Int {
            guard let image = capture(button) else { return 0 }
            var count = 0
            for x in stride(from: 0, to: image.pixelsWide, by: 2) {
                for y in stride(from: 0, to: image.pixelsHigh, by: 2) {
                    if let c = image.colorAt(x: x, y: y), c.redComponent + c.greenComponent + c.blueComponent > 0.5 { count += 1 }
                }
            }
            return count
        }
        let resting = inked()
        move(CGPoint(x: button.midX, y: button.midY))
        wait(0.7)
        let grown = inked()
        move(neutral)
        wait(0.7)
        let after = inked()
        print("      icon pixels: resting \(resting), under the pointer \(grown), after \(after)")
        try expect(Double(grown) > Double(resting) * 1.35, "no growth: \(resting) to \(grown)")
        try expect(abs(after - resting) < resting / 8, "did not settle: \(after) against \(resting)")
        launchDev(on.merging(["taskbar.style": "-string icon", "taskbar.magnify": "-bool false",
                              "taskbar.background": "-string color", "taskbar.color": "-string #000000"]) { $1 })
        try require(eventually(6) { barButton("T1") != nil }, "not listed")
        wait(0.8)
        let still = inked()
        let again = barButton("T1")!.frame
        move(CGPoint(x: again.midX, y: again.midY))
        wait(0.7)
        // The hover highlight adds a little; magnification would add much more.
        try expect(Double(inked()) < Double(still) * 1.3, "grew although magnification is off")
        move(neutral)
    }

    // MARK: Nothing else moves

    // The other app sits on top of the app's window on the main screen, as an editor over a browser.
    let editor = CGRect(x: main.minX + 300, y: main.minY + 250, width: 600, height: 400)
    func withEditor() throws -> (Probe, Probe) {
        closeProbes()
        wait(0.5)
        let browser = launchProbe("ProbeA", [spec("T2", t2), spec("T1", t1)])
        let other = launchProbe("ProbeB", [spec("E1", editor)])
        wait(0.8)
        return (browser, other)
    }
    let inEditor = CGPoint(x: editor.maxX - 40, y: editor.maxY - 40)

    for (name, startInEditor) in [("while working in the other app", true), ("while working in the window itself", false)] {
        test("taskbar: minimizing from the bar leaves the other screen alone, \(name)") {
            launchDev(on)
            let (browser, ed) = try withEditor()
            click(inEditor)
            try require(eventually { isFront(ed.pid) }, "could not activate the other app")
            if !startInEditor {
                click(CGPoint(x: t1.midX, y: t1.midY))
                try require(eventually { isFront(browser.pid) }, "could not activate T1")
            }
            try require(eventually(4) { barButton("T1") != nil }, "no button")
            if startInEditor { try require(clickBar("T1"), "no button") }
            try require(clickBar("T1", settle: 2), "no button")
            try expect(browser.minimized == ["T1"], "minimized: \(browser.minimized.sorted())")
            try expect(ed.depth("E1")! < browser.depth("T2")!, "the app's other window jumped in front of the other app")
            try expect(eventually { isFront(ed.pid) }, "focus did not go back to what was being used")
        }
    }

    test("taskbar: restoring from the bar does not drag the app's other windows forward") {
        launchDev(on)
        let (browser, ed) = try withEditor()
        click(inEditor)
        try require(eventually(4) { barButton("T1") != nil }, "no button")
        try require(clickBar("T1"), "no button")
        try require(clickBar("T1"), "no button")
        try require(browser.minimized == ["T1"], "not minimized first")
        try require(clickBar("T1", settle: 2), "no button")
        try expect(browser.minimized.isEmpty, "not restored")
        try expect(ed.depth("E1")! < browser.depth("T2")!, "the app's main screen window came forward")
    }

    test("taskbar: a Dock click does not pull the app's window forward on the other screen") {
        launchDev(["enabled": "-bool false", "dock.enabled": "-bool true"])
        closeProbes()
        wait(0.5)
        let browser = launchProbe("ProbeA", [spec("T1", t1), spec("T2", t2)])
        // On the other screen, over the app's window there.
        let ed = launchProbe("ProbeB", [spec("E1", t1.offsetBy(dx: 200, dy: 100))])
        wait(0.8)
        click(CGPoint(x: t1.maxX - 40 + 200, y: t1.maxY - 40 + 100))
        try require(eventually { isFront(ed.pid) }, "could not activate the other app")
        click(CGPoint(x: t2.midX, y: t2.midY))
        try require(eventually { isFront(browser.pid) }, "could not activate T2")
        try require(clickDockIcon("ProbeA"), "no Dock icon")
        wait(2)
        try expect(browser.minimized == ["T2"], "minimized: \(browser.minimized.sorted())")
        try expect(ed.depth("E1")! < browser.depth("T1")!, "the app's window jumped forward on the other screen")
        // The second click brings it back, again without disturbing the other screen.
        try require(clickDockIcon("ProbeA"), "no Dock icon")
        wait(2)
        try expect(browser.minimized.isEmpty, "not restored: \(browser.minimized.sorted())")
        try expect(eventually { isFront(browser.pid) }, "the restored window did not get focus")
        try expect(ed.depth("E1")! < browser.depth("T1")!, "restoring pulled the other screen's window forward")
    }

    // MARK: Dock Click and screens

    // The everyday case: the same app on both screens, one window handled from the Dock, the other from its bar.
    for (which, spot) in [("the main screen's", CGPoint(x: t2.midX, y: t2.midY)), ("the other screen's", CGPoint(x: t1.midX, y: t1.midY))] {
        test("taskbar: Dock and Taskbar each handle their own screen, starting with \(which) window focused") {
            launchDev(["enabled": "-bool false", "dock.enabled": "-bool true", "taskbar.enabled": "-bool true"])
            let (p, _) = try fresh()
            click(spot)
            try require(eventually { isFront(p.pid) }, "could not activate")
            try require(clickDockIcon("ProbeA"), "no Dock icon")
            wait(2)
            try expect(p.minimized == ["T2"], "the Dock minimized \(p.minimized.sorted())")
            try require(clickDockIcon("ProbeA"), "no Dock icon")
            wait(2)
            try expect(p.minimized.isEmpty, "the Dock did not restore: \(p.minimized.sorted())")
            // Now the other screen's window, from its own bar.
            click(CGPoint(x: t1.midX, y: t1.midY))
            try require(eventually(4) { barButton("T1")?.label.hasSuffix("active") == true }, "T1 not shown as active")
            try require(clickBar("T1", settle: 2), "no button")
            try expect(p.minimized == ["T1"], "the bar minimized \(p.minimized.sorted())")
            try require(clickBar("T1", settle: 2), "no button")
            try expect(p.minimized.isEmpty, "the bar did not restore")
        }
    }

    let dockOn = ["enabled": "-bool false", "dock.enabled": "-bool true"]
    for (name, scope, wanted) in [("only the Dock's screen", "dockDisplay", Set(["T2"])), ("every screen", "everyDisplay", Set(["T1", "T2"]))] {
        test("taskbar: Dock Click set to \(name)") {
            launchDev(dockOn.merging(["dock.scope": "-string \(scope)"]) { $1 })
            let (p, _) = try fresh()
            click(CGPoint(x: t2.midX, y: t2.midY))
            try require(eventually { isFront(p.pid) }, "could not activate")
            try require(clickDockIcon("ProbeA"), "no Dock icon")
            wait(2)
            try expect(p.minimized == wanted, "minimized \(p.minimized.sorted())")
            try require(clickDockIcon("ProbeA"), "no Dock icon")
            wait(2)
            try expect(p.minimized.isEmpty, "not restored: \(p.minimized.sorted())")
        }
    }
}
