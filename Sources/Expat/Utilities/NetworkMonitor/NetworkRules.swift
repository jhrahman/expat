import Foundation

enum NetworkRules {
    struct Bytes: Equatable {
        var down: UInt64 = 0
        var up: UInt64 = 0
    }

    struct SpeedResult: Equatable {
        /// Bits per second.
        let down: Double
        let up: Double
        /// Milliseconds.
        let latency: Double
        /// Round trips per minute while busy; higher is better.
        let responsiveness: Double
    }

    /// What passed between two readings. A counter that went backwards was reset, and counts nothing.
    static func passed(from previous: UInt64, to current: UInt64) -> UInt64 {
        current >= previous ? current - previous : 0
    }

    /// Weighs a new figure against the last, so a jumpy rate reads steadily.
    static func smoothed(_ new: Double, after old: Double?) -> Double {
        old.map { $0 + (new - $0) * 0.4 } ?? new
    }

    /// Totals since `baseline`, over the interfaces of `now`. An interface that was reset counts from zero.
    static func session(now: [String: Bytes], baseline: [String: Bytes]) -> Bytes {
        now.reduce(into: Bytes()) { total, entry in
            let base = baseline[entry.key] ?? entry.value
            total.down += entry.value.down >= base.down ? entry.value.down - base.down : entry.value.down
            total.up += entry.value.up >= base.up ? entry.value.up - base.up : entry.value.up
        }
    }

    /// Per second, in the decimal units macOS and internet providers use.
    static func rate(_ bytesPerSecond: Double, bits: Bool) -> String {
        let value = bytesPerSecond * (bits ? 8 : 1)
        let units = bits ? ["Kb/s", "Mb/s", "Gb/s"] : ["KB/s", "MB/s", "GB/s"]
        var scaled = value / 1000
        var unit = 0
        while scaled >= 999.5 && unit < units.count - 1 {
            scaled /= 1000
            unit += 1
        }
        return String(format: unit == 0 || scaled >= 99.95 ? "%.0f %@" : "%.1f %@", scaled, units[unit])
    }

    static func amount(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(min(bytes, UInt64(Int64.max))), countStyle: .file)
    }

    /// The JSON of `networkQuality -c`. It can carry an error code next to good figures, so the figures decide.
    static func speed(from data: Data) -> SpeedResult? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let number = { (key: String) in (json[key] as? NSNumber)?.doubleValue ?? 0 }
        let result = SpeedResult(down: number("dl_throughput"), up: number("ul_throughput"),
                                 latency: number("base_rtt"), responsiveness: number("responsiveness"))
        return result.down > 0 || result.up > 0 ? result : nil
    }
}
