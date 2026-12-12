import Cocoa

/// Everything read at one moment.
struct SystemSnapshot: Equatable {
    var cpu: Double?
    var cores: [Double] = []
    var clusterOfCore: [String] = []
    /// Shares of all processor time, together making up `cpu`.
    var user = 0.0
    var system = 0.0
    var load: [Double] = []
    var gpu: Double?
    var uses = MemoryUse()
    var pressure = 1
    var chip: PowerReport.Reading?
    var temperatures = Temperatures()
    var watts: Double?
    var fans: [Double] = []
    var battery: Battery?

    var memoryUsed: UInt64 { uses.used }
    var memoryTotal: UInt64 { uses.total }
    var memory: Double? { memoryTotal > 0 ? Double(memoryUsed) / Double(memoryTotal) : nil }

    /// How full a gauge of this figure is.
    func fraction(_ metric: SystemRules.Metric) -> Double? {
        switch metric {
        case .cpu: return cpu
        case .gpu: return gpu
        case .memory: return memory
        // Full at 100 °C and 60 W.
        case .temperature: return temperatures.cpu.map { $0 / 100 }
        case .power: return watts.map { $0 / 60 }
        case .battery: return battery?.charge
        }
    }

    func text(_ metric: SystemRules.Metric, fahrenheit: Bool) -> String {
        switch metric {
        case .cpu: return SystemRules.percent(cpu)
        case .gpu: return SystemRules.percent(gpu)
        case .memory: return SystemRules.percent(memory)
        case .temperature: return SystemRules.temperature(temperatures.cpu, fahrenheit: fahrenheit)
        case .power: return SystemRules.watts(watts)
        case .battery: return SystemRules.percent(battery?.charge)
        }
    }
}

/// Live figures for the panel, the settings page and the menu bar item. A timer only runs while one of
/// them shows the figures, or while history is being kept. Main thread.
final class SystemModel: ObservableObject {
    static let shared = SystemModel()
    static let capacity = 60

    @Published private(set) var now = SystemSnapshot()
    @Published private(set) var history: [SystemRules.Metric: [Double]] = [:]
    @Published private(set) var apps: [SystemRules.AppUse] = []

    private let settings: SystemSettings
    private let queue = DispatchQueue(label: "expat.system", qos: .utility)
    private var running = false
    private var watchers = 0
    private var timer: DispatchSourceTimer?
    private var interval = 0.0
    private var reading = false
    private lazy var readout = MenuBarReadout(tab: "system")
    private var readoutShown = false
    // `queue`.
    private lazy var reader = SystemReader()
    private var ticks: [CoreTicks] = []
    private lazy var chip = PowerReport()
    private var processes: (list: [SystemRules.ProcessUse], time: TimeInterval)?

    init(settings: SystemSettings = .shared) {
        self.settings = settings
    }

    func start() {
        running = true
        update()
    }

    func stop() {
        running = false
        update()
    }

