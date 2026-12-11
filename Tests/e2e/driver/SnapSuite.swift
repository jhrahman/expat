import Cocoa

/// The frame a snapped window should end up with, in CG coordinates.
func visibleFrame(_ display: CGRect) -> CGRect {
    let height = NSScreen.screens[0].frame.height
    let flip = { (r: CGRect) in CGRect(x: r.minX, y: height - r.maxY, width: r.width, height: r.height) }
    return flip(NSScreen.screens.first { flip($0.frame) == display }!.visibleFrame)
}

func close(_ a: CGRect?, _ b: CGRect) -> Bool {
    guard let a else { return false }
    return abs(a.minX - b.minX) < 5 && abs(a.minY - b.minY) < 5 && abs(a.width - b.width) < 5 && abs(a.height - b.height) < 5
}

/// The preview is the only window the dev app puts at this level.
private func previewFrame() -> CGRect? {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.first { $0[kCGWindowOwnerName as String] as? String == "Expat Dev"
        && $0[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.floatingWindow)) }
        .flatMap { CGRect(dictionaryRepresentation: $0[kCGWindowBounds as String] as! NSDictionary) }
}

/// Moves the pointer with the button held, in steps like a real drag.
func dragPath(from: CGPoint, to: CGPoint) {
    for step in 1...8 {
        let t = CGFloat(step) / 8
        drag(CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
    }
}

func snapSuite() {
    let start = CGRect(x: main.minX + 300, y: main.minY + 300, width: 600, height: 400)
    /// A fresh window for each case, so one result never leaks into the next.
    func fresh(fixed: Bool = false) throws -> Probe {
        closeProbes()
        let probe = launchProbe("ProbeA", ["S1:\(Int(start.minX)),\(Int(start.minY)),600,400" + (fixed ? ":fixed" : "")])
        wait(0.5)
        try require(close(probe.frame("S1"), start), "the probe window did not open where asked")
        click(CGPoint(x: start.midX, y: start.midY))
        return probe
    }
    let title = CGPoint(x: start.midX, y: start.minY + 12)
    let topOfMain = CGPoint(x: main.midX, y: main.minY)

    func launch(_ extra: [String: String] = [:]) {
        var settings = ["enabled": "-bool false", "snap.enabled": "-bool true"]
        settings.merge(extra) { $1 }
        launchDev(settings)
    }

    /// Press the title bar, drag to `end`, rest, release.
    func dragTitle(to end: CGPoint, from: CGPoint, rest: TimeInterval = 0.5) {
        move(from)
        press(from)
        dragPath(from: from, to: end)
        wait(rest)
        release(end)
        wait(0.6)
    }

    test("snap: drag to the top fills the display") {
        launch()
        let p = try fresh()
        dragTitle(to: topOfMain, from: title)
        try expect(close(p.frame("S1"), visibleFrame(main)), "frame is \(p.frame("S1")!), wanted \(visibleFrame(main))")
    }

    test("snap: the window fills quickly after release") {
        launch()
        let p = try fresh()
        move(title)
        press(title)
        dragPath(from: title, to: topOfMain)
        wait(0.5)
        let released = Date()
        release(topOfMain)
        try expect(eventually(2) { close(p.frame("S1"), visibleFrame(main)) }, "did not snap")
        let ms = Int(Date().timeIntervalSince(released) * 1000)
        print("      release to filled: \(ms) ms")
        try expect(ms < 250, "took \(ms) ms")
    }

    test("snap: preview shows in the zone and cancels on leaving") {
        launch()
        let p = try fresh()
        move(title)
        press(title)
        dragPath(from: title, to: topOfMain)
        let shown = eventually { previewFrame() != nil }
        let away = CGPoint(x: main.midX, y: main.minY + 300)
        dragPath(from: topOfMain, to: away)
        let hidden = eventually { previewFrame() == nil }
        release(away)
        wait(0.5)
        try expect(shown, "no preview")
        try expect(hidden, "preview stayed after leaving the zone")
        try expect(p.frame("S1")!.size == start.size, "the window was resized anyway")
    }

    test("snap: preview off still snaps") {
        launch(["snap.preview": "-bool false"])
        let p = try fresh()
        move(title)
        press(title)
        dragPath(from: title, to: topOfMain)
        wait(0.5)
        let shown = previewFrame() != nil
        release(topOfMain)
        wait(0.6)
        try expect(!shown, "preview appeared")
        try expect(close(p.frame("S1"), visibleFrame(main)), "did not snap")
    }

    test("snap: releasing before the delay does nothing") {
        launch(["snap.dwellMs": "-int 500"])
        let p = try fresh()
        dragTitle(to: topOfMain, from: title, rest: 0)
        try expect(p.frame("S1")!.size == start.size, "snapped before the delay ran out")
    }

    test("snap: instant delay") {
        launch(["snap.dwellMs": "-int 0"])
        let p = try fresh()
        dragTitle(to: topOfMain, from: title, rest: 0.1)
        try expect(close(p.frame("S1"), visibleFrame(main)), "did not snap")
    }

    test("snap: dragging away restores the previous size") {
        launch()
        let p = try fresh()
        dragTitle(to: topOfMain, from: title)
        try require(close(p.frame("S1"), visibleFrame(main)), "did not snap first")
        let grab = CGPoint(x: main.midX, y: p.frame("S1")!.minY + 12)
        let drop = CGPoint(x: main.midX, y: main.minY + 400)
        dragTitle(to: drop, from: grab, rest: 0.1)
        let f = p.frame("S1")!
        try expect(f.size == start.size, "size is \(f.size)")
        try expect(f.insetBy(dx: 0, dy: -2).contains(drop), "the pointer is not on the restored window: \(f)")
    }

    test("snap: restore off keeps the filled size") {
        launch(["snap.restore": "-bool false"])
        let p = try fresh()
        dragTitle(to: topOfMain, from: title)
        try require(close(p.frame("S1"), visibleFrame(main)), "did not snap first")
        let filled = p.frame("S1")!.size
        let grab = CGPoint(x: main.midX, y: p.frame("S1")!.minY + 12)
        dragTitle(to: CGPoint(x: main.midX, y: main.minY + 400), from: grab, rest: 0.1)
        try expect(p.frame("S1")!.size == filled, "size changed from \(filled) to \(p.frame("S1")!.size)")
    }

    // Whether a press near an edge starts a resize is up to macOS, so each case first confirms that it did.
    for (edge, from, midway) in [
        ("top", CGPoint(x: start.midX, y: start.minY + 1), CGPoint(x: start.midX, y: start.minY - 100)),
        ("side", CGPoint(x: start.maxX - 2, y: start.midY), CGPoint(x: start.maxX + 100, y: start.midY)),
    ] {
        test("snap: resizing from the \(edge) and ending at the top is ignored") {
            launch()
            let p = try fresh()
            move(from)
            press(from)
            dragPath(from: from, to: midway)
            wait(0.3)
            let resizing = p.frame("S1")!.size != start.size
            dragPath(from: midway, to: topOfMain)
            wait(0.5)
            release(topOfMain)
            wait(0.6)
            try require(resizing, "pressing there moved the window instead of resizing it")
            let f = p.frame("S1")!
            try expect(!close(f, visibleFrame(main)), "a resize was snapped: \(f)")
        }
    }

    test("snap: a drag inside the window is ignored") {
        launch()
        let p = try fresh()
        dragTitle(to: topOfMain, from: CGPoint(x: start.midX, y: start.midY))
        try expect(close(p.frame("S1"), start), "the window changed: \(p.frame("S1")!)")
    }

    test("snap: fixed-size windows are left alone") {
        launch()
        let p = try fresh(fixed: true)
        dragTitle(to: topOfMain, from: title)
        try expect(p.frame("S1")!.size == start.size, "a fixed window was resized")
    }

    test("snap: off does nothing") {
        launch(["snap.enabled": "-bool false"])
        let p = try fresh()
        dragTitle(to: topOfMain, from: title)
        try expect(p.frame("S1")!.size == start.size, "snapped while off")
    }

    if let second {
        test("snap: from the main display to the other one and back") {
            launch()
            let p = try fresh()
            let there = CGPoint(x: second.midX, y: second.minY)
            dragTitle(to: there, from: title)
            try expect(close(p.frame("S1"), visibleFrame(second)), "frame is \(p.frame("S1")!), wanted \(visibleFrame(second))")
            let grab = CGPoint(x: second.midX, y: p.frame("S1")!.minY + 12)
            dragTitle(to: topOfMain, from: grab)
            try expect(close(p.frame("S1"), visibleFrame(main)), "did not fill the main display on the way back")
        }

        // A normal window that lives on the other display from the start.
        let there = CGRect(x: second.minX + 300, y: second.minY + 250, width: 600, height: 400)
        let thereTitle = CGPoint(x: there.midX, y: there.minY + 12)
        func freshThere() throws -> Probe {
            closeProbes()
            let probe = launchProbe("ProbeA", ["S1:\(Int(there.minX)),\(Int(there.minY)),600,400"])
            wait(0.5)
            try require(close(probe.frame("S1"), there), "the probe window did not open where asked")
            click(CGPoint(x: there.midX, y: there.midY))
            return probe
        }

        test("snap: secondary display window fills its own display, then restores") {
            launch()
            let p = try freshThere()
            dragTitle(to: CGPoint(x: second.midX, y: second.minY), from: thereTitle)
            try expect(close(p.frame("S1"), visibleFrame(second)), "frame is \(p.frame("S1")!), wanted \(visibleFrame(second))")
            let grab = CGPoint(x: second.midX, y: p.frame("S1")!.minY + 12)
            dragTitle(to: CGPoint(x: second.midX, y: second.minY + 400), from: grab, rest: 0.1)
            try expect(p.frame("S1")!.size == there.size, "size is \(p.frame("S1")!.size)")
        }

        test("snap: secondary display window dragged to the top of the main display") {
            launch()
            let p = try freshThere()
            dragTitle(to: topOfMain, from: thereTitle)
            try expect(close(p.frame("S1"), visibleFrame(main)), "frame is \(p.frame("S1")!), wanted \(visibleFrame(main))")
        }
    } else {
        untested("snap: second display (only one connected)")
    }

    test("snap: dragging with hover focus on does not focus other windows") {
        closeProbes()
        let a = launchProbe("ProbeA", ["S1:\(Int(start.minX)),\(Int(start.minY)),600,400"])
        let b = launchProbe("ProbeB", ["H1:\(Int(main.minX) + 1000),\(Int(main.minY) + 150),500,400"])
        wait(0.5)
        click(CGPoint(x: start.midX, y: start.midY))
        launch(["enabled": "-bool true"])
        a.forget()
        b.forget()
        move(title)
        press(title)
        dragPath(from: title, to: CGPoint(x: main.minX + 1200, y: main.minY + 300))
        wait(0.6)
        let focused = b.news.contains("key H1")
        release(CGPoint(x: main.minX + 1200, y: main.minY + 300))
        try expect(!focused, "hover focus fired during a window drag")
    }

    untested("snap: dragging a file is ignored")
    untested("snap: full screen windows and dialogs")
}
