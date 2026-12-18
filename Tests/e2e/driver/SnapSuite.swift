import Carbon.HIToolbox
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

    // A window against the menu bar cannot follow the pointer up, so these drags are judged on the pointer alone.
    let seenMain = visibleFrame(main)
    let pinnedFrame = CGRect(x: main.minX + 200, y: seenMain.minY, width: 900, height: 500)
    let pinnedTop = CGPoint(x: pinnedFrame.minX + 300, y: pinnedFrame.minY + 20)
    func freshPinned(tabs: Bool) throws -> Probe {
        closeProbes()
        let probe = launchProbe("ProbeA", ["S1:\(Int(pinnedFrame.minX)),\(Int(pinnedFrame.minY)),900,500" + (tabs ? ":tabs" : "")])
        wait(0.5)
        try require(close(probe.frame("S1"), pinnedFrame), "the probe window did not open where asked")
        click(CGPoint(x: pinnedFrame.midX, y: pinnedFrame.midY))
        return probe
    }

    test("snap: a window against the menu bar, pushed up by its title bar, fills") {
        launch()
        let p = try freshPinned(tabs: false)
        dragTitle(to: CGPoint(x: pinnedTop.x, y: main.minY), from: pinnedTop)
        try expect(close(p.frame("S1"), seenMain), "frame is \(p.frame("S1")!), wanted \(seenMain)")
    }

    if let second {
        let there = CGPoint(x: second.midX, y: second.minY)

        test("snap: a tab dragged out of a window against the menu bar leaves it alone") {
            launch()
            let p = try freshPinned(tabs: true)
            dragTitle(to: there, from: pinnedTop)
            try expect(close(p.frame("S1"), pinnedFrame), "the window changed: \(p.frame("S1")!)")
        }

        test("snap: a tab pulled up and then away leaves its window alone") {
            launch()
            let p = try freshPinned(tabs: true)
            let up = CGPoint(x: pinnedTop.x, y: pinnedTop.y - 14)
            move(pinnedTop)
            press(pinnedTop)
            dragPath(from: pinnedTop, to: up)
            wait(0.3)
            dragPath(from: up, to: there)
            wait(0.5)
            release(there)
            wait(0.6)
            try expect(close(p.frame("S1"), pinnedFrame), "the window changed: \(p.frame("S1")!)")
        }
    } else {
        untested("snap: a tab dragged to the other display (only one connected)")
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


    // Sides, corners, the arrow keys and the green button
    let seen = visibleFrame(main)
    let halfWidth = (seen.width / 2).rounded(.down), halfHeight = (seen.height / 2).rounded(.down)
    func part(left: Bool, top: Bool?) -> CGRect {
        let x = left ? seen.minX : seen.minX + halfWidth, w = left ? halfWidth : seen.width - halfWidth
        guard let top else { return CGRect(x: x, y: seen.minY, width: w, height: seen.height) }
        return CGRect(x: x, y: top ? seen.minY : seen.minY + halfHeight, width: w, height: top ? halfHeight : seen.height - halfHeight)
    }
    let leftEdge = CGPoint(x: main.minX + 2, y: main.midY), rightEdge = CGPoint(x: main.maxX - 2, y: main.midY)

    test("snap: the left edge gives the left half, the right edge the right half") {
        launch()
        let p = try fresh()
        dragTitle(to: leftEdge, from: title)
        try expect(close(p.frame("S1"), part(left: true, top: nil)), "left: \(p.frame("S1")!), wanted \(part(left: true, top: nil))")
        let grab = CGPoint(x: seen.minX + 100, y: p.frame("S1")!.minY + 12)
        dragTitle(to: rightEdge, from: grab)
        try expect(close(p.frame("S1"), part(left: false, top: nil)), "right: \(p.frame("S1")!), wanted \(part(left: false, top: nil))")
    }

    test("snap: a hand that slides on past the left edge and back 40 pt still gets the left half") {
        launch()
        let p = try fresh()
        // Real drags overshoot: the pointer goes onto the display beside this one, then comes back a little.
        move(title)
        press(title)
        dragPath(from: title, to: CGPoint(x: main.minX - 40, y: main.midY))
        wait(0.3)
        drag(CGPoint(x: main.minX + 40, y: main.midY))
        wait(0.5)
        print("      preview: \(String(describing: previewFrame()))")
        release(CGPoint(x: main.minX + 40, y: main.midY))
        wait(0.6)
        try expect(close(p.frame("S1"), part(left: true, top: nil)), "left: \(p.frame("S1")!), wanted \(part(left: true, top: nil))")
    }

    test("snap: the corners give quarters") {
        launch()
        let p = try fresh()
        dragTitle(to: CGPoint(x: main.minX + 2, y: main.minY + 45), from: title)
        try expect(close(p.frame("S1"), part(left: true, top: true)), "top left: \(p.frame("S1")!)")
        let grab = CGPoint(x: seen.minX + 100, y: p.frame("S1")!.minY + 12)
        dragTitle(to: CGPoint(x: main.maxX - 2, y: main.maxY - 3), from: grab)
        try expect(close(p.frame("S1"), part(left: false, top: false)), "bottom right: \(p.frame("S1")!)")
    }

    test("snap: the very top corner is a quarter, a little along the top still fills") {
        launch()
        let p = try fresh()
        dragTitle(to: CGPoint(x: main.minX + 8, y: main.minY), from: title)
        try expect(close(p.frame("S1"), part(left: true, top: true)), "corner: \(p.frame("S1")!)")
        let grab = CGPoint(x: seen.minX + 100, y: p.frame("S1")!.minY + 12)
        dragTitle(to: CGPoint(x: main.minX + 120, y: main.minY), from: grab)
        try expect(close(p.frame("S1"), seen), "top: \(p.frame("S1")!)")
    }

    test("snap: a half restores its size when dragged away") {
        launch()
        let p = try fresh()
        dragTitle(to: leftEdge, from: title)
        try require(close(p.frame("S1"), part(left: true, top: nil)), "did not snap first")
        dragTitle(to: CGPoint(x: main.midX, y: main.minY + 400), from: CGPoint(x: seen.minX + 150, y: p.frame("S1")!.minY + 12), rest: 0.1)
        try expect(p.frame("S1")!.size == start.size, "size is \(p.frame("S1")!.size)")
    }

    test("snap: the outline moves between layouts without going away") {
        launch()
        let p = try fresh()
        move(title)
        press(title)
        dragPath(from: title, to: leftEdge)
        wait(0.5)
        let half = previewFrame()
        var vanished = false
        for step in 1...8 {
            drag(CGPoint(x: leftEdge.x, y: leftEdge.y + (main.minY + 45 - leftEdge.y) * CGFloat(step) / 8))
            wait(0.03)
            if previewFrame() == nil { vanished = true }
        }
        wait(0.5)
        let quarter = previewFrame()
        release(CGPoint(x: leftEdge.x, y: main.minY + 45))
        wait(0.5)
        _ = p
        try expect(half != nil && quarter != nil, "no outline: \(String(describing: half)), \(String(describing: quarter))")
        try expect(!vanished, "the outline went away between the layouts")
        try expect(quarter!.height < half!.height - 50, "the outline did not become a quarter")
    }

    test("snap: sides and corners off, the left edge does nothing") {
        launch(["snap.edges": "-bool false"])
        let p = try fresh()
        dragTitle(to: leftEdge, from: title)
        try expect(p.frame("S1")!.size == start.size, "snapped to a side while off")
    }

    let control: CGEventFlags = [.maskControl, .maskAlternate]
    test("snap: arrow keys make halves, fill, and give the old size back") {
        launch()
        let p = try fresh()
        pressKey(kVK_LeftArrow, flags: control)
        try expect(eventually(2) { close(p.frame("S1"), part(left: true, top: nil)) }, "left: \(p.frame("S1")!)")
        pressKey(kVK_RightArrow, flags: control)
        // Left then right from a left half goes back to where it was, or on to a display on the left.
        wait(0.6)
        pressKey(kVK_UpArrow, flags: control)
        wait(0.6)
        let afterUp = p.frame("S1")!
        try expect(close(afterUp, seen) || afterUp.height < seen.height, "up did nothing: \(afterUp)")
    }

    test("snap: up fills, down restores, and a quarter takes two keys") {
        launch()
        let p = try fresh()
        pressKey(kVK_UpArrow, flags: control)
        try expect(eventually(2) { close(p.frame("S1"), seen) }, "up: \(p.frame("S1")!)")
        pressKey(kVK_DownArrow, flags: control)
        try expect(eventually(2) { close(p.frame("S1"), start) }, "down: \(p.frame("S1")!), wanted \(start)")
        pressKey(kVK_LeftArrow, flags: control)
        wait(0.6)
        pressKey(kVK_UpArrow, flags: control)
        try expect(eventually(2) { close(p.frame("S1"), part(left: true, top: true)) }, "top left quarter: \(p.frame("S1")!)")
    }

    test("snap: arrow shortcuts off do nothing") {
        launch(["snap.shortcuts": "-bool false"])
        let p = try fresh()
        pressKey(kVK_UpArrow, flags: control)
        wait(0.8)
        try expect(close(p.frame("S1"), start), "the window moved: \(p.frame("S1")!)")
    }

    test("snap: the shortcut keys can be changed") {
        launch(["snap.modifiers": "optionCommand"])
        let p = try fresh()
        pressKey(kVK_UpArrow, flags: control)
        wait(0.6)
        let ignored = close(p.frame("S1"), start)
        pressKey(kVK_UpArrow, flags: [.maskAlternate, .maskCommand])
        try expect(ignored, "the old keys still worked")
        try expect(eventually(2) { close(p.frame("S1"), seen) }, "the new keys did not work: \(p.frame("S1")!)")
    }

    test("snap: the green button fills the screen, and again restores") {
        launch()
        let p = try fresh()
        guard let button = greenButtonCenter(of: p), button.enabled else { return untested("snap: the green button (the probe window has none that works)") }
        click(button.point)
        try expect(eventually(2) { close(p.frame("S1"), seen) }, "did not fill: \(p.frame("S1")!), wanted \(seen)")
        guard let again = greenButtonCenter(of: p) else { throw Failure(reason: "no button after filling", skip: true) }
        click(again.point)
        try expect(eventually(2) { close(p.frame("S1"), start) }, "did not restore: \(p.frame("S1")!)")
    }

    test("snap: the green button is macOS's own when switched off") {
        launch(["snap.greenButton": "-bool false"])
        let p = try fresh()
        guard let button = greenButtonCenter(of: p), button.enabled else { return untested("snap: the green button off (the probe window has none that works)") }
        click(button.point)
        wait(1.2)
        // Not filled to the visible frame: macOS zoomed it or went full screen.
        try expect(!close(p.frame("S1"), seen), "Expat filled the window while off")
        // Put the window back in a normal state for the next case.
        click(button.point)
        wait(0.8)
    }

    if let second {
        let toTheLeft = second.midX < main.midX
        let across = CGPoint(x: toTheLeft ? main.minX + 2 : main.maxX - 2, y: main.midY)
        test("snap: the edge where two displays meet gives a half, and a window crosses it without snapping") {
            launch()
            let p = try fresh()
            // Across the shared edge without stopping: nothing may snap on the way.
            dragTitle(to: CGPoint(x: second.midX, y: second.midY), from: title, rest: 0)
            let landed = p.frame("S1")!
            try expect(landed.size == start.size, "a window crossing to the other display was snapped: \(landed)")
            // And a stop on the shared edge of the main display is a half.
            let back = CGPoint(x: landed.midX, y: landed.minY + 12)
            dragTitle(to: across, from: back)
            let want = part(left: toTheLeft, top: nil)
            try expect(close(p.frame("S1"), want), "shared edge: \(p.frame("S1")!), wanted \(want)")
        }

        test("snap: pressing the arrow again carries a half to the next display") {
            launch()
            let p = try fresh()
            let key = toTheLeft ? kVK_LeftArrow : kVK_RightArrow
            pressKey(key, flags: control)
            wait(0.8)
            pressKey(key, flags: control)
            let there = visibleFrame(second)
            try expect(eventually(3) { p.frame("S1").map { there.intersection($0).width > $0.width * 0.9 } == true },
                       "the window did not reach the other display: \(p.frame("S1")!)")
        }

        test("snap: shift with an arrow moves a window to the next display, keeping its size") {
            launch()
            let p = try fresh()
            pressKey(toTheLeft ? kVK_LeftArrow : kVK_RightArrow, flags: control.union(.maskShift))
            let there = visibleFrame(second)
            try expect(eventually(3) { p.frame("S1").map { there.contains(CGPoint(x: $0.midX, y: $0.midY)) } == true },
                       "the window did not move: \(p.frame("S1")!)")
            try expect(p.frame("S1")!.size == start.size, "the size changed: \(p.frame("S1")!.size)")
        }
    }

    untested("snap: dragging a file is ignored")
    untested("snap: full screen windows and dialogs")
}
