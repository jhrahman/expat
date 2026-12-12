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

    /// What passed between two readings of counters that macOS cuts to 32 bits for ordinary apps.
    /// A counter that went backwards without wrapping was reset, and counts nothing.
    static func passed(from previous: UInt64, to current: UInt64) -> UInt64 {
        if current >= previous { return current - previous }
        let limit: UInt64 = 1 << 32
        return previous < limit && previous - current > limit / 2 ? current + limit - previous : 0
    }

    /// Totals since `baseline`, over the interfaces of `now`. An interface that was reset counts from zero.
    static func session(now: [String: Bytes], baseline: [String: Bytes]) -> Bytes {
        now.reduce(into: Bytes()) { total, entry in
            let base = baseline[entry.key] ?? entry.value
            total.down += entry.value.down >= base.down ? entry.value.down - base.down : entry.value.down
            total.up += entry.value.up >= base.up ? entry.value.up - base.up : entry.value.up
        }
    }

    /// The physical interfaces in the output of `netstat -ib`, which has the full counters.
    static func counters(netstat: String) -> [String: Bytes] {
        var found: [String: Bytes] = [:]
        for line in netstat.split(separator: "\n") where line.contains("<Link#") {
            let fields = line.split(separator: " ")
            guard fields.count >= 10, fields[0].hasPrefix("en"),
                  let down = UInt64(fields[fields.count - 5]), let up = UInt64(fields[fields.count - 2]) else { continue }
            found[fields[0].replacingOccurrences(of: "*", with: "")] = Bytes(down: down, up: up)
        }
        return found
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
