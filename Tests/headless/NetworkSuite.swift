import Foundation

func networkSuite() {
    print("-- Network")
    let counters = NetworkReader.counters()
    check(!counters.isEmpty, "interface counters are readable (\(NetworkReader.interfaces().joined(separator: ", ")))")
    // Against netstat, the system's own tool.
    let netstat = Process()
    let pipe = Pipe()
    netstat.executableURL = URL(fileURLWithPath: "/usr/sbin/netstat")
    netstat.arguments = ["-ib"]
    netstat.standardOutput = pipe
    try! netstat.run()
    let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    netstat.waitUntilExit()
    let after = NetworkReader.counters()
    var exact = true, compared = 0
    for line in text.split(separator: "\n") where line.contains("<Link#") {
        let fields = line.split(separator: " ")
        guard fields.count >= 10, let before = counters[String(fields[0])], let later = after[String(fields[0])],
              let down = UInt64(fields[fields.count - 5]), let up = UInt64(fields[fields.count - 2]) else { continue }
        compared += 1
        // netstat ran between the two readings, so its figures lie between them.
        if !(before.down...later.down).contains(down) || !(before.up...later.up).contains(up) { exact = false }
    }
    check(compared > 0 && exact, "the counters agree with netstat to the byte (\(compared) interfaces)")
    guard let address = NetworkReader.address() else { return skip("network: this Mac is not connected") }
    check(address.ip.split(separator: ".").count == 4, "local IP address found on \(address.interface)")

    let settings = NetworkSettings(defaults: testDefaults)
    settings.config.interval = 1
    let model = NetworkModel(settings: settings)
    model.start()
    model.watch(true)
    check(eventually(5) { model.downHistory.count >= 2 }, "readings arrive while something is watching")

    var peakDown = 0.0, peakUp = 0.0
    model.runSpeedTest()
    check(model.speedTest == .running, "the speed test starts")
    eventually(60) {
        peakDown = max(peakDown, model.down)
        peakUp = max(peakUp, model.up)
        return model.speedTest != .running
    }
    if case .done(let result) = model.speedTest {
        check(result.down > 0 && result.up > 0 && result.latency > 0,
              String(format: "speed test: %.0f Mb/s down, %.0f Mb/s up, %.0f ms", result.down / 1e6, result.up / 1e6, result.latency))
    } else {
        check(false, "the speed test finished with figures")
    }
    check(peakDown > 100_000 && peakUp > 100_000,
          "live rates follow the traffic (peak \(NetworkRules.rate(peakDown, bits: false)) down, \(NetworkRules.rate(peakUp, bits: false)) up)")
    model.watch(false)
    model.watch(true)
    check(eventually(5) { model.session.down > 1_000_000 && model.session.up > 1_000_000 },
          "session totals count it (\(NetworkRules.amount(model.session.down)) down)")
    model.resetSession()
    model.watch(false)
    model.watch(true)
    check(eventually(5) { model.session.down < 1_000_000 }, "reset starts the totals again")

    model.runSpeedTest()
    pause(2)
    model.cancelSpeedTest()
    check(model.speedTest == .idle, "a speed test can be cancelled")

    model.watch(false)
    let count = model.downHistory.count
    pause(2.5)
    check(model.downHistory.isEmpty || model.downHistory.count == count, "no readings once nothing is watching")
    model.stop()
}
