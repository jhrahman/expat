import Foundation
import IOKit

/// Read-only access to the System Management Controller, where temperatures, power and fans live.
/// No special permission is needed to read; nothing here ever writes.
final class SMC {
    /// The kernel's argument structure, 80 bytes.
    private struct Message {
        var key: UInt32 = 0
        var version: (UInt8, UInt8, UInt8, UInt8, UInt16) = (0, 0, 0, 0, 0)
        var limits: (UInt16, UInt16, UInt32, UInt32, UInt32) = (0, 0, 0, 0, 0)
        var size: UInt32 = 0
        var type: UInt32 = 0
        var attributes: UInt8 = 0
        var padding: (UInt8, UInt8, UInt8) = (0, 0, 0)
        var result: UInt8 = 0
        var status: UInt8 = 0
        var command: UInt8 = 0
        var index: UInt32 = 0
        var bytes: (UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0)
    }

    private var connection: io_connect_t = 0
    /// Each key's size and type, asked once: after that a reading is a single call.
    private var known: [UInt32: (size: UInt32, type: UInt32)] = [:]

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return nil }
    }

    deinit { IOServiceClose(connection) }

    private func call(_ input: Message) -> Message? {
        var input = input, output = Message()
        var length = MemoryLayout<Message>.stride
        let status = IOConnectCallStructMethod(connection, 2, &input, MemoryLayout<Message>.stride, &output, &length)
        return status == KERN_SUCCESS && output.result == 0 ? output : nil
    }

    private static func code(_ key: String) -> UInt32 { key.utf8.reduce(0) { $0 << 8 | UInt32($1) } }

    private static func name(_ code: UInt32) -> String {
        String(bytes: [24, 16, 8, 0].map { UInt8(code >> $0 & 0xFF) }, encoding: .ascii) ?? ""
    }

    /// The value of a key, or nil if this Mac does not have it.
    func value(_ key: String) -> Double? {
        var ask = Message()
        ask.key = Self.code(key)
        if known[ask.key] == nil {
            ask.command = 9 // key info
            guard let found = call(ask), found.size <= 32 else { return nil }
            known[ask.key] = (found.size, found.type)
        }
        guard let info = known[ask.key] else { return nil }
        ask.size = info.size
        ask.command = 5 // read
        guard let found = call(ask) else { return nil }
        let bytes = withUnsafeBytes(of: found.bytes) { Array($0.prefix(Int(info.size))) }
        switch Self.name(info.type) {
        case "flt " where bytes.count == 4:
            return Double(bytes.withUnsafeBytes { $0.loadUnaligned(as: Float32.self) })
        case "ui8 ", "ui16", "ui32":
            return Double(bytes.reduce(0) { $0 << 8 | UInt64($1) })
        case "sp78" where bytes.count == 2: // Intel temperatures
            return Double(Int16(bitPattern: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))) / 256
        case "fpe2" where bytes.count == 2: // Intel fan speeds
            return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1])) / 4
        default:
            return nil
        }
    }

    /// Every key this Mac has. A few thousand calls, so ask once and keep the ones of interest.
    func keys() -> [String] {
        let count = Int(value("#KEY") ?? 0)
        return (0..<count).compactMap { index in
            var ask = Message()
            ask.command = 8 // key at index
            ask.index = UInt32(index)
            return call(ask).map { Self.name($0.key) }
        }
    }
}
