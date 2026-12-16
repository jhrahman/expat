import Carbon.HIToolbox
import Cocoa

func switcherSuite() {
    let first = CGRect(x: main.minX + 120, y: main.minY + 160, width: 560, height: 380)
    let second = CGRect(x: main.minX + 760, y: main.minY + 200, width: 560, height: 380)

    func launch(_ extra: [String: String] = [:]) {
        var settings = ["enabled": "-bool false", "switcher.enabled": "-bool true"]
        settings.merge(extra) { $1 }
        launchDev(settings)
    }

    /// Two windows of two apps, the second used last, so the first is the one to switch back to.
    func windows() throws -> (a: Probe, b: Probe) {
        closeProbes()
        let a = launchProbe("ProbeA", ["S1:\(Int(first.minX)),\(Int(first.minY)),560,380"])
        let b = launchProbe("ProbeB", ["H1:\(Int(second.minX)),\(Int(second.minY)),560,380"])
        wait(0.5)
        click(CGPoint(x: first.midX, y: first.midY))
        wait(0.4)
        click(CGPoint(x: second.midX, y: second.midY))
        wait(0.6)
        a.forget()
        b.forget()
        return (a, b)
    }

    test("switcher: a quick tap goes back to the window used before") {
        launch()
        let (a, _) = try windows()
        holding(kVK_Option, .maskAlternate) { pressKey(kVK_Tab, flags: .maskAlternate) }
        try expect(a.saw("key S1", within: 2), "the first window did not get focus")
        try expect(devWindows(at: .popUpMenuWindow).isEmpty, "the panel showed for a quick tap")
    }

    test("switcher: holding shows the windows, and letting go switches") {
        launch()
        let (a, b) = try windows()
        modifier(kVK_Option, down: true, flags: .maskAlternate)
        pressKey(kVK_Tab, flags: .maskAlternate)
        let shown = eventually(2) { !devWindows(at: .popUpMenuWindow).isEmpty }
        pressKey(kVK_Tab, flags: .maskAlternate)
        pressKey(kVK_Tab, flags: [.maskAlternate, .maskShift])
        modifier(kVK_Option, down: false, flags: [])
        let hidden = eventually(2) { devWindows(at: .popUpMenuWindow).isEmpty }
        try expect(shown, "the panel did not appear while the key was held")
        try expect(hidden, "the panel stayed after the key was let go")
        try expect(a.saw("key S1", within: 2) && !b.news.contains("key H1"), "the chosen window did not get focus")
    }

    test("switcher: escape cancels") {
        launch()
        let (a, b) = try windows()
        modifier(kVK_Option, down: true, flags: .maskAlternate)
        pressKey(kVK_Tab, flags: .maskAlternate)
        wait(0.4)
        pressKey(kVK_Escape, flags: .maskAlternate)
        modifier(kVK_Option, down: false, flags: [])
        wait(0.6)
        try expect(a.news.filter { $0 == "key S1" }.isEmpty && b.news.filter { $0 == "resignKey H1" }.isEmpty, "the focus moved after Esc")
        try expect(devWindows(at: .popUpMenuWindow).isEmpty, "the panel stayed after Esc")
    }

    test("switcher: the keys are left alone when off") {
        launch(["switcher.enabled": "-bool false"])
        let (a, _) = try windows()
        holding(kVK_Option, .maskAlternate) { pressKey(kVK_Tab, flags: .maskAlternate) }
        wait(0.6)
        try expect(!a.news.contains("key S1"), "the switcher acted while off")
    }

    untested("switcher: windows from the other display only, and minimized windows (need real windows on two screens)")
    untested("switcher: ⌃ Tab as the shortcut")
}
