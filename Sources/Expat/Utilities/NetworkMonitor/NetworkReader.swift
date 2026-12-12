import Foundation
import SystemConfiguration

/// Reads the network counters and addresses. Nothing here sends anything.
enum NetworkReader {
    /// Fast, but 32 bits only: for live rates.
    static func counters() -> [String: NetworkRules.Bytes] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0 else { return [:] }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return [:] }
        var found: [String: NetworkRules.Bytes] = [:]
        buffer.withUnsafeBytes { raw in
            var offset = 0
            // Every message starts with its length, a version and a type; only interface ones are this long.
            while offset + 4 <= length {
                let size = Int(raw.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard size > 0 else { break }
                if raw[offset + 3] == UInt8(RTM_IFINFO2), offset + MemoryLayout<if_msghdr2>.size <= length {
                    let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(message.ifm_index), &name) != nil {
                        let interface = String(cString: name)
                        // Physical interfaces only, so VPN traffic is not counted twice.
                        if interface.hasPrefix("en") {
                            found[interface] = .init(down: message.ifm_data.ifi_ibytes, up: message.ifm_data.ifi_obytes)
                        }
                    }
                }
                offset += size
            }
        }
        return found
    }

    /// Complete counters, from netstat: for totals. Blocks briefly, so keep it off the main thread.
    static func fullCounters() -> [String: NetworkRules.Bytes] {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/netstat")
        process.arguments = ["-ib"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [:] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return NetworkRules.counters(netstat: String(decoding: data, as: UTF8.self))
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
