import Foundation
import IOKit

struct Battery: Equatable {
    var charge = 0.0
    var health: Double?
    var cycles = 0
    var celsius: Double?
    var charging = false
    var plugged = false
}

struct Temperatures: Equatable {
    var cpu: Double?
    var gpu: Double?
    var battery: Double?
}

/// Reads the state of this Mac. Nothing needs more than an ordinary user's rights.
final class SystemReader {
    private var smc = SMC()
    /// Which temperature keys this Mac has, found once.
    private var sensors: (cpu: [String], gpu: [String], battery: [String])?

    /// Busy and idle ticks of each core since start.
    func cores() -> [(busy: UInt32, idle: UInt32)] {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var size: mach_msg_type_number_t = 0
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &info, &size) == KERN_SUCCESS, let info else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(size) * vm_size_t(MemoryLayout<integer_t>.stride))
        }
        return (0..<Int(count)).map { core in
            let ticks = { (state: Int32) in UInt32(bitPattern: info[core * Int(CPU_STATE_MAX) + Int(state)]) }
            return (ticks(CPU_STATE_USER) &+ ticks(CPU_STATE_SYSTEM) &+ ticks(CPU_STATE_NICE), ticks(CPU_STATE_IDLE))
        }
    }

    /// Bytes in use as Activity Monitor counts them: apps, wired and compressed.
    func memory() -> (used: UInt64, total: UInt64) {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        let total = ProcessInfo.processInfo.physicalMemory
        guard result == KERN_SUCCESS else { return (0, total) }
        let apps = UInt64(stats.internal_page_count) - min(UInt64(stats.internal_page_count), UInt64(stats.purgeable_count))
        let pages = apps + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        return (pages * UInt64(sysconf(_SC_PAGESIZE)), total)
    }

    /// The kernel's own verdict: 1 normal, 2 warning, 4 critical.
    func memoryPressure() -> Int {
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)
        return Int(level)
    }

    func gpu() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }
        var busiest: Double?
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            let statistics = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, nil, 0)?
                .takeRetainedValue() as? [String: Any]
            if let use = (statistics?["Device Utilization %"] as? NSNumber)?.doubleValue {
                busiest = max(busiest ?? 0, use / 100)
            }
        }
        return busiest
    }

    /// `all` reads the graphics and battery sensors too; the menu bar only shows the processor's.
    func temperatures(all: Bool = true) -> Temperatures {
        guard let smc else { return Temperatures() }
        if sensors == nil {
            let keys = smc.keys()
            // Apple silicon names its core sensors Tp, Te and Tg; Intel Macs TC0x and TG0x.
            let apple = keys.filter { $0.hasPrefix("Tp") || $0.hasPrefix("Te") }
            sensors = (cpu: apple.isEmpty ? keys.filter { $0.hasPrefix("TC0") || $0 == "TCXC" } : apple,
                       gpu: keys.filter { $0.hasPrefix("Tg") || $0.hasPrefix("TG0") },
                       battery: keys.filter { $0.hasPrefix("TB") && $0.hasSuffix("T") })
        }
        let average = { (keys: [String]) in SystemRules.average(keys.compactMap(smc.value)) }
        return Temperatures(cpu: average(sensors!.cpu), gpu: all ? average(sensors!.gpu) : nil,
                            battery: all ? average(sensors!.battery) : nil)
    }

    /// Watts used by the whole Mac.
    func power() -> Double? {
        if let watts = smc?.value("PSTR"), watts > 0, watts < 1000 { return watts }
        let telemetry = batteryProperties()?["PowerTelemetryData"] as? [String: Any]
        return (telemetry?["SystemLoad"] as? NSNumber).map { $0.doubleValue / 1000 }
    }

    /// Fan speeds in RPM; empty on a Mac without fans.
    func fans() -> [Double] {
        (0..<Int(smc?.value("FNum") ?? 0)).compactMap { smc?.value("F\($0)Ac") }
    }

    private func batteryProperties() -> [String: Any]? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, nil, 0) == KERN_SUCCESS else { return nil }
        return properties?.takeRetainedValue() as? [String: Any]
    }

    /// nil on a Mac without a battery.
    func battery() -> Battery? {
        guard let found = batteryProperties() else { return nil }
        let number = { (key: String) in (found[key] as? NSNumber)?.intValue ?? 0 }
        let maximum = number("MaxCapacity")
        let full = number("NominalChargeCapacity") > 0 ? number("NominalChargeCapacity") : number("AppleRawMaxCapacity")
        return Battery(charge: maximum > 0 ? Double(number("CurrentCapacity")) / Double(maximum) : 0,
                       health: SystemRules.health(full: full, design: number("DesignCapacity")),
                       cycles: number("CycleCount"),
                       // Tenths of a kelvin.
                       celsius: number("Temperature") > 0 ? Double(number("Temperature")) / 10 - 273.15 : nil,
                       charging: found["IsCharging"] as? Bool ?? false,
                       plugged: found["ExternalConnected"] as? Bool ?? false)
    }

    /// Processor time and energy of every process this user owns.
    func processes() -> [SystemRules.ProcessUse] {
        var pids = [pid_t](repeating: 0, count: 4096)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        guard count > 0 else { return [] }
        // Times come in the units of the processor's clock.
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        let tick = Double(base.numer) / Double(base.denom) / 1e9
        var path = [CChar](repeating: 0, count: 4096)
        return pids.prefix(Int(count)).compactMap { pid in
            var usage = rusage_info_v6()
            let read = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
            }
            guard read == 0, proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return nil }
            return SystemRules.ProcessUse(pid: pid, path: String(cString: path),
                                          cpu: Double(usage.ri_user_time + usage.ri_system_time) * tick,
                                          energy: usage.ri_energy_nj)
        }
    }
}
