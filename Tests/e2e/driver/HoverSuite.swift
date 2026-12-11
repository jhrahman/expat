import Cocoa

func hoverSuite() {
    // A1 and B1 overlap on the main display; A2 and B2 sit side by side on the second one.
    var aWindows = ["A1:" + rect(main, 100, 150, 600, 450)]
    var bWindows = ["B1:" + rect(main, 450, 350, 600, 450)]
    if let s = second {
        aWindows.append("A2:" + rect(s, 60, 150, 500, 400))
        bWindows.append("B2:" + rect(s, 620, 150, 500, 400))
    }

    let a = launchProbe("ProbeA", aWindows)
    let b = launchProbe("ProbeB", bWindows)

    let inA1 = point(main, 200, 250)        // only A1
    let inB1 = point(main, 950, 720)        // only B1
    let inA2 = second.map { point($0, 300, 350) }
    let inB2 = second.map { point($0, 860, 350) }

    /// Makes A1 the active, front window with a real click.
    func startOnA1() throws {
        try require(topWindow(at: inA1)?.pid == a.pid, "A1 is covered by another window")
        click(inA1)
        try require(eventually { frontmostPID() == a.pid }, "could not activate probe A")
        a.forget(); b.forget()
    }

    /// A real mouse sends many events, the driver sends one. On failure, say whether a second one would have worked.
    func expectKey(_ p: Probe, _ name: String, at spot: CGPoint) throws {
        if p.saw("key \(name)") { return }
        move(CGPoint(x: spot.x + 3, y: spot.y + 3))
        let afterNudge = p.saw("key \(name)")
        throw Failure(reason: "\(name) did not become key (after a second movement: \(afterNudge ? "it did" : "still not"))", skip: false)
    }

    test("hover: focus follows the pointer without raising") {
        launchDev()
        try startOnA1()
        move(inB1)
        try expect(b.saw("key B1"), "B1 did not become key")
        try expect(eventually { frontmostPID() == b.pid }, "probe B did not become active")
        try expect(a.depth("A1")! < b.depth("B1")!, "B1 was raised above A1")
    }

    test("hover: first click after hover focus reaches the window") {
        launchDev()
        try startOnA1()
        move(inB1)
        try require(b.saw("key B1"), "hover did not focus B1")
        click(inB1)
        try expect(b.saw("mouseDown B1"), "the click was swallowed")
    }

    test("hover: bring to front option raises the window") {
        launchDev(["raiseOnFocus": "-bool true"])
        try startOnA1()
        move(inB1)
        try expect(b.saw("key B1"), "B1 did not become key")
        try expect(eventually { b.depth("B1")! < a.depth("A1")! }, "B1 was not raised")
    }

    test("hover: 500 ms delay waits before focusing") {
        launchDev(["delayMs": "-int 500"])
        try startOnA1()
        move(inB1)
        wait(0.2)
        try expect(!b.news.contains("key B1"), "focused before the delay ran out")
        try expect(b.saw("key B1"), "never focused")
    }

    test("hover: instant delay focuses at once") {
        launchDev(["delayMs": "-int 0"])
        try startOnA1()
        move(inB1)
        try expect(b.saw("key B1", within: 0.4), "not focused within 400 ms")
    }

    test("hover: leaving before the delay cancels the focus") {
        launchDev(["delayMs": "-int 500"])
        try startOnA1()
        move(inB1)
        wait(0.1)
        move(inA1)
        wait(0.9)
        try expect(!b.news.contains("key B1"), "B1 was focused anyway")
    }

    test("hover: waiting for a resting pointer ignores one that keeps moving") {
        launchDev(["delayMs": "-int 500", "hover.waitForRest": "-bool true"])
        try startOnA1()
        // Wanders inside B1 for well over the delay.
        glide(from: inB1, to: CGPoint(x: inB1.x - 150, y: inB1.y), duration: 1.2)
        try expect(!b.news.contains("key B1"), "focused while still moving")
        try expect(b.saw("key B1"), "never focused after stopping")
    }

    test("hover: disabled does nothing") {
        launchDev(["enabled": "-bool false"])
        try startOnA1()
        move(inB1)
        wait(0.8)
        try expect(!b.news.contains("key B1") && frontmostPID() == a.pid, "focus moved while disabled")
    }

    test("hover: dragging across a window does not focus it") {
        launchDev()
        try startOnA1()
        move(inA1)
        press(inA1)
        drag(inB1)
        wait(0.5)
        let moved = b.news.contains("key B1")
        release(inB1)
        try expect(!moved, "B1 was focused during a drag")
    }

    test("hover: reset keeps hover focus working") {
        launchDev()
        try startOnA1()
        DistributedNotificationCenter.default().postNotificationName(Notification.Name("com.hoverfocus.app.dev.reset"),
                                                                     object: nil, userInfo: nil, deliverImmediately: true)
        wait(0.3)
        move(inB1)
        try expect(b.saw("key B1"), "no focus after reset")
    }

    if let inA2, let inB2 {
        test("hover: same app, other display: focus and first click") {
            launchDev()
            try startOnA1()
            try require(topWindow(at: inA2)?.pid == a.pid, "A2 is covered by another window")
            move(inA2)
            try expectKey(a, "A2", at: inA2)
            click(inA2)
            try expect(a.saw("mouseDown A2"), "the click was swallowed")
            move(inA1)
            try expect(a.saw("key A1"), "focus did not return to A1")
        }

        test("hover: other app, other display: focus and first click") {
            launchDev()
            try startOnA1()
            try require(topWindow(at: inB2)?.pid == b.pid, "B2 is covered by another window")
            move(inB2)
            try expectKey(b, "B2", at: inB2)
            click(inB2)
            try expect(b.saw("mouseDown B2"), "the click was swallowed")
        }
    } else {
        untested("hover: second display cases (only one display connected)")
    }

    let java = "/Applications/IntelliJ IDEA.app/Contents/jbr/Contents/Home/bin/java"
    test("hover: Java window is activated, not raised, and takes the first click") {
        try require(FileManager.default.isExecutableFile(atPath: java), "no JetBrains Runtime found")
        let log = out.appendingPathComponent("ProbeJava.log")
        // Overlaps A1 from above and to the right, so a raise is visible.
        let j = Probe(java, [root.appendingPathComponent("Tests/e2e/probe/Probe.java").path, log.path,
                             "\(Int(main.minX) + 550)", "\(Int(main.minY) + 120)", "500", "200"], log: log)
        probes.append(j)
        try require(eventually(30) { j.depth("J1") != nil }, "the Java probe did not open")
        wait(1)
        launchDev()
        try startOnA1()
        let inJ = point(main, 950, 220)
        try require(topWindow(at: inJ)?.pid == j.pid, "J1 is covered by another window")
        move(inJ)
        try expect(eventually { frontmostPID() == j.pid }, "the Java app was not activated")
        try expect(a.depth("A1")! < j.depth("J1")!, "the Java window was raised")
        click(inJ)
        try expect(j.saw("mouseDown J1"), "the click was swallowed")
    }

    untested("hover: popups stay open (Chrome)")
}
