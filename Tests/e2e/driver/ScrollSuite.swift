import Cocoa

func scrollSuite() {
    // Clear of the settings window, which opens in the middle of the main display.
    let inW = point(main, 250, 400)
    var p: Probe?

    func probe() throws -> Probe {
        if let p, probes.contains(where: { $0 === p }) { return p }
        closeProbes()
        wait(0.5)
        let new = launchProbe("ProbeA", ["W1:" + rect(main, 40, 160, 520, 460)])
        wait(0.8)
        try require(topWindow(at: inW)?.pid == new.pid, "the probe window is covered")
        p = new
        return new
    }

    func launch(_ extra: [String: String] = [:], window: String? = nil) {
        var settings = ["enabled": "-bool false", "scroll.enabled": "-bool true"]
        settings.merge(extra) { $1 }
        launchDev(settings, window: window)
    }

    /// Scrolls once and returns what arrived.
    func one(dy: Int32 = 0, dx: Int32 = 0, from source: ScrollSource = .wheel, flags: CGEventFlags = []) throws -> [Scrolled] {
        let probe = try probe()
        move(inW)
        wait(0.2)
        probe.forget()
        scroll(inW, dy: dy, dx: dx, from: source, flags: flags)
        let got = scrolled(probe)
        try expect(!got.isEmpty, "nothing arrived")
        return got
    }

    let y = { (events: [Scrolled]) in events.reduce(0) { $0 + $1.y } }
    let x = { (events: [Scrolled]) in events.reduce(0) { $0 + $1.x } }
    /// A single untouched notch, which every other case is measured against.
    func plain(dy: Int32 = 0, dx: Int32 = 0) throws -> Scrolled {
        launch(["scroll.enabled": "-bool false"])
        let got = try one(dy: dy, dx: dx)
        try require(got.count == 1, "a plain notch arrived as \(got.count) events")
        return got[0]
    }

    test("scroll: off leaves events alone and holds no event tap") {
        let got = try plain(dy: 1)
        try expect(!got.precise && got.y != 0, "changed: \(got)")
        try expect(devTapCount() == 0, "an event tap exists while off")
    }

    // Step 20 and speed 2.4 make one small notch travel 48 points.
    test("scroll: a notch becomes a glide of the right length and direction") {
        let base = try plain(dy: 1)
        launch()
        try expect(devTapCount() == 1, "no event tap while on")
        let got = try one(dy: 1)
        try expect(got.count >= 6, "only \(got.count) events")
        try expect(got.allSatisfy { $0.precise && $0.y * base.y > 0 }, "wrong kind or direction")
        try expect(abs(abs(y(got)) - 48) <= 2, "travelled \(y(got)), wanted 48")
    }

    test("scroll: the glide is evenly paced and ends in good time") {
        launch()
        let got = try one(dy: 5)
        let gaps = zip(got.dropFirst(), got).map { $0.time - $1.time }
        let span = got.last!.time - got.first!.time
        let usual = gaps.sorted()[gaps.count / 2]
        print("      \(got.count) frames over \(Int(span * 1000)) ms, typical gap \(String(format: "%.1f", usual * 1000)) ms, longest \(String(format: "%.1f", gaps.max()! * 1000)) ms")
        try expect(span > 0.15 && span < 1.2, "lasted \(span) s")
        try expect(usual < 0.021 && gaps.max()! < 0.05, "uneven frames")
    }

    test("scroll: Speed and Step set the distance") {
        launch(["scroll.speed": "-float 4.8"])
        let fast = try one(dy: 1)
        try expect(abs(abs(y(fast)) - 96) <= 2, "double speed travelled \(y(fast))")
        launch(["scroll.step": "-float 60"])
        let long = try one(dy: 1)
        try expect(abs(abs(y(long)) - 144) <= 2, "step 60 travelled \(y(long))")
    }

    test("scroll: Duration sets how long the glide lasts") {
        launch(["scroll.duration": "-float 1"])
        let short = try one(dy: 5)
        launch(["scroll.duration": "-float 5"])
        let long = try one(dy: 5)
        let span = { (e: [Scrolled]) in e.last!.time - e.first!.time }
        try expect(span(long) > span(short) * 2, "\(span(short)) s and \(span(long)) s")
        try expect(abs(y(long) - y(short)) <= 2, "duration changed the distance")
    }

    test("scroll: reverse mouse wheel") {
        let base = try plain(dy: 1)
        launch(["scroll.reverseVertical": "-bool true"])
        let got = try one(dy: 1)
        try expect(y(got) * base.y < 0, "same direction")
        launch(["scroll.reverseVertical": "-bool true", "scroll.smooth": "-bool false"])
        let raw = try one(dy: 1)
        try expect(raw.count == 1 && !raw[0].precise && raw[0].y == -base.y, "without smoothing: \(raw), plain was \(base.y)")
    }

    test("scroll: horizontal reverse is separate from vertical") {
        let sideways = try plain(dx: 1)
        let vertical = try plain(dy: 1)
        launch(["scroll.reverseHorizontal": "-bool true"])
        let h = try one(dx: 1)
        try expect(x(h) * sideways.x < 0, "horizontal not reversed")
        let v = try one(dy: 1)
        try expect(y(v) * vertical.y > 0, "vertical was reversed too")
    }

    test("scroll: trackpad is never smoothed and has its own reverse") {
        launch(["scroll.enabled": "-bool false"])
        let base = try one(dy: 12, from: .trackpad)
        launch(["scroll.reverseVertical": "-bool true"])
        let untouched = try one(dy: 12, from: .trackpad)
        try expect(untouched.count == 1 && untouched[0].y == base[0].y, "the mouse setting touched the trackpad: \(untouched)")
        launch(["scroll.reverseTrackpad": "-bool true"])
        let flipped = try one(dy: 12, from: .trackpad)
        try expect(flipped.count == 1 && flipped[0].y == -base[0].y, "not reversed: \(flipped)")
        let wheel = try one(dy: 1)
        try expect(wheel.count > 3 && y(wheel) * base[0].y > 0, "the trackpad setting touched the mouse")
    }

    test("scroll: a driver's smooth wheel is reversed but not smoothed again") {
        launch(["scroll.enabled": "-bool false"])
        let base = try one(dy: 12, from: .fineWheel)
        launch(["scroll.reverseVertical": "-bool true"])
        let got = try one(dy: 12, from: .fineWheel)
        try expect(got.count == 1 && got[0].y == -base[0].y, "got \(got)")
    }

    test("scroll: the faster key") {
        launch()
        let got = try one(dy: 1, flags: .maskAlternate)
        try expect(abs(abs(y(got)) - 192) <= 3, "travelled \(y(got)), wanted 192")
    }

    test("scroll: the sideways key") {
        launch()
        let got = try one(dy: 1, flags: .maskShift)
        try expect(y(got) == 0 && abs(abs(x(got)) - 48) <= 2, "y \(y(got)) x \(x(got))")
    }

    test("scroll: the no smoothing key, and a different or no key") {
        launch()
        let raw = try one(dy: 1, flags: .maskCommand)
        try expect(raw.count == 1 && !raw[0].precise, "still smoothed: \(raw.count) events")
        launch(["scroll.rawKey": "-string control"])
        let other = try one(dy: 1, flags: .maskControl)
        try expect(other.count == 1, "the chosen key was ignored")
        launch(["scroll.rawKey": "-string none"])
        let none = try one(dy: 1, flags: .maskCommand)
        try expect(none.count > 3, "a key still acted after choosing None")
    }

    test("scroll: excluded apps are left alone") {
        launch(["scroll.excluded": "-array com.hoverfocus.probe.probea", "scroll.reverseVertical": "-bool true"])
        let got = try one(dy: 1)
        launch(["scroll.enabled": "-bool false"])
        let base = try one(dy: 1)
        try expect(got.count == 1 && got[0].y == base[0].y, "changed: \(got)")
    }

    test("scroll: a click stops the glide") {
        launch(["scroll.duration": "-float 5", "scroll.speed": "-float 10"])
        let w = try probe()
        move(inW)
        wait(0.2)
        w.forget()
        scroll(inW, dy: 5)
        wait(0.12)
        press(inW)
        release(inW)
        let got = scrolled(w)
        try expect(!got.isEmpty && abs(y(got)) < 500 * 0.7, "kept going: \(y(got)) of 1200")
    }

    test("scroll: moving the pointer away ends the glide, even inside the same window") {
        launch(["scroll.duration": "-float 5", "scroll.speed": "-float 10"])
        let w = try probe()
        move(inW)
        wait(0.2)
        w.forget()
        scroll(inW, dy: 5)
        wait(0.12)
        // Another part of the same window, as the sidebar is next to the page in Expat's own settings.
        move(point(main, 450, 400))
        let got = scrolled(w)
        try expect(!got.isEmpty && abs(y(got)) < 1200 * 0.7, "kept scrolling under the pointer: \(y(got)) of 1200")
    }

    test("scroll: turning the other way answers at once") {
        let base = try plain(dy: 1)
        launch(["scroll.duration": "-float 5"])
        let w = try probe()
        move(inW)
        wait(0.2)
        w.forget()
        scroll(inW, dy: 5)
        wait(0.15)
        scroll(inW, dy: -1)
        let got = scrolled(w)
        try expect(got.last!.y * base.y < 0, "still going the old way at the end")
    }

    test("scroll: every control in the settings window applies at once") {
        launch(window: "scroll")
        let base = try one(dy: 1)
        try require(base.count > 3, "not smoothing to begin with")

        try require(pressControl(control("AXCheckBox", "Reverse mouse wheel")), "no reverse switch")
        let reversed = try one(dy: 1)
        try expect(y(reversed) * y(base) < 0, "reverse switch did nothing")

        try require(raiseSlider("Speed", times: 4), "no speed slider")
        let faster = try one(dy: 1)
        try expect(abs(y(faster)) > abs(y(base)) + 10, "speed slider did nothing: \(y(faster)) after \(y(base))")

        try require(raiseSlider("Step", times: 4), "no step slider")
        let longer = try one(dy: 1)
        try expect(abs(y(longer)) > abs(y(faster)) + 10, "step slider did nothing")

        let span = { (e: [Scrolled]) in e.last!.time - e.first!.time }
        try require(raiseSlider("Duration", times: 8), "no duration slider")
        let slower = try one(dy: 5)
        try require(pressControl(control("AXButton", "Reset to defaults")), "no reset button")
        let reset = try one(dy: 1)
        try expect(abs(abs(y(reset)) - 48) <= 2 && y(reset) * y(base) < 0, "reset gave \(y(reset)), or undid the direction")
        try expect(span(slower) > 0.3, "duration slider did nothing")

        try require(choose("⌃", in: "Faster"), "no faster key control")
        let chosen = try one(dy: 1, flags: .maskControl)
        try expect(abs(abs(y(chosen)) - 192) <= 3, "the new faster key did nothing: \(y(chosen))")

        try require(pressControl(control("AXCheckBox", "Smooth scrolling")), "no smooth switch")
        try expect(try one(dy: 1).count == 1, "smooth switch did nothing")

        try require(pressControl(control("AXCheckBox", "Reverse trackpad")), "no trackpad switch")
        let pad = try one(dy: 12, from: .trackpad)
        try require(pressControl(control("AXCheckBox", "Enable Scrolling")), "no on/off switch")
        let off = try one(dy: 12, from: .trackpad)
        try expect(pad.count == 1 && off.count == 1 && pad[0].y == -off[0].y, "trackpad switch or on/off did nothing")
        try expect(devTapCount() == 0, "the tap stayed after switching off")
    }

    test("scroll: all utilities on, and Scrolling can be switched off alone") {
        launch(["enabled": "-bool true", "snap.enabled": "-bool true", "dock.enabled": "-bool true"])
        let w = try probe()
        let other = launchProbe("ProbeB", ["O1:" + rect(main, 700, 200, 400, 300)])
        wait(0.8)
        click(point(main, 900, 350))
        w.forget()
        move(inW)
        try expect(w.saw("key W1"), "hover focus stopped working")
        try expect(try one(dy: 1).count > 3, "not smoothing with the others on")
        try require(pressMenuItem("Scrolling"), "could not use the menu")
        wait(0.5)
        try expect(try one(dy: 1).count == 1, "still smoothing after switching Scrolling off")
        other.forget()
        move(point(main, 900, 350))
        try expect(other.saw("key O1"), "hover focus stopped with Scrolling off")
    }

    test("scroll: no CPU used once the glide has ended") {
        launch()
        _ = try one(dy: 5)
        move(neutral)
        wait(2)
        let before = cpuSeconds(devPID)
        wait(8)
        checkUser()
        let used = cpuSeconds(devPID) - before
        try expect(used < 0.02, "used \(used) s of CPU")
    }

    test("scroll: if the app dies, scrolling is normal again") {
        let base = try plain(dy: 1)
        launch(["scroll.reverseVertical": "-bool true"])
        killDev()
        wait(0.5)
        let got = try one(dy: 1)
        try expect(got.count == 1 && got[0].y == base.y, "got \(got)")
    }

    untested("scroll: a real wheel's feel, and brand drivers such as Logi Options")
}
