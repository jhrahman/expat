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

    private let settings: NetworkSettings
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

    init(settings: NetworkSettings = .shared) {
        self.settings = settings
    }

    func start() {
        guard !running else { return update() }
        running = true
        takeBaseline()
        update()
    }

    func stop() {
        running = false
        cancelSpeedTest()
        update()
    }

    /// Called by each view showing the figures, as it comes and goes.
    func watch(_ on: Bool) {
        watchers = max(0, watchers + (on ? 1 : -1))
        if on {
            if baseline == nil { takeBaseline() }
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
        if watchers > 0 { refreshAddress() }
    }

    func resetSession() {
        baseline = nil
        session = .init()
        takeBaseline()
    }

    /// Starts, stops or re-times the timer, and shows or removes the menu bar item.
    func update() {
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

    /// Apple's own test, against Apple's servers. Takes about twenty seconds.
    func runSpeedTest() {
        guard process == nil else { return }
        let test = Process()
        let pipe = Pipe()
        test.executableURL = URL(fileURLWithPath: "/usr/bin/networkQuality")
        test.arguments = ["-c", "-M", "30"]
        test.standardOutput = pipe
        test.standardError = FileHandle.nullDevice
        guard (try? test.run()) != nil else {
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
                self.speedTest = NetworkRules.speed(from: data).map(SpeedTest.done) ?? .failed
            }
        }
    }

    func cancelSpeedTest() {
        guard let process else { return }
        self.process = nil
        process.terminate()
        speedTest = .idle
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
    }
    #endif
}
