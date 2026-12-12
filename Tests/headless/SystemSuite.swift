import Foundation

func systemSuite() {
    print("-- System")
    let reader = SystemReader()
    let before = reader.cores()
    check(before.count == ProcessInfo.processInfo.processorCount, "every core is read (\(before.count))")
    let memory = reader.memory()
    check(memory.used > 1_000_000_000 && memory.used < memory.total && memory.cached > 0,
          "memory in use is plausible (\(memory.used / 1_000_000_000) of \(memory.total / 1_073_741_824) GB)")
    func output(_ tool: String, _ arguments: [String]) -> String {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = pipe
        try! process.run()
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return text
    }
    // Against vm_stat, the system's own tool.
    let stats = output("/usr/bin/vm_stat", [])
    func pages(_ name: String) -> UInt64 {
        let line = stats.split(separator: "\n").first { $0.hasPrefix(name) } ?? ""
        return UInt64(line.split(separator: ":").last?.trimmingCharacters(in: CharacterSet(charactersIn: " .")) ?? "") ?? 0
    }
    let page = UInt64(sysconf(_SC_PAGESIZE))
    let theirs = (wired: pages("Pages wired down") * page, compressed: pages("Pages occupied by compressor") * page)
    let close = { (a: UInt64, b: UInt64) in abs(Int64(a) - Int64(b)) < Int64(max(a, b) / 10) + 200_000_000 }
    check(close(memory.wired, theirs.wired) && close(memory.compressed, theirs.compressed), "wired and compressed agree with vm_stat")
    // Processor load against top, over the same seconds.
    let began = reader.cores()
    let theirTop = output("/usr/bin/top", ["-l", "2", "-s", "3", "-n", "0"])
    let end = reader.cores()
    var busy = 0.0, all = 0.0
    for (a, b) in zip(began, end) {
        let used = Double(b.user &- a.user) + Double(b.system &- a.system)
        busy += used
        all += used + Double(b.idle &- a.idle)
    }
    let line = theirTop.split(separator: "\n").filter { $0.hasPrefix("CPU usage:") }.last ?? ""
    let idle = Double(line.split(separator: " ").dropLast().last?.replacingOccurrences(of: "%", with: "") ?? "") ?? -100
    check(all > 0 && abs(busy / all - (100 - idle) / 100) < 0.15,
          String(format: "processor load agrees with top (%.0f%% here, %.0f%% there)", busy / all * 100, 100 - idle))
    check(Set(reader.clusterOfCore) == ["E", "P"] || reader.clusterOfCore.allSatisfy(\.isEmpty), "cores are told apart by cluster")
    let chip = PowerReport()
    _ = chip.read()
    pause(1)
    if let now = chip.read() {
        check(now.cpuWatts.map { $0 >= 0 && $0 < 200 } == true && now.clusters.count == 2
              && now.clusters.allSatisfy { $0.active >= 0 && $0.active <= 1 && ($0.ghz.map { $0 > 0.3 && $0 < 6 } ?? true) },
              String(format: "chip counters: CPU %.2f W, GPU %.2f W, ", now.cpuWatts ?? -1, now.gpuWatts ?? -1)
              + now.clusters.map { "\($0.name) \(Int($0.active * 100))% at \($0.ghz.map { String(format: "%.2f", $0) } ?? "?") GHz" }.joined(separator: ", "))
        check((now.cpuWatts ?? 0) + (now.gpuWatts ?? 0) < (reader.power() ?? 0) + 3, "parts of the chip draw no more than the whole Mac")
    } else {
        skip("system: this chip offers no energy counters")
    }
    check([1, 2, 4].contains(reader.memoryPressure()), "memory pressure is read")
    let gpu = reader.gpu()
    check(gpu.map { $0 >= 0 && $0 <= 1 } == true, "graphics load is read (\(SystemRules.percent(gpu)))")
    let heat = reader.temperatures()
    check([heat.cpu, heat.gpu].allSatisfy { $0.map { $0 > 15 && $0 < 115 } == true },
          "processor and graphics temperatures are read (\(SystemRules.temperature(heat.cpu, fahrenheit: false)), \(SystemRules.temperature(heat.gpu, fahrenheit: false)))")
    let watts = reader.power()
    check(watts.map { $0 > 0.5 && $0 < 300 } == true, "power draw is read (\(SystemRules.watts(watts)))")
    if let battery = reader.battery() {
        check(battery.charge > 0 && battery.charge <= 1 && battery.cycles >= 0 && (battery.health ?? 0) > 0.3
              && battery.celsius.map { $0 > 5 && $0 < 60 } == true,
              "battery: \(SystemRules.percent(battery.charge)), health \(SystemRules.percent(battery.health)), \(battery.cycles) cycles")
    } else {
        skip("system: this Mac has no battery")
    }
    check(SMC()?.value("ZZZZ") == nil, "a sensor this Mac does not have is left out, not made up")

    // Something to find among the energy users: this process, kept busy.
    let first = reader.processes(), start = ProcessInfo.processInfo.systemUptime
    var x = 0.0
    while ProcessInfo.processInfo.systemUptime - start < 1.5 { x += sin(x + 1) }
    let top = SystemRules.topApps(before: first, after: reader.processes(), seconds: ProcessInfo.processInfo.systemUptime - start, count: 5)
    check(x != 0 && top.contains { $0.name == "harness" && $0.cpu > 0.5 && $0.cpu < 1.5 },
          "a busy process shows with about one core (\(top.map { "\($0.name) \(Int($0.cpu * 100))%" }.joined(separator: ", ")))")
    check(top.contains { $0.watts > 0.1 }, "energy is measured")

    let settings = SystemSettings(defaults: testDefaults)
    settings.config.interval = 1
    let model = SystemModel(settings: settings)
    model.start()
    pause(1.5)
    check(model.history.isEmpty, "nothing is read while nothing shows it")
    model.watch(true)
    check(eventually(6) { (model.history[.cpu]?.count ?? 0) >= 2 && !model.apps.isEmpty }, "figures and apps arrive while watched")
    check(model.now.cores.count == before.count, "with a load for each core")
    model.watch(false)
    pause(1.5)
    check(model.history.isEmpty && model.apps.isEmpty, "and stop when nothing is watching")
    model.stop()

    settings.config.bar.metrics = [.power, .cpu]
    settings.config.bar.layout = .rings
    settings.config.cards = [.cpu]
    let again = SystemSettings(defaults: testDefaults)
    check(again.config == settings.config, "settings are kept, in order")
}
