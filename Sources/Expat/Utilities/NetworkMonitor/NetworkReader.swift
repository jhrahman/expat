import Foundation
import SystemConfiguration

/// Reads the network counters and addresses. Nothing here sends anything.
enum NetworkReader {
    /// The interfaces worth listing: physical ones and VPN tunnels that are up.
    static func interfaces() -> [String] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var found: Set<String> = []
        var next = list
        while let entry = next?.pointee {
            next = entry.ifa_next
            let name = String(cString: entry.ifa_name)
            let flags = Int32(entry.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_RUNNING != 0, name.hasPrefix("en") || name.hasPrefix("utun") else { continue }
            found.insert(name)
        }
        return found.sorted()
    }

    /// "Wi-Fi" or "USB 10/100/1000 LAN" for an interface's BSD name, as System Settings names them.
    static func labels() -> [String: String] {
        var found: [String: String] = [:]
        for interface in (SCNetworkInterfaceCopyAll() as? [SCNetworkInterface]) ?? [] {
            guard let name = SCNetworkInterfaceGetBSDName(interface) as String?,
                  let label = SCNetworkInterfaceGetLocalizedDisplayName(interface) as String? else { continue }
            found[name] = label
        }
        return found
    }

    /// Full 64-bit byte counters, straight from the kernel's interface table. With no names given, every
    /// physical interface, so traffic through a VPN is not counted twice.
    static func counters(_ only: String = "") -> [String: NetworkRules.Bytes] {
        var found: [String: NetworkRules.Bytes] = [:]
        for name in interfaces() where only.isEmpty ? name.hasPrefix("en") : name == only {
            let index = if_nametoindex(name)
            guard index != 0 else { continue }
            // CTL_NET, PF_LINK, generic link data, one interface, its general statistics.
            var mib: [Int32] = [CTL_NET, PF_LINK, 0, 2, Int32(index), 1]
            var data = ifmibdata()
            var length = MemoryLayout<ifmibdata>.size
            if sysctl(&mib, 6, &data, &length, nil, 0) == 0 {
                found[name] = .init(down: data.ifmd_data.ifi_ibytes, up: data.ifmd_data.ifi_obytes)
            }
        }
        return found
    }

    /// The interface the Mac reaches the internet through, and its IPv4 address.
    static func address() -> (interface: String, ip: String)? {
        let global = SCDynamicStoreCopyValue(nil, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
        guard let primary = global?["PrimaryInterface"] as? String else { return nil }
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var next = list
        while let entry = next?.pointee {
            next = entry.ifa_next
            guard let address = entry.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET),
                  String(cString: entry.ifa_name) == primary else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0,
                              NI_NUMERICHOST) == 0 else { continue }
            return (primary, String(cString: host))
        }
        return nil
    }
}
