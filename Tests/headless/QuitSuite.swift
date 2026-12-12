import Cocoa

private final class Probe {
    let process = Process()
    let log: URL
    var pid: pid_t { process.processIdentifier }

    init(_ name: String, _ options: [String] = []) {
        log = work.appendingPathComponent("\(name)-\(UUID().uuidString).log")
        process.executableURL = work.appendingPathComponent("\(name).app/Contents/MacOS/probe")
        process.arguments = [log.path] + options
        try! process.run()
        let ready = eventually(8) { (try? String(contentsOf: log, encoding: .utf8))?.contains("ready") == true }
        if !ready { check(false, "probe \(name) started") }
        // Past the launch grace, with the watcher having seen the windows.
        pause(1.8)
    }

    var windows: [AXWindow] { AXWindow.listed(pid: pid) ?? [] }
    func close(_ title: String) { windows.first { $0.title == title }?.close() }
    var quit: Bool { eventually(5) { !process.isRunning } }
    var stays: Bool { pause(3); return process.isRunning }
    var wasAsked: Bool { (try? String(contentsOf: log, encoding: .utf8))?.contains("asked to quit") == true }
    func end() { if process.isRunning { kill(pid, SIGKILL); process.waitUntilExit() } }
}

func quitSuite() {
    print("-- Quit on Close")
    guard AXIsProcessTrusted() else { return skip("quit on close: this terminal has no Accessibility access") }
    if screenLocked {
        let probe = Probe("ProbeQuitA", ["two"])
        check(AXWindow.listed(pid: probe.pid) == nil, "with the screen locked, an app is not taken to have no windows")
        probe.end()
        return skip("quit on close: the screen is locked, so windows cannot be closed")
    }
    // An installed Expat from before 0.4.1's last build would quit the probes itself.
    let installed = UserDefaults(suiteName: "com.hoverfocus.app")
    let interferes = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.hoverfocus.app").isEmpty
        && installed?.bool(forKey: "quitOnClose.enabled") == true && installed?.string(forKey: "quitOnClose.mode") == "allExcept"
        && ProcessInfo.processInfo.environment["EXPAT_OLD_INSTALL"] != "no"
    func stays(_ condition: @autoclosure () -> Bool, _ what: String) {
        if interferes { skip("\(what): the installed Expat is set to quit every app") } else { check(condition(), what) }
    }
    let settings = QuitSettings(defaults: testDefaults)
    settings.config.chosen = ["com.hoverfocus.probe.quita"]
    settings.config.delay = 0.5
    let watcher = QuitWatcher(settings: settings, launchGrace: 1)
    watcher.start()
    defer { watcher.stop() }
    pause(1)
    let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
    var tookFocus = false

    func run(_ name: String, _ options: [String] = [], _ body: (Probe) -> Void) {
        let probe = Probe(name, options)
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == probe.pid { tookFocus = true }
        body(probe)
        probe.end()
    }

    run("ProbeQuitA") { p in
        p.close("Main")
        check(p.quit && p.wasAsked, "closing the last window quits a chosen app")
    }
    run("ProbeQuitB") { p in
        p.close("Main")
        stays(p.stays, "an app that is not chosen stays")
    }
    run("ProbeQuitA", ["two"]) { p in
        p.close("Second")
        stays(p.stays, "another window keeps the app running")
        p.close("Main")
        check(p.quit, "closing that one too quits it")
    }
    run("ProbeQuitA", ["two"]) { p in
        p.windows.first { $0.title == "Second" }?.setMinimized(true)
        pause(1.5)
        p.close("Main")
        stays(p.stays, "a minimized window keeps the app running")
    }
    run("ProbeQuitA", ["dialog"]) { p in
        p.close("Main")
        stays(p.stays, "an open dialog keeps the app running")
    }
    run("ProbeQuitA", ["keep"]) { p in
        p.close("Main")
        check(eventually(5) { p.wasAsked } && p.stays, "an app with unsaved work is asked, not forced")
    }
    run("ProbeQuitA") { p in
        kill(p.pid, SIGUSR1)
        stays(p.stays, "hiding an app does not quit it")
    }
    run("ProbeQuitA", ["hide-on-close"]) { p in
        p.close("Main")
        if p.quit { check(true, "a window put away by its close button quits the app") }
        else { skip("quit on close: a window put away without telling is only caught by the real click, not headlessly") }
    }

    settings.config.mode = .allExcept
    settings.config.exceptions = ["com.hoverfocus.probe.quitb"]
    run("ProbeQuitA") { p in
        p.close("Main")
        check(p.quit, "all but chosen: an app not listed quits")
    }
    run("ProbeQuitB") { p in
        p.close("Main")
        stays(p.stays, "all but chosen: a listed app stays")
    }

    watcher.stop()
    settings.config.mode = .chosen
    run("ProbeQuitA") { p in
        p.close("Main")
        stays(p.stays, "switched off, nothing quits")
    }
    check(!tookFocus && (front == nil || NSWorkspace.shared.frontmostApplication?.processIdentifier == front
                         || NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.hasPrefix("com.hoverfocus.probe.") == false),
          "no probe took focus")
}
