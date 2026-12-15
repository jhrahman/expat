import Cocoa

/// Live figures for the panel, the settings page and the menu bar item. A timer only runs while one of
/// them shows the figures, or while history is being kept. Main thread.
final class NetworkModel: ObservableObject {
    enum SpeedTest: Equatable {
        case idle, running, failed
        case done(NetworkRules.SpeedResult)
    }

    static let shared = NetworkModel()
    static let capacity = 60

    @Published private(set) var down = 0.0
    @Published private(set) var up = 0.0
    @Published private(set) var downHistory: [Double] = []
    @Published private(set) var upHistory: [Double] = []
    @Published private(set) var session = NetworkRules.Bytes()
    @Published private(set) var interface = ""
    @Published private(set) var ip = ""
    @Published private(set) var speedTest = SpeedTest.idle
    @Published private(set) var speedProgress: SpeedTester.Progress?
    /// Why a test failed, in words.
    @Published private(set) var speedMessage: String?
    /// The last speed tests, newest first.
    @Published private(set) var runs: [NetworkRules.SpeedResult] = []
    /// Interfaces and how System Settings names them, read when something shows them and not on each redraw.
    @Published private(set) var interfaces: [String] = []
    @Published private(set) var interfaceLabels: [String: String] = [:]
    /// Bumped when the ledger changes, so views showing it read it again.
    @Published private(set) var usageRevision = 0

    private let settings: NetworkSettings
    let usage: NetworkUsageStore
    private let readCounters: () -> [String: NetworkRules.Bytes]
    private let clock: () -> Date
    private var usageMark: [String: NetworkRules.Bytes]?
    private var usageTimer: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = []
    private var tester: SpeedTester?
    /// Where tests ask for a speed test server; tests of the app change it to one of their own.
    var speedBase = SpeedTester.defaultBase
    var speedConfiguration = URLSessionConfiguration.ephemeral
    private var running = false
    private var watchers = 0
    private var timer: DispatchSourceTimer?
    private var interval = 0.0
    private var previous: (counters: [String: NetworkRules.Bytes], time: TimeInterval)?
    private var source = ""
    private var baseline: [String: NetworkRules.Bytes]?
    private var ticks = 0
    private var process: Process?
    private lazy var readout = MenuBarReadout(tab: "network")
    private var readoutShown = false

    init(settings: NetworkSettings = .shared, usage: NetworkUsageStore = .shared,
         counters: @escaping () -> [String: NetworkRules.Bytes] = { NetworkReader.counters() }, clock: @escaping () -> Date = Date.init) {
        self.settings = settings
        self.usage = usage
        self.readCounters = counters
        self.clock = clock
        runs = settings.speedRuns
        #if DEV
        if let custom = UserDefaults.standard.string(forKey: "network.speedServer").flatMap(URL.init(string:)) { speedBase = custom }
        #endif
    }

    func start() {
        guard !running else { return update() }
        running = true
        takeBaseline()
        beginUsage()
        update()
    }

    func stop() {
        running = false
        cancelSpeedTest()
        endUsage()
        update()
    }

