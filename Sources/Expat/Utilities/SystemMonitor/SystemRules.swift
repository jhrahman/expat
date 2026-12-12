import Foundation

enum SystemRules {
    /// What can be shown as a figure.
    enum Metric: String, CaseIterable, Identifiable {
        case cpu, gpu, memory, temperature, power, battery
        var id: String { rawValue }
        var label: String {
            switch self {
            case .cpu: return "CPU"
            case .gpu: return "GPU"
            case .memory: return "Memory"
            case .temperature: return "Temperature"
            case .power: return "Power"
            case .battery: return "Battery"
            }
        }
        var short: String {
            switch self {
            case .cpu: return "CPU"
            case .gpu: return "GPU"
            case .memory: return "MEM"
            case .temperature: return "TMP"
            case .power: return "PWR"
            case .battery: return "BAT"
            }
        }
        var symbol: String {
            switch self {
            case .cpu: return "cpu"
            case .gpu: return "cube"
            case .memory: return "memorychip"
            case .temperature: return "thermometer.medium"
            case .power: return "bolt.fill"
            case .battery: return "battery.100"
            }
        }
    }

    enum Level { case normal, high, critical }

    /// For coloring. A battery is the other way round: running out is the problem.
    static func level(_ fraction: Double, of metric: Metric) -> Level {
        if metric == .battery { return fraction <= 0.1 ? .critical : fraction <= 0.2 ? .high : .normal }
        return fraction >= 0.85 ? .critical : fraction >= 0.65 ? .high : .normal
    }

    static func temperature(_ celsius: Double?, fahrenheit: Bool) -> String {
        guard let celsius else { return "–" }
        return String(format: "%.0f°", fahrenheit ? celsius * 9 / 5 + 32 : celsius)
    }

    static func percent(_ fraction: Double?) -> String {
        guard let fraction else { return "–" }
        return "\(Int((min(max(fraction, 0), 1) * 100).rounded()))%"
    }

    static func watts(_ value: Double?) -> String {
        guard let value else { return "–" }
        return String(format: value < 9.95 ? "%.1f W" : "%.0f W", value)
    }

    /// The average of the plausible readings: unused sensors report zero or nonsense.
    static func average(_ readings: [Double]) -> Double? {
        let real = readings.filter { $0 > 5 && $0 < 130 }
        return real.isEmpty ? nil : real.reduce(0, +) / Double(real.count)
    }

    /// Busy share between two readings of a core's tick counters, which may wrap.
    static func load(busy: (UInt32, UInt32), idle: (UInt32, UInt32)) -> Double {
        let b = Double(busy.1 &- busy.0), i = Double(idle.1 &- idle.0)
        return b + i > 0 ? b / (b + i) : 0
    }

    /// Full charge now against full charge when new.
    static func health(full: Int, design: Int) -> Double? {
        design > 0 && full > 0 ? min(1, Double(full) / Double(design)) : nil
    }

    struct ProcessUse {
        let pid: Int32
        let path: String
        /// Seconds of processor time and nanojoules, both since the process started.
        let cpu: Double
        let energy: UInt64
    }

    struct AppUse: Identifiable, Equatable {
        var id: String { name }
        let name: String
        /// The outermost app bundle, for its icon.
        let path: String
        /// Share of one core, and watts, over the time between the readings.
        var cpu: Double
        var watts: Double
    }

    static func topApps(before: [ProcessUse], after: [ProcessUse], seconds: Double, count: Int) -> [AppUse] {
        guard seconds > 0 else { return [] }
        let old = Dictionary(before.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        var apps: [String: AppUse] = [:]
        for now in after {
            guard let was = old[now.pid], was.path == now.path, now.cpu >= was.cpu else { continue }
            let (name, path) = AppBundle.outermost(now.path)
            var use = apps[name] ?? AppUse(name: name, path: path, cpu: 0, watts: 0)
            use.cpu += (now.cpu - was.cpu) / seconds
            use.watts += now.energy >= was.energy ? Double(now.energy - was.energy) / 1e9 / seconds : 0
            apps[name] = use
        }
        return Array(apps.values.filter { $0.cpu >= 0.005 || $0.watts >= 0.05 }
            .sorted { ($0.watts, $0.cpu) > ($1.watts, $1.cpu) }.prefix(count))
    }
}
