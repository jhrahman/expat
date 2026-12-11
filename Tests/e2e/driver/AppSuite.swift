import Cocoa

/// Seconds of CPU time a process has used.
func cpuSeconds(_ pid: pid_t) -> Double {
    var info = proc_taskinfo()
    proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, Int32(MemoryLayout<proc_taskinfo>.size))
    var timebase = mach_timebase_info_data_t()
    mach_timebase_info(&timebase)
    return Double(info.pti_total_user + info.pti_total_system) * Double(timebase.numer) / Double(timebase.denom) / 1e9
}

/// Moves like a hand does, in many small steps.
func glide(from: CGPoint, to: CGPoint, duration: TimeInterval) {
    let steps = max(Int(duration / 0.06), 1)
    for step in 1...steps {
        let t = CGFloat(step) / CGFloat(steps)
        move(CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
    }
}

func appSuite() {
    let start = CGRect(x: main.minX + 200, y: main.minY + 200, width: 600, height: 400)
    let all = ["enabled": "-bool true", "snap.enabled": "-bool true", "dock.enabled": "-bool true", "scroll.enabled": "-bool true"]
    let topOfMain = CGPoint(x: main.midX, y: main.minY)

    func fresh() throws -> Probe {
        closeProbes()
        wait(0.5)
        let p = launchProbe("ProbeA", ["M1:\(Int(start.minX)),\(Int(start.minY)),600,400"])
        wait(0.8)
        try require(close(p.frame("M1"), start), "the probe window did not open where asked")
        click(CGPoint(x: start.midX, y: start.midY))
        return p
    }

    func snapIt() {
        let title = CGPoint(x: start.midX, y: start.minY + 12)
        move(title)
        press(title)
        dragPath(from: title, to: topOfMain)
        wait(0.5)
        release(topOfMain)
        wait(0.6)
    }

    test("app: no CPU used while the mouse is idle") {
        launchDev(all)
        move(neutral)
        wait(4)
        let before = cpuSeconds(devPID)
        wait(15)
        // The check for a moved mouse would not notice a still one, so make sure it stayed.
        checkUser()
        let used = cpuSeconds(devPID) - before
        print("      CPU time in 15 idle seconds: \(String(format: "%.4f", used)) s")
        try expect(used < 0.03, "used \(used) s of CPU while idle")
    }

    test("app: menu switches apply without a restart") {
        launchDev(["enabled": "-bool false"])
        var p = try fresh()
        snapIt()
        try expect(p.frame("M1")!.size == start.size, "snapped while off")
        try require(pressMenuItem("Window Snap"), "could not use the menu")
        wait(0.5)
        p = try fresh()
        snapIt()
        try expect(close(p.frame("M1"), visibleFrame(main)), "did not start from the menu")
        try require(pressMenuItem("Window Snap"), "could not use the menu")
        wait(0.5)
        p = try fresh()
        snapIt()
        try expect(p.frame("M1")!.size == start.size, "did not stop from the menu")
    }

    test("app: all three together, snap then minimize then restore") {
        launchDev(all)
        let p = try fresh()
        snapIt()
        try require(close(p.frame("M1"), visibleFrame(main)), "did not snap")
        click(CGPoint(x: main.midX, y: main.midY))
        try require(clickDockIcon("ProbeA"), "could not find the Dock icon")
        wait(1.5)
        try expect(p.minimized == ["M1"], "not minimized")
        try require(clickDockIcon("ProbeA"), "could not find the Dock icon")
        wait(1.5)
        try expect(p.minimized.isEmpty, "not restored")
        try expect(close(p.frame("M1"), visibleFrame(main)), "came back at another size: \(String(describing: p.frame("M1")))")
    }

    // Utilities are independent: with default hover settings, windows crossed on the way take the focus,
    // and Dock Click has to cope with that by itself.
    for (name, others) in [("one window", ["W1:" + rect(main, 700, 620, 520, 300)]),
                           ("two windows", ["W1:" + rect(main, 560, 620, 220, 300), "W2:" + rect(main, 800, 640, 220, 300)])] {
        test("app: hover focus on, crossing \(name) on the way to the Dock still minimizes") {
            launchDev(["enabled": "-bool true", "delayMs": "-int 100", "dock.enabled": "-bool true"])
            let p = try fresh()
            let between = others.enumerated().map { launchProbe($0.offset == 0 ? "ProbeB" : "ProbeA2", [$0.element]) }
            wait(0.8)
            click(CGPoint(x: start.midX, y: start.midY))
            try require(eventually { frontmostPID() == p.pid }, "could not activate the probe")
            wait(0.5)
            between.forEach { $0.forget() }
            glide(from: CGPoint(x: start.midX, y: start.midY), to: point(main, 960, 930), duration: 1)
            try require(between.contains { $0.news.contains { $0.hasPrefix("key ") } }, "no window in between took the focus")
            try require(clickDockIcon("ProbeA"), "could not find the Dock icon")
            wait(1.5)
            try expect(p.minimized == ["M1"], "not minimized")
        }
    }

    test("app: turning one utility off leaves the others working") {
        launchDev(all)
        try require(pressMenuItem("Hover Focus"), "could not use the menu")
        wait(0.5)
        var p = try fresh()
        snapIt()
        try expect(close(p.frame("M1"), visibleFrame(main)), "Window Snap stopped with Hover Focus off")
        p = try fresh()
        try require(clickDockIcon("ProbeA"), "could not find the Dock icon")
        wait(1.5)
        try expect(p.minimized == ["M1"], "Dock Click stopped with Hover Focus off")
        try require(pressMenuItem("Window Snap"), "could not use the menu")
        wait(0.5)
        try require(clickDockIcon("ProbeA"), "could not find the Dock icon")
        wait(1.5)
        try expect(p.minimized.isEmpty, "Dock Click stopped with Window Snap off")
    }
}
