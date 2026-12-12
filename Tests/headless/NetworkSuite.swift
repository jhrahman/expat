import Foundation

func networkSuite() {
    print("-- Network")
    let fast = NetworkReader.counters(), full = NetworkReader.fullCounters()
    check(!fast.isEmpty && !full.isEmpty, "interface counters are readable (\(full.keys.sorted().joined(separator: ", ")))")
    check(full.allSatisfy { name, total in
        guard let cut = fast[name] else { return true }
        // The fast reading is the full one cut to 32 bits, give or take rounding and what passed between.
        return NetworkRules.passed(from: cut.down, to: total.down % (1 << 32)) < 50_000_000
    }, "both readings agree")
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
