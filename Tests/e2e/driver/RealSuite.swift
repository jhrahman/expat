import Cocoa

// Real apps, started from where they are installed with a throwaway profile. Never run a copy of an app:
// self-updating apps then register the copy with their updater. Their Dock icon is the user's, so it is not clicked.

private func windowFrame(_ pid: pid_t) -> CGRect? {
    windows().first { $0.pid == pid && $0.bounds.height > 200 }?.bounds
}

private func start(_ executable: String, _ args: [String], name: String) throws -> Probe {
    try require(FileManager.default.isExecutableFile(atPath: executable), "\(name) is not installed")
    let p = Probe(executable, args, log: out.appendingPathComponent("\(name).log"))
    probes.append(p)
    return p
}

func realSuite() {
    let a = CGRect(x: main.minX + 100, y: main.minY + 150, width: 600, height: 450)
    let topOfMain = CGPoint(x: main.midX, y: main.minY)

    struct App {
        let name: String
        /// A point in the empty part of the title bar.
        let title: (CGRect) -> CGPoint
        let launch: () throws -> Probe
    }

    let profile = { (name: String) in out.appendingPathComponent("\(name)-profile").path }
    let apps = [
        App(name: "Chrome", title: { CGPoint(x: $0.maxX - 150, y: $0.minY + 14) }) {
            try start("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
                      ["--user-data-dir=" + profile("chrome"), "--no-first-run", "--no-default-browser-check", "--use-mock-keychain",
                       "--window-position=\(Int(main.minX) + 750),\(Int(main.minY) + 250)", "--window-size=800,550", "data:text/html,<title>ExpatProbeChrome</title>"],
                      name: "Chrome")
        },
        App(name: "VSCode", title: { CGPoint(x: $0.maxX - 180, y: $0.minY + 10) }) {
            // Its updater cache is shared with the user's VS Code, so keep this instance from using it.
            let user = URL(fileURLWithPath: profile("code")).appendingPathComponent("User")
            try FileManager.default.createDirectory(at: user, withIntermediateDirectories: true)
            try #"{"update.mode": "none", "extensions.autoUpdate": false, "telemetry.telemetryLevel": "off"}"#
                .write(to: user.appendingPathComponent("settings.json"), atomically: true, encoding: .utf8)
            let file = URL(fileURLWithPath: profile("code")).appendingPathComponent("ExpatProbe.txt")
            try "probe".write(to: file, atomically: true, encoding: .utf8)
            return try start("/Applications/Visual Studio Code.app/Contents/MacOS/Code",
                             ["--user-data-dir", profile("code"), "--extensions-dir", profile("code-ext"), "--disable-extensions",
                              "--disable-workspace-trust", "--skip-welcome", "--skip-release-notes", "--use-mock-keychain", "--new-window", file.path],
                             name: "VSCode")
        },
        App(name: "Java", title: { CGPoint(x: $0.midX, y: $0.minY + 12) }) {
            let java = "/Applications/IntelliJ IDEA.app/Contents/jbr/Contents/Home/bin/java"
            try require(FileManager.default.isExecutableFile(atPath: java), "no JetBrains Runtime found")
            let log = out.appendingPathComponent("ProbeJava.log")
            let j = Probe(java, [root.appendingPathComponent("Tests/e2e/probe/Probe.java").path, log.path,
                                 "\(Int(main.minX) + 750)", "\(Int(main.minY) + 250)", "700", "500"], log: log)
            probes.append(j)
            return j
        },
    ]

    for app in apps {
        var other: Probe?
        var real: Probe?

        /// The real app and a plain probe next to it.
        func fresh() throws -> (Probe, Probe) {
            if let real, let other { return (real, other) }
            closeProbes()
            wait(1)
            other = launchProbe("ProbeB", ["O1:\(Int(a.minX)),\(Int(a.minY)),600,450"])
            let p = try app.launch()
            try require(eventually(40) { windowFrame(p.pid) != nil }, "\(app.name) did not open a window")
            wait(4)
            real = p
            return (p, other!)
        }

        /// Makes the plain probe active, then clicks the real app's title bar to make it active.
        func activate(_ p: Probe) throws {
            let f = windowFrame(p.pid)!
            try require(topWindow(at: app.title(f))?.pid == p.pid, "its title bar is covered")
            click(app.title(f))
            try require(eventually { isFront(p.pid) }, "could not activate \(app.name)")
            // Long enough that the next press is not a double click.
            wait(0.8)
        }

        test("real: \(app.name) gets focus on hover without being raised") {
            let (p, o) = try fresh()
            launchDev()
            click(CGPoint(x: a.minX + 100, y: a.minY + 200))
            try require(eventually { frontmostPID() == o.pid }, "could not activate the other probe")
            let f = windowFrame(p.pid)!
            // The part of the real window that the probe does not cover.
            let spot = CGPoint(x: f.maxX - 60, y: f.maxY - 60)
            try require(topWindow(at: spot)?.pid == p.pid && !a.contains(spot), "no clear spot to hover")
            move(spot)
            try expect(eventually(4) { isFront(p.pid) }, "\(app.name) did not become active")
            let order = windows().map(\.pid)
            try expect(order.firstIndex(of: o.pid)! < order.firstIndex(of: p.pid)!, "\(app.name) was raised")
        }

        test("real: \(app.name) snaps to the top and restores") {
            let (p, _) = try fresh()
            launchDev(["enabled": "-bool false", "snap.enabled": "-bool true"])
            try activate(p)
            let before = windowFrame(p.pid)!
            let from = app.title(before)
            move(from)
            press(from)
            dragPath(from: from, to: topOfMain)
            wait(0.7)
            release(topOfMain)
            wait(1.2)
            let filled = windowFrame(p.pid)!
            try expect(close(filled, visibleFrame(main)), "frame is \(filled), wanted \(visibleFrame(main))")
            let grab = app.title(filled)
            let drop = CGPoint(x: grab.x, y: main.minY + 300)
            move(grab)
            press(grab)
            dragPath(from: grab, to: drop)
            wait(0.2)
            release(drop)
            wait(1.2)
            let back = windowFrame(p.pid)!
            try expect(abs(back.width - before.width) < 5 && abs(back.height - before.height) < 5,
                       "came back as \(back.size), was \(before.size)")
        }

        test("real: \(app.name) is listed on the Taskbar and minimizes and returns from it") {
            let (p, _) = try fresh()
            launchDev(["enabled": "-bool false", "taskbar.enabled": "-bool true", "taskbar.screens": "-string every"])
            try activate(p)
            var all: CFTypeRef?, value: CFTypeRef?
            AXUIElementCopyAttributeValue(AXUIElementCreateApplication(p.pid), kAXWindowsAttribute as CFString, &all)
            try require((all as? [AXUIElement])?.isEmpty == false, "no window to ask for its title")
            AXUIElementCopyAttributeValue((all as! [AXUIElement])[0], kAXTitleAttribute as CFString, &value)
            let title = value as? String ?? ""
            try expect(eventually(6) { barButton(title) != nil }, "\(app.name) is not listed as \(title)")
            // Never click unless the button can only be the test window.
            try require(barButtons().filter { $0.label.contains(": \(title)") }.count == 1, "more than one window is called \(title)")
            try require(eventually(4) { barButton(title)?.label.hasSuffix("active") == true }, "not shown as active")
            try require(clickBar(title, settle: 2), "could not click it")
            try expect(p.minimized.count == 1, "did not minimize")
            try require(clickBar(title, settle: 2), "could not click it again")
            try expect(p.minimized.isEmpty, "did not come back")
        }
        // Electron apps report their focused window late or not at all, so go round several times,
        // with Hover Focus on as many people have it, never clicking inside the window again.
        test("real: \(app.name) keeps minimizing and returning from the Taskbar") {
            let (p, _) = try fresh()
            launchDev(["enabled": "-bool true", "delayMs": "-int 250", "taskbar.enabled": "-bool true", "taskbar.screens": "-string every",
                       "snap.enabled": "-bool true", "dock.enabled": "-bool true"])
            try activate(p)
            var all: CFTypeRef?, value: CFTypeRef?
            AXUIElementCopyAttributeValue(AXUIElementCreateApplication(p.pid), kAXWindowsAttribute as CFString, &all)
            try require((all as? [AXUIElement])?.isEmpty == false, "no window to ask for its title")
            AXUIElementCopyAttributeValue((all as! [AXUIElement])[0], kAXTitleAttribute as CFString, &value)
            let title = value as? String ?? ""
            try require(eventually(6) { barButton(title) != nil }, "not listed")
            try require(barButtons().filter { $0.label.contains(": \(title)") }.count == 1, "more than one window is called \(title)")
            for round in 1...5 {
                try require(clickBar(title, settle: 1.2), "could not click")
                try expect(eventually(3) { windowFrame(p.pid) == nil }, "round \(round): did not minimize (button says \(barButton(title)?.label ?? "?"))")
                try require(clickBar(title, settle: 1.2), "could not click")
                try expect(eventually(3) { windowFrame(p.pid) != nil }, "round \(round): did not restore")
                try expect(eventually(3) { barButton(title)?.label.hasSuffix("active") == true }, "round \(round): not highlighted after restoring")
            }
        }
        closeProbes()
    }
    // Synthetic smooth events have to move real content, including in apps that count in lines.
    let smooth = ["enabled": "-bool false", "scroll.enabled": "-bool true"]
    let inside = point(main, 1100, 500)

    test("real: Chrome scrolls its page by the whole glide") {
        closeProbes()
        wait(1)
        // The page puts its scroll position in the title.
        let page = "data:text/html,<title>0</title><body style='height:20000px'><script>onscroll=()=>document.title=Math.round(scrollY)</script>"
        let c = try start("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
                          ["--user-data-dir=" + profile("chrome-scroll"), "--no-first-run", "--no-default-browser-check", "--use-mock-keychain",
                           "--window-position=\(Int(main.minX) + 750),\(Int(main.minY) + 200)", "--window-size=800,600", page],
                          name: "ChromeScroll")
        try require(eventually(40) { windowFrame(c.pid) != nil }, "Chrome did not open a window")
        wait(3)
        func position() -> Int? {
            var all: CFTypeRef?, title: CFTypeRef?
            AXUIElementCopyAttributeValue(AXUIElementCreateApplication(c.pid), kAXWindowsAttribute as CFString, &all)
            guard let window = (all as? [AXUIElement])?.first else { return nil }
            AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &title)
            return (title as? String).flatMap { Int($0.prefix { $0.isNumber }) }
        }
        try require(position() == 0, "could not read the page position")
        launchDev(smooth.merging(["scroll.reverseVertical": "-bool false"]) { $1 })
        // A downward notch carries a negative delta.
        scroll(inside, dy: -3)
        wait(1.5)
        let first = position() ?? 0
        if first == 0 {
            // With the Mac's direction reversed the other sign goes down.
            scroll(inside, dy: 3)
            wait(1.5)
        }
        let moved = position() ?? 0
        try expect(abs(moved - 72) <= 6, "the page moved \(moved) points, wanted 72")
    }

    test("real: a Java app receives the glide") {
        closeProbes()
        wait(1)
        let java = "/Applications/IntelliJ IDEA.app/Contents/jbr/Contents/Home/bin/java"
        try require(FileManager.default.isExecutableFile(atPath: java), "no JetBrains Runtime found")
        let log = out.appendingPathComponent("ProbeJavaScroll.log")
        let j = Probe(java, [root.appendingPathComponent("Tests/e2e/probe/Probe.java").path, log.path,
                             "\(Int(main.minX) + 750)", "\(Int(main.minY) + 250)", "700", "500"], log: log)
        probes.append(j)
        try require(eventually(40) { windowFrame(j.pid) != nil }, "the Java probe did not open")
        wait(3)
        launchDev(["enabled": "-bool false"])
        j.forget()
        scroll(inside, dy: 5)
        let raw = scrolled(j).reduce(0) { $0 + $1.y }
        try require(raw != 0, "Java got nothing even without smoothing")
        launchDev(smooth)
        j.forget()
        scroll(inside, dy: 5)
        let got = scrolled(j)
        let total = got.reduce(0) { $0 + $1.y }
        print("      Java rotation: plain \(raw), smooth \(total) over \(got.count) events")
        try expect(got.count > 3 && total * raw > 0, "Java received \(got.count) events totalling \(total)")
    }

    untested("real: Dock click on Chrome, VS Code and Java (their Dock icons are the user's)")
    untested("real: popups stay open (needs a person to open an extension popup)")
}
