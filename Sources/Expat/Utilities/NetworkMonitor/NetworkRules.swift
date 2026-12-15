import Foundation

enum NetworkRules {
    struct Bytes: Equatable {
        var down: UInt64 = 0
        var up: UInt64 = 0
    }

    struct SpeedResult: Equatable, Codable {
        /// Bits per second.
        let down: Double
        let up: Double
        /// Milliseconds.
        let latency: Double
        /// Round trips per minute while busy; higher is better.
        let responsiveness: Double
        /// Milliseconds the round trip time varied by.
        var jitter = 0.0
        /// Who answered: "Cloudflare, Singapore (SIN)", or the host Apple's test used.
        var server = ""
        /// The network provider, when the server says it.
        var provider = ""
        /// Bytes moved by the test, each way.
        var bytesDown: UInt64 = 0
        var bytesUp: UInt64 = 0
        var date = Date.distantPast
        var engine = ""
    }

    /// Who a speed test server says it is, and who the client is.
    struct SpeedServer: Equatable {
        var name = "Cloudflare"
        var city = ""
        var code = ""
        var provider = ""
        var label: String {
            let place = [city, code.isEmpty ? "" : "(\(code))"].filter { !$0.isEmpty }.joined(separator: " ")
            return place.isEmpty ? name : "\(name), \(place)"
        }
    }

    /// Cloudflare's /meta answer. The data-center code is a plain string or, in newer versions, an object.
    static func server(fromMeta data: Data) -> SpeedServer? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var server = SpeedServer()
        server.city = json["city"] as? String ?? ""
        if let colo = json["colo"] as? String { server.code = colo }
        else if let colo = json["colo"] as? [String: Any] {
            server.code = colo["iata"] as? String ?? ""
            if server.city.isEmpty { server.city = colo["city"] as? String ?? "" }
        }
        server.provider = json["asOrganization"] as? String ?? ""
        return server.city.isEmpty && server.code.isEmpty ? nil : server
    }

    /// The host Apple's test talked to, which its JSON names.
    static func appleServer(from data: Data) -> String {
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        guard let host = json["test_endpoint"] as? String, !host.isEmpty else { return "Apple" }
        return "Apple, \(host)"
    }

    // MARK: - Speed test arithmetic

    static let chunkLimit = 100_000_000

    /// A large transfer asked for in pieces, so progress is steady and no single request is enormous.
    static func chunks(of total: Int, limit: Int = chunkLimit) -> [Int] {
        guard total > 0, limit > 0 else { return [] }
        return Array(repeating: limit, count: total / limit) + (total % limit > 0 ? [total % limit] : [])
    }

    /// The next request in automatic mode: the size that takes about a second at the speed seen so far, at most
    /// eight times the last, never below one megabyte nor above what is left to spend.
    static func nextRequest(last: Int?, seconds: Double?, left: Int) -> Int {
        let floor = 1_000_000
        guard let last, let seconds, seconds > 0 else { return min(floor, left) }
        let wanted = Int(Double(last) / seconds)
        return min(max(min(wanted, last * 8), floor), left, chunkLimit)
    }

    static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return sorted.count % 2 == 1 ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
    }

    /// How much consecutive round trips differ, on average.
    static func jitter(_ values: [Double]) -> Double {
        guard values.count > 1 else { return 0 }
        return zip(values, values.dropFirst()).map { abs($1 - $0) }.reduce(0, +) / Double(values.count - 1)
    }

    /// Bits per second from bytes over a time.
    static func bitsPerSecond(bytes: UInt64, seconds: Double) -> Double {
        seconds > 0 ? Double(bytes) * 8 / seconds : 0
    }

    /// The most a test can use, for the warning before it starts: both directions.
    static func worstCase(maxMegabytes: Int, seconds: Int, streams: Int) -> Int { maxMegabytes * 2 }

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

    /// A line speed as providers give it: bits, decimal.
    static func linkSpeed(_ bitsPerSecond: Double) -> String {
        bitsPerSecond >= 999_500_000 ? String(format: "%.2f Gb/s", bitsPerSecond / 1e9)
            : bitsPerSecond >= 99_500_000 ? String(format: "%.0f Mb/s", bitsPerSecond / 1e6)
            : String(format: "%.1f Mb/s", bitsPerSecond / 1e6)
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