    func watch(_ on: Bool) {
        watchers = max(0, watchers + (on ? 1 : -1))
        update()
        if on { tick() }
        // Loads are measured between two readings: take the second one soon.
        if on && watchers == 1 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.tick() } }
    }

    func reset() {
        queue.async {
            self.ticks = []
            self.processes = nil
            self.chip.reset()
        }
    }

    func update() {
        let config = settings.config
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
            history = [:]
            apps = []
            reset()
        }
        if readoutShown { drawReadout() } else { readout.hide() }
    }

    /// Reads off the main thread, and only what something shows.
    private func tick() {
        guard timer != nil, !reading else { return }
        reading = true
        let config = settings.config
        var wanted = Set(readoutShown ? config.bar.metrics.map(\.rawValue) : [])
        if watchers > 0 || config.keepHistory { wanted.formUnion(config.cards.map(\.rawValue)) }
        let showApps = watchers > 0 && config.cards.contains(.apps)
        // Only the menu bar item: no need for what only the panel shows.
        let detail = watchers > 0 || config.keepHistory
        queue.async { [weak self] in
            guard let self else { return }
            let snapshot = self.read(wanted, detail: detail)
            let apps = showApps ? self.readApps() : nil
            DispatchQueue.main.async { self.publish(snapshot, apps) }
        }
    }

    private func read(_ wanted: Set<String>, detail: Bool) -> SystemSnapshot {
        var s = SystemSnapshot()
        if wanted.contains("cpu") {
            let next = reader.cores()
            if next.count == ticks.count {
                var user = 0.0, system = 0.0, all = 0.0
                for (old, new) in zip(ticks, next) {
                    let u = Double(new.user &- old.user), k = Double(new.system &- old.system), i = Double(new.idle &- old.idle)
                    s.cores.append(u + k + i > 0 ? (u + k) / (u + k + i) : 0)
                    user += u
                    system += k
                    all += u + k + i
                }
                if all > 0 {
                    s.user = user / all
                    s.system = system / all
                    s.cpu = s.user + s.system
                }
            }
            ticks = next
            s.clusterOfCore = reader.clusterOfCore
            s.load = reader.loadAverage()
        }
        // The chip's own counters: per part power, cluster speeds and the graphics' busy time.
        if detail || wanted.contains("gpu") { s.chip = chip.read() }
        if wanted.contains("gpu") { s.gpu = s.chip?.gpuActive ?? reader.gpu() }
        if wanted.contains("memory") {
            s.uses = reader.memory()
            s.pressure = reader.memoryPressure()
        }
        if wanted.contains("temperature") {
            s.temperatures = reader.temperatures(all: detail)
            if detail { s.fans = reader.fans() }
        }
        if wanted.contains("power") { s.watts = reader.power() }
        if wanted.contains("battery") || wanted.contains("power") { s.battery = reader.battery() }
        return s
    }

    private func readApps() -> [SystemRules.AppUse]? {
        let next = reader.processes()
        let time = ProcessInfo.processInfo.systemUptime
        defer { processes = (next, time) }
        guard let processes else { return nil }
        return SystemRules.topApps(before: processes.list, after: next, seconds: time - processes.time, count: 5)
    }

    private func publish(_ snapshot: SystemSnapshot, _ apps: [SystemRules.AppUse]?) {
        reading = false
        guard timer != nil else { return }
        // A first reading has no processor load yet: keep the last one rather than flashing a dash.
        var next = snapshot
        if next.cpu == nil { (next.cpu, next.cores, next.user, next.system) = (now.cpu, now.cores, now.user, now.system) }
        if next.chip == nil { next.chip = now.chip }
        now = next
        if let apps { self.apps = apps }
        for metric in SystemRules.Metric.allCases {
            if let value = next.fraction(metric) {
                history[metric] = Array(((history[metric] ?? []) + [value]).suffix(Self.capacity))
            }
        }
        if readoutShown { drawReadout() }
    }

    private func drawReadout() {
        let config = settings.config
        let graphs = config.bar.layout == .graph
        let shown = config.bar.metrics
        let texts = shown.map { now.text($0, fahrenheit: config.fahrenheit) }
        let recent = graphs ? shown.map { (history[$0] ?? []).suffix(20).map { Int($0 * 100) } } : []
        readout.show(key: "\(config.bar)|\(texts)|\(recent)",
                     label: zip(shown, texts).map { "\($0.label) \($1)" }.joined(separator: ", ")) {
            SystemBarImage.make(config.bar, readings: shown.map {
                .init(metric: $0, text: now.text($0, fahrenheit: config.fahrenheit), fraction: now.fraction($0),
                      history: history[$0] ?? [])
            })
        }
    }

    #if DEV
    /// Made-up figures, so that offscreen renders show graphs.
    func fill() {
        let wave = { (base: Double, size: Double, step: Double) in
            (0..<Self.capacity).map { base + size * abs(sin(Double($0) / step)) }
        }
        history = [.cpu: wave(0.1, 0.5, 5), .gpu: wave(0.05, 0.3, 7), .memory: wave(0.6, 0.05, 11),
                   .temperature: wave(0.4, 0.2, 9), .power: wave(0.1, 0.2, 4), .battery: wave(0.8, 0, 1)]
        now = SystemSnapshot(cpu: 0.27, cores: [0.6, 0.4, 0.3, 0.55, 0.1, 0.2, 0.15, 0.1, 0.05, 0.12],
                             clusterOfCore: ["E", "E", "E", "E", "E", "E", "P", "P", "P", "P"], user: 0.19, system: 0.08,
                             load: [2.4, 2.1, 1.9], gpu: 0.18,
                             uses: .init(app: 7_400_000_000, wired: 2_600_000_000, compressed: 1_200_000_000,
                                         cached: 4_100_000_000, swap: 900_000_000, total: 17_179_869_184),
                             pressure: 1, chip: .init(cpuWatts: 2.1, gpuWatts: 0.4, neuralWatts: 0, memoryWatts: 0.6,
                                                      clusters: [.init(name: "Super", active: 0.12, ghz: 3.1),
                                                                 .init(name: "Efficiency", active: 0.41, ghz: 1.6)], gpuActive: 0.18),
                             temperatures: .init(cpu: 48, gpu: 45, battery: 29, hottest: 56), watts: 8.4, fans: [],
                             battery: .init(charge: 0.82, health: 1, cycles: 11, celsius: 29, charging: false, plugged: true))
        apps = [.init(name: "Safari", path: "/Applications/Safari.app", cpu: 0.21, watts: 0.9),
                .init(name: "Terminal", path: "/System/Applications/Utilities/Terminal.app", cpu: 0.06, watts: 0.2)]
    }
    #endif
}
