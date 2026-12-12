import Foundation

func systemSuite() {
    print("-- System")
    let reader = SystemReader()
    let before = reader.cores()
    check(before.count == ProcessInfo.processInfo.processorCount, "every core is read (\(before.count))")
    let memory = reader.memory()
    check(memory.used > 1_000_000_000 && memory.used < memory.total,
          "memory in use is plausible (\(memory.used / 1_000_000_000) of \(memory.total / 1_073_741_824) GB)")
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
