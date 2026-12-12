import Cocoa

/// What macOS says this process is holding.
private func assertions() -> [String] {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    process.arguments = ["-g", "assertions"]
    process.standardOutput = pipe
    try! process.run()
    let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    let mine = "pid \(ProcessInfo.processInfo.processIdentifier)("
    return text.split(separator: "\n").filter { $0.contains(mine) && $0.contains("Expat keeps awake") }.map(String.init)
}

private func shell(_ script: String) -> Bool {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", script]
    try! process.run()
    process.waitUntilExit()
    return process.terminationStatus == 0
}

func awakeSuite() {
    print("-- Keep Awake")
    let settings = KeepAwakeSettings(defaults: testDefaults)
    settings.config.choices.stopOnLowBattery = false
    let model = KeepAwake(settings: settings)
    settings.onChange = { model.evaluate() }
    model.start()
    var held = assertions()
    check(model.awake && held.count == 2 && held.contains { $0.contains("PreventUserIdleDisplaySleep") },
          "switched on, the Mac and the screen are held awake")
    settings.config.keepDisplay = false
    held = assertions()
    check(held.count == 1 && held[0].contains("PreventUserIdleSystemSleep"), "the screen can be let sleep")

    settings.config.choices.mode = .timer
    settings.config.minutes = 30
    check(model.status.hasPrefix("Awake for 30 min") && settings.until != nil, "a timer counts down (\(model.status))")
    let end = settings.until
    model.evaluate()
    check(settings.until == end, "looking again does not extend it")
    settings.power.isOn = true
    settings.until = Date().addingTimeInterval(1.5)
    model.evaluate()
    check(eventually(5) { !model.awake && !settings.power.isOn } && assertions().isEmpty, "when the time is up it lets go and switches off")

    let probe = Process()
    probe.executableURL = work.appendingPathComponent("ProbeQuitA.app/Contents/MacOS/probe")
    probe.arguments = [work.appendingPathComponent("awake.log").path]
    settings.config.choices.mode = .conditions
    settings.config.apps = ["com.hoverfocus.probe.quita"]
    check(!model.awake && assertions().isEmpty, "with conditions and none met, the Mac may sleep (\(model.status))")
    try! probe.run()
    check(eventually(8) { model.awake }, "a chosen app opening keeps it awake (\(model.status))")
    probe.terminate()
    check(eventually(8) { !model.awake }, "and closing lets it sleep again")

    var situation = KeepAwakeRules.Situation()
    model.situation = { _ in situation }
    settings.config.choices.externalDisplay = true
    model.evaluate()
    check(!model.awake, "no external display: asleep is allowed")
    situation.externalDisplay = true
    model.evaluate()
    check(model.awake, "an external display keeps it awake")
    let real = KeepAwake.current(apps: [])
    check(real.battery.map { $0 > 0 && $0 <= 1 } ?? true, "this Mac's power and displays are read (power \(real.onPower), external \(real.externalDisplay))")

    model.stop()
    check(!model.awake && assertions().isEmpty, "switched off, nothing is held")

    // Lid closed, with a stand-in for pmset and no administrator.
    let log = work.appendingPathComponent("pmset.log")
    let fake = work.appendingPathComponent("fake pmset")
    try! "#!/bin/sh\necho \"$*\" >> '\(log.path)'\n".write(to: fake, atomically: true, encoding: .utf8)
    try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
    let lines = { ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }
    let lid = LidGuard()
    lid.pmset = fake.path
    var asked = 0
    lid.authorize = { asked += 1; return shell($0) }
    var granted = false
    lid.engage { granted = $0 }
    check(eventually(5) { granted && lid.engaged } && lines() == ["-a disablesleep 1"], "lid closed: sleeping is switched off")
    pause(3)
    check(lines().count == 1, "and stays off while wanted")
    lid.release()
    check(eventually(6) { lines() == ["-a disablesleep 1", "-a disablesleep 0"] }, "letting go restores it without asking again")
    check(asked == 1, "one password for the session")

    try! FileManager.default.removeItem(at: log)
    let flag = work.appendingPathComponent("flag")
    FileManager.default.createFile(atPath: flag.path, contents: nil)
    let parent = Process()
    parent.executableURL = URL(fileURLWithPath: "/bin/sleep")
    parent.arguments = ["30"]
    try! parent.run()
    _ = shell(KeepAwakeRules.lidScript(pmset: fake.path, pid: parent.processIdentifier, flag: flag.path))
    pause(1)
    kill(parent.processIdentifier, SIGKILL)
    check(eventually(6) { lines().last == "-a disablesleep 0" }, "even a crash restores sleeping")

    let refused = LidGuard()
    refused.authorize = { _ in false }
    var answer: Bool?
    refused.engage { answer = $0 }
    check(eventually(3) { answer == false } && !refused.engaged && !FileManager.default.fileExists(atPath: refused.flag.path),
          "a refused password leaves nothing behind")
}
