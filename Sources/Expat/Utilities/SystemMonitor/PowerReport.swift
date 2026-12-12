import Foundation
import IOKit

/// The chip's own energy and activity counters (IOReport, as `powermetrics` uses, but readable without
/// administrator rights). Each reading is the average since the one before.
final class PowerReport {
    struct Cluster: Equatable {
        /// "Efficiency", "Performance" or "Super", as the chip calls them.
        let name: String
        /// Share of time its cores were doing something.
        let active: Double
        /// Average speed while active, in GHz; nil if the chip's table does not match.
        let ghz: Double?
    }

    struct Reading: Equatable {
        var cpuWatts: Double?
        var gpuWatts: Double?
        var neuralWatts: Double?
        var memoryWatts: Double?
        var clusters: [Cluster] = []
        var gpuActive: Double?
    }

    private typealias CopyGroup = @convention(c) (CFString?, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFMutableDictionary>?
    private typealias Merge = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Void
    private typealias Subscribe = @convention(c) (UnsafeMutableRawPointer?, CFMutableDictionary,
                                                  UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>?, UInt64, CFTypeRef?) -> Unmanaged<CFTypeRef>?
    private typealias Sample = @convention(c) (CFTypeRef, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias Delta = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias Text = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias Integer = @convention(c) (CFDictionary, Int32) -> Int64
    private typealias Count = @convention(c) (CFDictionary) -> Int32
    private typealias StateName = @convention(c) (CFDictionary, Int32) -> Unmanaged<CFString>?

    private static let library = dlopen("/usr/lib/libIOReport.dylib", RTLD_LAZY)
    private static func load<T>(_ name: String, as: T.Type) -> T? {
        guard let library, let symbol = dlsym(library, name) else { return nil }
        return unsafeBitCast(symbol, to: T.self)
    }

    private let sample = load("IOReportCreateSamples", as: Sample.self)
    private let delta = load("IOReportCreateSamplesDelta", as: Delta.self)
    private let group = load("IOReportChannelGetGroup", as: Text.self)
    private let name = load("IOReportChannelGetChannelName", as: Text.self)
    private let unit = load("IOReportChannelGetUnitLabel", as: Text.self)
    private let value = load("IOReportSimpleGetIntegerValue", as: Integer.self)
    private let count = load("IOReportStateGetCount", as: Count.self)
    private let stateName = load("IOReportStateGetNameForIndex", as: StateName.self)
    private let residency = load("IOReportStateGetResidency", as: Integer.self)

    private var subscription: CFTypeRef?
    private var channels: CFMutableDictionary?
    private var previous: (sample: CFDictionary, time: TimeInterval)?
    /// Speeds of each step, in GHz, by cluster letter.
    private let speeds: [Character: [Double]]
    private let names: [Character: String]

    init() {
        func table(_ key: String) -> [Double] {
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleARMIODevice"), &iterator) == KERN_SUCCESS
            else { return [] }
            defer { IOObjectRelease(iterator) }
            while case let entry = IOIteratorNext(iterator), entry != 0 {
                defer { IOObjectRelease(entry) }
                if let data = IORegistryEntryCreateCFProperty(entry, key as CFString, nil, 0)?.takeRetainedValue() as? Data {
                    let words = data.withUnsafeBytes { Array($0.bindMemory(to: UInt32.self)) }
                    // Pairs of speed and voltage; older chips count in Hz, newer in kHz.
                    return stride(from: 0, to: words.count, by: 2).map { Double(words[$0]) / (words[$0] > 100_000_000 ? 1e9 : 1e6) }
                }
            }
            return []
        }
        speeds = ["E": table("voltage-states1-sram"), "P": table("voltage-states5-sram")]
        func level(_ index: Int, _ fallback: String) -> String {
            var size = 0
            guard sysctlbyname("hw.perflevel\(index).name", nil, &size, nil, 0) == 0 else { return fallback }
            var text = [CChar](repeating: 0, count: size)
            sysctlbyname("hw.perflevel\(index).name", &text, &size, nil, 0)
            return String(cString: text)
        }
        names = ["P": level(0, "Performance"), "E": level(1, "Efficiency")]
        subscribe()
    }

    private func subscribe() {
        guard let copy = Self.load("IOReportCopyChannelsInGroup", as: CopyGroup.self),
              let merge = Self.load("IOReportMergeChannels", as: Merge.self),
              let subscribe = Self.load("IOReportCreateSubscription", as: Subscribe.self),
              let all = copy("Energy Model" as CFString, nil, 0, 0, 0)?.takeRetainedValue() else { return }
        for (group, part) in [("CPU Stats", "CPU Complex Performance States"), ("GPU Stats", "GPU Performance States")] {
            if let more = copy(group as CFString, part as CFString, 0, 0, 0)?.takeRetainedValue() { merge(all, more, nil) }
        }
        var taken: Unmanaged<CFMutableDictionary>?
        subscription = subscribe(nil, all, &taken, 0, nil)?.takeRetainedValue()
        taken?.release()
        channels = all
    }

    func reset() { previous = nil }

    /// nil on the first call, and where the chip offers no counters (Intel).
    func read() -> Reading? {
        guard let subscription, let channels, let sample, let delta, let group, let name, let unit, let value, let count,
              let stateName, let residency, let now = sample(subscription, channels, nil)?.takeRetainedValue() else { return nil }
        let time = ProcessInfo.processInfo.systemUptime
        let before = previous
        previous = (now, time)
        guard let before, time - before.time > 0.2,
              let change = delta(before.sample, now, nil)?.takeRetainedValue() as? [String: Any],
              let items = change["IOReportChannels"] as? [CFDictionary] else { return nil }
        let seconds = time - before.time
        var reading = Reading()
        var clusters: [Character: (busy: Double, total: Double, speed: Double)] = [:]
        for item in items {
            let kind = group(item)?.takeUnretainedValue() as String? ?? ""
            let channel = name(item)?.takeUnretainedValue() as String? ?? ""
            if kind == "Energy Model" {
                let scale: Double
                switch (unit(item)?.takeUnretainedValue() as String? ?? "").trimmingCharacters(in: .whitespaces) {
                case "mJ": scale = 1e-3
                case "uJ": scale = 1e-6
                case "nJ": scale = 1e-9
                default: continue
                }
                let watts = Double(value(item, 0)) * scale / seconds
                if channel.hasSuffix("CPU Energy") { reading.cpuWatts = (reading.cpuWatts ?? 0) + watts }
                else if channel == "GPU Energy" { reading.gpuWatts = watts }
                else if channel.hasPrefix("ANE") { reading.neuralWatts = (reading.neuralWatts ?? 0) + watts }
                else if channel.hasPrefix("DRAM") { reading.memoryWatts = (reading.memoryWatts ?? 0) + watts }
                continue
            }
            var idle = 0.0, total = 0.0, weighted = 0.0, step = 0
            let states = Int(count(item))
            let letter: Character? = channel.hasPrefix("ECPU") ? "E" : channel.hasPrefix("PCPU") ? "P" : nil
            // The clusters themselves, not their managers.
            if kind == "CPU Stats" && (letter == nil || channel.hasSuffix("IDLE")) { continue }
            let table = letter.flatMap { speeds[$0] } ?? []
            for index in 0..<states {
                let label = stateName(item, Int32(index))?.takeUnretainedValue() as String? ?? ""
                let time = Double(residency(item, Int32(index)))
                total += time
                if ["IDLE", "OFF", "DOWN"].contains(label) {
                    idle += time
                } else {
                    if table.indices.contains(step) { weighted += time * table[step] }
                    step += 1
                }
            }
            guard total > 0 else { continue }
            if let letter {
                var sum = clusters[letter] ?? (0, 0, 0)
                sum.busy += total - idle
                sum.total += total
                sum.speed += step == table.count ? weighted : 0
                clusters[letter] = sum
            } else if channel == "GPUPH" {
                reading.gpuActive = (total - idle) / total
            }
        }
        reading.clusters = ["P", "E"].compactMap { (letter: Character) in
            clusters[letter].map { sum in
                Cluster(name: names[letter]!, active: sum.total > 0 ? sum.busy / sum.total : 0,
                        ghz: sum.busy > 0 && sum.speed > 0 ? sum.speed / sum.busy : nil)
            }
        }
        return reading
    }
}