    /// Called by each view showing the figures, as it comes and goes.
    func watch(_ on: Bool) {
        watchers = max(0, watchers + (on ? 1 : -1))
        if on {
            if baseline == nil { takeBaseline() }
            refreshInterfaces()
            refreshAddress()
            refreshTotals()
        }
        update()
        // A rate needs two readings: take the second one soon.
        if on && watchers == 1 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.tick() } }
    }

    /// After sleep or a network change the old reading says nothing about now.
    func reset() {
        previous = nil
        checkpointUsage()
        if watchers > 0 {
            refreshInterfaces()
            refreshAddress()
        }
    }

    /// For views after the ledger was changed from outside, as when it is cleared.
    func refreshUsage() { usageRevision += 1 }

    private func refreshInterfaces() {
        let found = NetworkReader.interfaces()
        if found != interfaces { interfaces = found }
        let labels = NetworkReader.labels()
        if labels != interfaceLabels { interfaceLabels = labels }
    }

    // MARK: - Usage

    /// Reads the kernel's counters and adds what passed since the last reading to today. Called when something
    /// else already wakes up (a tick, sleep, a network change, midnight), and once an hour at the least, so
    /// nothing runs just for this.
    func checkpointUsage() {
        guard running, settings.countUsage else { return }
        let counters = readCounters()
        if let mark = usageMark {
            let delta = NetworkUsage.delta(from: mark, to: counters)
            if !delta.isEmpty {
                usage.record(delta, at: clock())
                usageRevision += 1
            }
        }
        usageMark = counters
    }

    private func beginUsage() {
        guard settings.countUsage else { return }
        checkpointUsage()
        scheduleUsage()
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                self?.checkpointUsage()
                self?.usage.flush()
            },
            NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
                self?.checkpointUsage()
                self?.usage.flush()
                self?.usage.drain()
            },
        ]
    }

    private func endUsage() {
        checkpointUsage()
        usage.flush()
        usageMark = nil
        usageTimer?.cancel()
        usageTimer = nil
        let center = NSWorkspace.shared.notificationCenter
        for observer in observers { center.removeObserver(observer); NotificationCenter.default.removeObserver(observer) }
        observers = []
    }

    private func scheduleUsage() {
        usageTimer?.cancel()
        let when = NetworkUsage.nextCheckpoint(after: clock())
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.running else { return }
            self.checkpointUsage()
            self.scheduleUsage()
        }
        usageTimer = item
        DispatchQueue.main.asyncAfter(deadline: .now() + max(when.timeIntervalSince(clock()), 1), execute: item)
    }

    /// The setting was switched: start or stop counting.
    private func usageSettingChanged() {
        if running && settings.countUsage && usageMark == nil && usageTimer == nil { beginUsage() }
        else if !settings.countUsage && usageTimer != nil { endUsage() }
    }

    func resetSession() {
        baseline = nil
        session = .init()
        takeBaseline()
    }

    /// Starts, stops or re-times the timer, and shows or removes the menu bar item.
    func update() {
        usageSettingChanged()
        let config = settings.config
        // Another interface: totals and graphs start over for it.
        if config.interface != source {
            source = config.interface
            previous = nil
            downHistory = []
            upHistory = []
            baseline = nil
            session = .init()
            if running || watchers > 0 { takeBaseline() }
        }
        readoutShown = running && config.barShown
        let wanted = watchers > 0 || (running && (config.barShown || config.keepHistory))
        if !wanted || config.interval != interval {
            timer?.cancel()
            timer = nil
        }
        if wanted && timer == nil {
            interval = config.interval
            let new = DispatchSource.makeTimerSource(queue: .main)
            new.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(Int(interval * 200)))
            new.setEventHandler { [weak self] in self?.tick() }
            new.resume()
            timer = new
            tick()
        }
        if !wanted {
            previous = nil
            downHistory = []
            upHistory = []
            down = 0
            up = 0
        }
        if readoutShown { drawReadout() } else { readout.hide() }
    }

    private func tick() {
        guard timer != nil else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let counters = NetworkReader.counters(settings.config.interface)
        defer { previous = (counters, now) }
        if let previous, now - previous.time > 0.2 {
            // Too long ago (the Mac slept): the average over that gap is not the current rate.
            guard now - previous.time < interval * 4 else { return }
            var total = NetworkRules.Bytes()
            for (name, value) in counters {
                guard let old = previous.counters[name] else { continue }
                total.down += NetworkRules.passed(from: old.down, to: value.down)
                total.up += NetworkRules.passed(from: old.up, to: value.up)
            }
            let rates = (Double(total.down) / (now - previous.time), Double(total.up) / (now - previous.time))
            let smooth = settings.config.smooth && !downHistory.isEmpty
            down = NetworkRules.smoothed(rates.0, after: smooth ? down : nil)
            up = NetworkRules.smoothed(rates.1, after: smooth ? up : nil)
            downHistory = Array((downHistory + [down]).suffix(Self.capacity))
            upHistory = Array((upHistory + [up]).suffix(Self.capacity))
        } else if previous != nil {
            return
        }
        ticks += 1
        checkpointUsage()
        if watchers > 0 {
            refreshTotals()
        }
        if watchers > 0 && ticks % 5 == 0 {
            refreshAddress()
        }
        if readoutShown { drawReadout() }
    }

    private func drawReadout() {
        let config = settings.config
        let history = config.bar.layout == .graph || config.bar.layout == .graphValues
        let texts = (NetworkRules.rate(down, bits: config.bits), NetworkRules.rate(up, bits: config.bits))
        let key = "\(config.bar)|\(texts.0)|\(texts.1)|\(history ? downHistory.suffix(20) + upHistory.suffix(20) : [])"
        readout.show(key: key, label: "Download \(texts.0), upload \(texts.1)") {
            NetworkBarImage.make(config.bar, down: texts.0, up: texts.1, downHistory: downHistory, upHistory: upHistory)
        }
    }

    private func takeBaseline() {
        if baseline == nil { baseline = NetworkReader.counters(settings.config.interface) }
    }

    private func refreshTotals() {
        guard let baseline else { return }
        session = NetworkRules.session(now: NetworkReader.counters(settings.config.interface), baseline: baseline)
    }

    private func refreshAddress() {
        let found = NetworkReader.address()
        interface = found?.interface ?? ""
        ip = found?.ip ?? ""
    }

    // MARK: - Speed test

    /// Starts the test chosen in settings. It moves data only now, because the user asked.
    func runSpeedTest() {
        guard process == nil, tester == nil, speedTest != .running else { return }
        speedMessage = nil
        speedProgress = nil
        if settings.speed.engine == .apple { return runAppleTest() }
        let test = SpeedTester(base: speedBase, configuration: speedConfiguration)
        tester = test
        speedTest = .running
        test.start(settings.speed.plan, progress: { [weak self] progress in
            guard let self, self.tester === test else { return }
            self.speedProgress = progress
        }, finish: { [weak self] result in
            guard let self, self.tester === test else { return }
            self.tester = nil
            self.speedProgress = nil
            switch result {
            case .success(let found): self.finished(found)
            case .failure(let error):
                self.speedMessage = error.localizedDescription
                self.speedTest = .failed
            }
        })
    }

    private func finished(_ result: NetworkRules.SpeedResult) {
        speedTest = .done(result)
        runs = Array(([result] + runs).prefix(10))
        settings.speedRuns = runs
    }

    /// Apple's own test, against Apple's servers. Takes up to the chosen number of seconds each way.
    private func runAppleTest() {
        let test = Process()
        let pipe = Pipe()
        test.executableURL = URL(fileURLWithPath: "/usr/bin/networkQuality")
        test.arguments = ["-c", "-M", "\(settings.speed.seconds)"]
        test.standardOutput = pipe
        test.standardError = FileHandle.nullDevice
        guard (try? test.run()) != nil else {
            speedMessage = "Apple's test is not available on this Mac."
            speedTest = .failed
            return
        }
        process = test
        speedTest = .running
        DispatchQueue.global(qos: .userInitiated).async {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            test.waitUntilExit()
            DispatchQueue.main.async {
                // Cancelled ones have already been put aside.
                guard self.process === test else { return }
                self.process = nil
                guard var result = NetworkRules.speed(from: data) else {
                    self.speedMessage = "The test could not finish. Check the connection and try again."
                    self.speedTest = .failed
                    return
                }
                result.server = NetworkRules.appleServer(from: data)
                result.date = Date()
                result.engine = "Apple"
                self.finished(result)
            }
        }
    }

    func cancelSpeedTest() {
        tester?.cancel()
        tester = nil
        speedProgress = nil
        if let process {
            self.process = nil
            process.terminate()
        }
        if speedTest == .running { speedTest = .idle }
    }

    func clearRuns() {
        runs = []
        settings.speedRuns = []
    }

    #if DEV
    /// Made-up figures, so that offscreen renders show graphs.
    func fill() {
        downHistory = (0..<Self.capacity).map { 400_000 + 2_000_000 * abs(sin(Double($0) / 6)) }
        upHistory = (0..<Self.capacity).map { 60_000 + 300_000 * abs(cos(Double($0) / 9)) }
        down = downHistory.last!
        up = upHistory.last!
        session = .init(down: 1_830_000_000, up: 214_000_000)
        interface = "en0"
        ip = "192.168.1.20"
        usage.demo()
        interfaces = ["en0", "en5"]
        interfaceLabels = ["en0": "Wi-Fi", "en5": "USB 10/100/1000 LAN"]
        usageRevision += 1
        let result = NetworkRules.SpeedResult(down: 412_000_000, up: 38_400_000, latency: 14, responsiveness: 0, jitter: 3,
                                              server: "Cloudflare, Singapore (SIN)", provider: "Example Broadband", bytesDown: 100_000_000,
                                              bytesUp: 48_000_000, date: Date().addingTimeInterval(-3600), engine: "Cloudflare")
        runs = [result, NetworkRules.SpeedResult(down: 395_000_000, up: 36_100_000, latency: 15, responsiveness: 0, jitter: 4,
                                                 server: "Cloudflare, Singapore (SIN)", date: Date().addingTimeInterval(-90_000), engine: "Cloudflare")]
        speedTest = .done(result)
    }
    #endif
}
