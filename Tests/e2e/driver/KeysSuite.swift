import Carbon.HIToolbox
import Cocoa

func keysSuite() {
    let place = CGRect(x: main.minX + 300, y: main.minY + 250, width: 560, height: 380)

    func launch(_ extra: [String: String] = [:]) {
        var settings = ["enabled": "-bool false", "keys.enabled": "-bool true", "keys.quitHold": "-float 0.5"]
        settings.merge(extra) { $1 }
        launchDev(settings)
    }

    func probe() throws -> Probe {
        closeProbes()
        let p = launchProbe("ProbeA", ["S1:\(Int(place.minX)),\(Int(place.minY)),560,380"])
        wait(0.5)
        click(CGPoint(x: place.midX, y: place.midY))
        wait(0.4)
        return p
    }

    func command(_ body: () -> Void) { holding(kVK_Command, .maskCommand, body) }

    test("keys: a short ⌘Q does not quit, a held one does") {
        launch()
        let p = try probe()
        command { pressKey(kVK_ANSI_Q, flags: .maskCommand, hold: 0.15) }
        wait(0.8)
        try expect(alive(p), "a short ⌘Q quit the app")
        command {
            keyEdge(kVK_ANSI_Q, down: true, flags: .maskCommand)
            wait(0.2)
            let hint = eventually(1) { !devWindows(at: .popUpMenuWindow).isEmpty }
            if !hint { print("      no hint seen while holding") }
            wait(0.6)
            keyEdge(kVK_ANSI_Q, down: false, flags: .maskCommand)
        }
        try expect(eventually(3) { !alive(p) }, "a held ⌘Q did not quit the app")
    }

    test("keys: letting go before the hold time is up cancels") {
        launch(["keys.quitHold": "-float 1.2"])
        let p = try probe()
        command {
            keyEdge(kVK_ANSI_Q, down: true, flags: .maskCommand)
            wait(0.5)
            keyEdge(kVK_ANSI_Q, down: false, flags: .maskCommand)
        }
        wait(1.6)
        try expect(alive(p), "the app quit although the key was let go early")
    }

    test("keys: an excluded app quits at once") {
        launch(["keys.quitExcluded": "-array com.hoverfocus.probe.picka"])
        let p = try probe()
        // The probe has no Quit command, so its answer to a ⌘Q that got through is to stay: what is checked
        // is that no hint was shown and nothing is waiting.
        command { pressKey(kVK_ANSI_Q, flags: .maskCommand, hold: 0.1) }
        wait(0.4)
        try expect(devWindows(at: .popUpMenuWindow).isEmpty, "a hint was shown for an excluded app")
        _ = alive(p)
    }

    test("keys: off leaves ⌘Q alone") {
        launch(["keys.enabled": "-bool false"])
        let p = try probe()
        command { pressKey(kVK_ANSI_Q, flags: .maskCommand, hold: 0.1) }
        wait(0.4)
        try expect(devWindows(at: .popUpMenuWindow).isEmpty && alive(p), "Quit Guard acted while off")
    }

    untested("keys: Finder cut and paste, Return, F2 and Delete (need a real Finder with a folder, so only checked by hand)")
    untested("keys: press twice (the probe has no Quit command to show whether the second press went through)")
}
