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
    // Apple's test is the one that may touch the real network here; Cloudflare's is tried against a stub below.
    settings.speed.engine = .apple
    settings.speed.seconds = 5
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("expat-network-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: scratch) }
    let model = NetworkModel(settings: settings, usage: NetworkUsageStore(folder: scratch))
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

    check(model.runs.count == 1 && model.runs[0].engine == "Apple" && model.runs[0].server.hasPrefix("Apple"),
          "the result is kept, with who answered (\(model.runs.first?.server ?? "none"))")
    model.watch(false)
    let count = model.downHistory.count
    pause(2.5)
    check(model.downHistory.isEmpty || model.downHistory.count == count, "no readings once nothing is watching")
    model.stop()

    speedStubSuite()
    usageSuite()
}

// MARK: - A made-up speed test server

/// Answers like Cloudflare's, in memory, and writes down what was asked.
final class SpeedStub: URLProtocol {
    static let lock = NSLock()
    static var asked: [String] = []
    static var uploaded = 0
    /// Seconds between the megabytes of a download, to make a slow line.
    static var delay = 0.0
    static var broken = false

    static func reset() {
        lock.lock(); asked = []; uploaded = 0; delay = 0; broken = false; lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    private var stopped = false
    override func stopLoading() { stopped = true }

    override func startLoading() {
        guard let url = request.url else { return }
        Self.lock.lock()
        Self.asked.append(url.path + (url.query.map { "?" + $0.split(separator: "&").filter { $0.hasPrefix("bytes") }.joined() } ?? ""))
        let delay = Self.delay, broken = Self.broken
        Self.lock.unlock()
        let reply = { (body: Data?, status: Int) in
            self.client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!,
                                     cacheStoragePolicy: .notAllowed)
            if let body { self.client?.urlProtocol(self, didLoad: body) }
        }
        if broken {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        switch url.path {
        case "/meta":
            reply(Data(#"{"city":"Singapore","colo":"SIN","asOrganization":"Stub Telecom"}"#.utf8), 200)
        case "/__down":
            let wanted = Int(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "bytes" }?.value ?? "0") ?? 0
            reply(nil, 200)
            let piece = Data(count: 1_000_000)
            // Piece by piece without holding a thread, so a slow line does not block the other requests.
            func send(_ left: Int) {
                guard !self.stopped else { return }
                guard left > 0 else { return self.client?.urlProtocolDidFinishLoading(self) ?? () }
                let part = min(left, piece.count)
                self.client?.urlProtocol(self, didLoad: part == piece.count ? piece : piece.prefix(part))
                if delay > 0 { DispatchQueue.global().asyncAfter(deadline: .now() + delay) { send(left - part) } }
                else { send(left - part) }
            }
            send(wanted)
            return
        default:
            // An upload: the body is a stream.
            var total = 0
            if let stream = request.httpBodyStream {
                stream.open()
                var buffer = [UInt8](repeating: 0, count: 65_536)
                while stream.hasBytesAvailable { let n = stream.read(&buffer, maxLength: buffer.count); if n <= 0 { break }; total += n }
                stream.close()
            }
            Self.lock.lock(); Self.uploaded += total; Self.lock.unlock()
            reply(Data(), 200)
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}

private func speedStubSuite() {
    print("-- Speed test, against a made-up server")
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [SpeedStub.self]
    let base = URL(string: "https://speed.test")!

    func run(_ plan: SpeedTester.Plan, cancelAfter: TimeInterval? = nil) -> (Result<NetworkRules.SpeedResult, Error>?, [SpeedTester.Progress]) {
        let tester = SpeedTester(base: base, configuration: configuration)
        var outcome: Result<NetworkRules.SpeedResult, Error>?
        var progress: [SpeedTester.Progress] = []
        tester.start(plan, progress: { progress.append($0) }, finish: { outcome = $0 })
        if let cancelAfter {
            pause(cancelAfter)
            tester.cancel()
            pause(0.3)
        } else {
            eventually(30) { outcome != nil }
        }
        return (outcome, progress)
    }

    SpeedStub.reset()
    let (fixed, fixedProgress) = run(.init(maxBytes: 120_000_000, seconds: 20, streams: 4, automatic: false))
    if case .success(let result)? = fixed {
        check(result.bytesDown == 120_000_000 && result.bytesUp == 120_000_000, "a fixed test moves exactly the size asked, each way")
        check(result.server == "Cloudflare, Singapore (SIN)" && result.provider == "Stub Telecom", "it says which server answered")
        check(result.down > 0 && result.up > 0 && result.latency >= 0, "and measures speed and latency")
    } else {
        check(false, "a fixed test finishes (\(String(describing: fixed)))")
    }
    check(fixedProgress.contains { $0.phase == .download } && fixedProgress.contains { $0.phase == .upload }
          && fixedProgress.contains { $0.server?.city == "Singapore" } && fixedProgress.map(\.fraction).allSatisfy { (0...1).contains($0) },
          "progress is reported for both directions, with the server")
    SpeedStub.lock.lock()
    let downloads = SpeedStub.asked.filter { $0.hasPrefix("/__down?bytes=") && !$0.hasPrefix("/__down?bytes=0") }
    let uploadedBytes = SpeedStub.uploaded
    SpeedStub.lock.unlock()
    check(downloads.count == 4 && downloads.allSatisfy { $0 == "/__down?bytes=30000000" }, "a large size is split between the connections")
    check(uploadedBytes == 120_000_000, "uploads carry the bytes, in pieces")

    SpeedStub.reset()
    let (auto, _) = run(.init(maxBytes: 40_000_000, seconds: 20, streams: 2, automatic: true))
    if case .success(let result)? = auto {
        check(result.bytesDown > 0 && result.bytesDown <= 40_000_000 && result.bytesUp <= 40_000_000, "automatic never goes beyond the limit")
    } else {
        check(false, "an automatic test finishes")
    }
    SpeedStub.lock.lock()
    let sizes = SpeedStub.asked.filter { $0.hasPrefix("/__down?bytes=") && !$0.hasPrefix("/__down?bytes=0") }.compactMap { Int($0.dropFirst("/__down?bytes=".count)) }
    SpeedStub.lock.unlock()
    check(sizes.first == 1_000_000 && sizes.contains { $0 > 1_000_000 }, "and starts with a small request, then asks for more")

    SpeedStub.reset()
    SpeedStub.delay = 0.05
    let began = Date()
    let (timed, _) = run(.init(maxBytes: 1_000_000_000, seconds: 1, streams: 2, automatic: false))
    if case .success(let result)? = timed {
        check(Date().timeIntervalSince(began) < 8 && result.bytesDown < 100_000_000, "a time limit ends a direction before the data does (\(result.bytesDown / 1_000_000) MB)")
    } else {
        check(false, "a time limited test finishes (\(String(describing: timed)))")
    }

    SpeedStub.reset()
    SpeedStub.delay = 0.05
    let (stopped, _) = run(.init(maxBytes: 1_000_000_000, seconds: 30, streams: 2, automatic: false), cancelAfter: 1.5)
    check(stopped == nil, "stopping a test gives no result and no callback")

    SpeedStub.reset()
    SpeedStub.broken = true
    let (broken, _) = run(.init(maxBytes: 10_000_000, seconds: 5, streams: 1, automatic: true))
    if case .failure(let error)? = broken {
        check(!error.localizedDescription.isEmpty, "a server that cannot be reached is reported in words")
    } else {
        check(false, "an unreachable server fails")
    }
    SpeedStub.reset()

    // Through the model, with its settings.
    let settings = NetworkSettings(defaults: testDefaults)
    settings.speed = SpeedConfig(engine: .cloudflare, automatic: false, megabytes: 10, seconds: 5, streams: 1)
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("expat-speed-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: scratch) }
    let model = NetworkModel(settings: settings, usage: NetworkUsageStore(folder: scratch))
    model.speedBase = base
    model.speedConfiguration = configuration
    model.clearRuns()
    model.runSpeedTest()
    check(model.speedTest == .running, "the model starts the test chosen in settings")
    check(eventually(20) { model.speedTest != .running }, "and finishes it")
    if case .done(let result) = model.speedTest {
        check(result.bytesDown == 10_000_000 && model.runs.first == result && settings.speedRuns.first == result, "the result is shown and kept")
    } else {
        check(false, "the model has a result (\(model.speedTest))")
    }
    SpeedStub.broken = true
    model.runSpeedTest()
    eventually(20) { model.speedTest != .running }
    check(model.speedTest == .failed && model.speedMessage != nil, "a failure says why")
    SpeedStub.reset()
    model.stop()
}

// MARK: - Usage

private func usageSuite() {
    print("-- Data usage")
    var cal = Calendar.current
    cal.timeZone = .current
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("expat-usage-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: scratch) }
    let store = NetworkUsageStore(folder: scratch)
    let settings = NetworkSettings(defaults: testDefaults)
    var counters: [String: NetworkRules.Bytes] = ["en0": .init(down: 1_000, up: 100)]
    var now = cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23, minute: 30))!
    let model = NetworkModel(settings: settings, usage: store, counters: { counters }, clock: { now })
    model.start()
    check(store.ledger.days.isEmpty, "starting only takes a first reading")
    counters["en0"] = .init(down: 51_000, up: 2_100)
    model.checkpointUsage()
    check(NetworkUsage.amount(onDay: now, in: store.ledger).down == 50_000 && NetworkUsage.amount(onDay: now, in: store.ledger).up == 2_000,
          "traffic is added to the day it passed")
    now = cal.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 0, minute: 5))!
    counters["en0"] = .init(down: 61_000, up: 2_600)
    counters["en5"] = .init(down: 7_000_000, up: 7_000_000)
    model.checkpointUsage()
    let newYear = NetworkUsage.amount(onDay: now, in: store.ledger)
    check(newYear.down == 10_000 && newYear.up == 500 && NetworkUsage.amount(inMonth: now, in: store.ledger).total == 10_500,
          "the next day, month and year start their own totals; an interface just seen counts nothing yet")
    counters["en0"] = .init(down: 400, up: 40)
    model.checkpointUsage()
    check(NetworkUsage.amount(onDay: now, in: store.ledger).down == 10_400, "a restarted Mac's counters count from zero")
    counters["en5"] = .init(down: 7_000_100, up: 7_000_000)
    model.checkpointUsage()
    check(NetworkUsage.amount(onDay: now, in: store.ledger, interface: "en5").down == 100, "a new interface counts from its second reading")
    let before = store.ledger
    model.checkpointUsage()
    model.checkpointUsage()
    check(store.ledger == before, "readings with nothing between them change nothing")
    check(model.usageRevision > 0, "views are told when the totals change")

    model.stop()
    store.drain()
    let reread = NetworkUsageStore(folder: scratch)
    check(reread.ledger == store.ledger && !reread.ledger.days.isEmpty, "stopping saves the history, and it reads back the same")

    counters["en0"] = .init(down: 9_999_999, up: 9_999_999)
    model.checkpointUsage()
    check(NetworkUsageStore(folder: scratch).ledger == reread.ledger, "nothing is counted while the utility is off")

    settings.countUsage = false
    model.start()
    counters["en0"] = .init(down: 99_999_999, up: 99_999_999)
    model.checkpointUsage()
    check(store.ledger == reread.ledger, "with counting switched off nothing is counted or written")
    model.stop()
    settings.countUsage = true

    store.clear()
    store.drain()
    check(store.ledger.days.isEmpty && NetworkUsageStore(folder: scratch).ledger.days.isEmpty, "clearing removes it from the file too")

    let file = scratch.appendingPathComponent("network-usage.json")
    try? "{ not json".write(to: file, atomically: true, encoding: .utf8)
    let damaged = NetworkUsageStore(folder: scratch)
    check(damaged.ledger.days.isEmpty && damaged.problem != nil
          && FileManager.default.fileExists(atPath: scratch.appendingPathComponent("network-usage-unreadable.json").path),
          "a damaged file is set aside and counting starts again")
}
