import Cocoa
import ColorSync
import IOKit

/// The real screens. Brightness of Apple displays goes through DisplayServices, other monitors are spoken
/// to over DDC, and modes and arrangement use the public display configuration calls.
final class SystemDisplays: DisplayHardware {
    // MARK: - Listing

    func displays() -> [DisplayInfo] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &count)
        let names = Dictionary(NSScreen.screens.map {
            (($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) ?? 0, $0.localizedName)
        }, uniquingKeysWith: { a, _ in a })
        return ids.prefix(Int(count)).map { id in
            let builtIn = CGDisplayIsBuiltin(id) != 0
            let native = modes(of: id).map { CGSize(width: $0.pixelWidth, height: $0.pixelHeight) }
            let flagged = allModes(id).first { $0.ioFlags & 0x0200_0000 != 0 } // the panel's own timing
            var info = DisplayInfo(
                // Some monitors give no name at all.
                id: id, name: names[id].flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
                    ?? (builtIn ? "Built-in Display" : "External Display"), builtIn: builtIn,
                identity: .init(vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id), serial: CGDisplaySerialNumber(id)),
                frame: CGDisplayBounds(id), isMain: CGDisplayIsMain(id) != 0, mirrors: CGDisplayMirrorsDisplay(id),
                rotation: Int(CGDisplayRotation(id)),
                native: flagged.map { CGSize(width: $0.pixelWidth, height: $0.pixelHeight) }
                    ?? native.max { $0.width < $1.width } ?? .zero)
            info.millimeters = CGDisplayScreenSize(id)
            return info
        }
    }

    private func allModes(_ id: CGDirectDisplayID) -> [CGDisplayMode] {
        CGDisplayCopyAllDisplayModes(id, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode] ?? []
    }

    private static func mode(_ m: CGDisplayMode) -> DisplayRules.Mode {
        .init(width: m.width, height: m.height, pixelWidth: m.pixelWidth, pixelHeight: m.pixelHeight,
              refresh: m.refreshRate, id: m.ioDisplayModeID)
    }

    /// The public list, plus the sharp (HiDPI) modes it leaves out. The window server keeps those in a list
    /// of its own, and they are what gives a monitor below 4K smooth text without any stand-in screen.
    func modes(of id: CGDirectDisplayID) -> [DisplayRules.Mode] {
        var found = allModes(id).filter { $0.isUsableForDesktopGUI() }.map(Self.mode)
        let known = Set(found.map(\.id))
        found += serverModes(id).filter { $0.isSharp && !known.contains($0.id) }
        return found
    }

    func currentMode(of id: CGDirectDisplayID) -> DisplayRules.Mode? {
        var number: Int32 = 0
        if let current = Self.currentNumber, current(id, &number) == 0, let mode = serverModes(id).first(where: { $0.id == number }) {
            return mode
        }
        return CGDisplayCopyDisplayMode(id).map(Self.mode)
    }

    private typealias ModeCount = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Int32>) -> Int32
    private typealias Describe = @convention(c) (CGDirectDisplayID, Int32, UnsafeMutableRawPointer, Int32) -> Int32
    private typealias Configure = @convention(c) (CGDisplayConfigRef, CGDirectDisplayID, Int32) -> Int32
    private static let server = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let modeCount = load(server, "CGSGetNumberOfDisplayModes", as: ModeCount.self)
    private static let currentNumber = load(server, "CGSGetCurrentDisplayMode", as: ModeCount.self)
    private static let describe = load(server, "CGSGetDisplayModeDescriptionOfLength", as: Describe.self)
    private static let configure = load(server, "CGSConfigureDisplayMode", as: Configure.self)

    /// Every mode the window server has for a display.
    private func serverModes(_ id: CGDirectDisplayID) -> [DisplayRules.Mode] {
        var total: Int32 = 0
        guard let count = Self.modeCount, let describe = Self.describe, count(id, &total) == 0, total > 0, total < 2000 else { return [] }
        // Its description of a mode: 212 bytes, with these fields.
        let length = 0xD4
        return (0..<total).compactMap { index in
            var raw = [UInt8](repeating: 0, count: length)
            guard raw.withUnsafeMutableBytes({ describe(id, index, $0.baseAddress!, Int32(length)) }) == 0 else { return nil }
            return raw.withUnsafeBytes { bytes in
                let number = bytes.load(fromByteOffset: 0, as: Int32.self)
                let width = Int(bytes.load(fromByteOffset: 8, as: UInt32.self))
                let height = Int(bytes.load(fromByteOffset: 12, as: UInt32.self))
                let rate = Double(bytes.loadUnaligned(fromByteOffset: 190, as: UInt16.self))
                let density = Double(bytes.load(fromByteOffset: 208, as: Float32.self))
                guard width > 0, height > 0, rate > 0, density >= 1, density <= 3 else { return nil }
                return DisplayRules.Mode(width: width, height: height, pixelWidth: Int((Double(width) * density).rounded()),
                                         pixelHeight: Int((Double(height) * density).rounded()), refresh: rate, id: number)
            }
        }
    }

    // MARK: - Apple displays

    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias CanChange = @convention(c) (CGDirectDisplayID) -> Bool
    private static let services = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)

    private static func load<T>(_ handle: UnsafeMutableRawPointer?, _ name: String, as: T.Type) -> T? {
        guard let handle, let symbol = dlsym(handle, name) else { return nil }
        return unsafeBitCast(symbol, to: T.self)
    }

    private let getBrightness = load(services, "DisplayServicesGetBrightness", as: GetBrightness.self)
    private let changeBrightness = load(services, "DisplayServicesSetBrightness", as: SetBrightness.self)
    private let canChange = load(services, "DisplayServicesCanChangeBrightness", as: CanChange.self)

    func brightness(of id: CGDirectDisplayID) -> Double? {
        var value: Float = 0
        guard canChange?(id) == true, getBrightness?(id, &value) == 0 else { return nil }
        return Double(value)
    }

    func setBrightness(_ value: Double, of id: CGDirectDisplayID) {
        _ = changeBrightness?(id, Float(min(max(value, 0), 1)))
    }

    // MARK: - DDC

    private typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias Read = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private typealias Write = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private typealias CopyEDID = @convention(c) (CFTypeRef, UnsafeMutablePointer<Unmanaged<CFData>?>) -> IOReturn
    private static let iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
    private let createService = load(iokit, "IOAVServiceCreateWithService", as: Create.self)
    private let readI2C = load(iokit, "IOAVServiceReadI2C", as: Read.self)
    private let writeI2C = load(iokit, "IOAVServiceWriteI2C", as: Write.self)
    private let copyEDID = load(iokit, "IOAVServiceCopyEDID", as: CopyEDID.self)
    private let lock = NSLock()
    private var links: [CGDirectDisplayID: CFTypeRef] = [:]
    /// Monitors whose channel stopped answering. Left alone until the screens change.
    private var stuck: Set<CGDirectDisplayID> = []

    /// Forget which cable belongs to which screen, after displays come or go.
    func rescan() {
        lock.lock()
        links = [:]
        stuck = []
        lock.unlock()
    }

    /// The control channel of a monitor, matched by what the monitor says about itself.
    private func link(_ id: CGDirectDisplayID) -> CFTypeRef? {
        guard CGDisplayIsBuiltin(id) == 0 else { return nil }
        lock.lock()
        defer { lock.unlock() }
        guard !stuck.contains(id) else { return nil }
        if let found = links[id] { return found }
        var iterator: io_iterator_t = 0
        guard let createService,
              IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }
        var candidates: [(CFTypeRef, matches: Bool, serial: Bool)] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            guard IORegistryEntryCreateCFProperty(entry, "Location" as CFString, nil, 0)?.takeRetainedValue() as? String == "External",
                  let service = createService(nil, entry)?.takeRetainedValue() else { continue }
            var data: Unmanaged<CFData>?
            var matches = false, serial = false
            if let copyEDID, copyEDID(service, &data) == KERN_SUCCESS, let edid = data?.takeRetainedValue() as Data?, edid.count >= 16 {
                let vendor = UInt32(edid[8]) << 8 | UInt32(edid[9])
                let model = UInt32(edid[10]) | UInt32(edid[11]) << 8
                let number = (12..<16).reversed().reduce(UInt32(0)) { $0 << 8 | UInt32(edid[$1]) }
                matches = vendor == CGDisplayVendorNumber(id) && model == CGDisplayModelNumber(id)
                serial = matches && number == CGDisplaySerialNumber(id)
            }
            candidates.append((service, matches, serial))
        }
        // By serial where that names one channel; twins without one are paired in the order both are listed.
        let externals = displays().filter { !$0.builtIn }
        let twins = externals.filter { CGDisplayVendorNumber($0.id) == CGDisplayVendorNumber(id)
            && CGDisplayModelNumber($0.id) == CGDisplayModelNumber(id) }.map(\.id).sorted()
        let exact = candidates.filter(\.serial), alike = candidates.filter(\.matches)
        let found: CFTypeRef?
        if exact.count == 1 { found = exact[0].0 }
        else if let place = twins.firstIndex(of: id), alike.count == twins.count { found = alike[place].0 }
        // With one monitor and one channel there is nothing to mistake.
        else { found = candidates.count == 1 && externals.count == 1 ? candidates[0].0 : nil }
        links[id] = found
        return found
    }

    /// A call on the channel can wait in the kernel for ever, as when a monitor or adapter stops answering.
    /// One that does not come back is abandoned, and the monitor left alone until the screens change.
    private func limited<T>(_ id: CGDirectDisplayID, _ body: @escaping () -> T) -> T? {
        if let value = DisplayRules.within(1, body) { return value }
        lock.lock()
        stuck.insert(id)
        lock.unlock()
        return nil
    }

    /// The bus is slow and unreliable by design: send, wait, and try again a few times.
    private func send(_ packet: [UInt8], to service: CFTypeRef) -> Bool {
        guard let writeI2C else { return false }
        var bytes = packet
        return bytes.withUnsafeMutableBytes {
            writeI2C(service, DisplayRules.chipAddress, DisplayRules.hostAddress, $0.baseAddress!, UInt32($0.count)) == KERN_SUCCESS
        }
    }

    func control(_ code: DisplayRules.Code, of id: CGDirectDisplayID) -> (current: UInt16, max: UInt16)? {
        guard let service = link(id), let readI2C else { return nil }
        for attempt in 0..<4 {
            if attempt > 0 { usleep(20_000) }
            usleep(10_000)
            guard let sent = limited(id, { self.send(DisplayRules.getRequest(code), to: service) }) else { return nil }
            guard sent else { continue }
            usleep(50_000)
            guard let answer = limited(id, { () -> (IOReturn, [UInt8]) in
                var reply = [UInt8](repeating: 0, count: 11)
                let read = reply.withUnsafeMutableBytes {
                    readI2C(service, DisplayRules.chipAddress, 0, $0.baseAddress!, UInt32($0.count))
                }
                return (read, reply)
            }) else { return nil }
            if answer.0 == KERN_SUCCESS, let value = DisplayRules.reply(answer.1, for: code) { return value }
        }
        return nil
    }

    func setControl(_ code: DisplayRules.Code, _ value: UInt16, of id: CGDirectDisplayID) -> Bool {
        guard let service = link(id) else { return false }
        var sent = false
        // Sent twice, as monitors are known to drop one.
        for _ in 0..<2 {
            usleep(10_000)
            guard let one = limited(id, { self.send(DisplayRules.setRequest(code, value), to: service) }) else { return false }
            sent = one || sent
        }
        return sent
    }

    // MARK: - Dimming and contrast

    private var originals: [CGDirectDisplayID: ([CGGammaValue], [CGGammaValue], [CGGammaValue])] = [:]
    /// The kept curves are used from the main thread and, around a profile change, from its queue.
    private let toneLock = NSLock()

    /// Reshapes the display's own color curve, so its calibration stays. macOS drops the change by itself
    /// if Expat stops.
    func tone(dim: Double, contrast: Double, of id: CGDirectDisplayID) {
        toneLock.lock()
        defer { toneLock.unlock() }
        let plain = dim >= 1 && contrast == 1
        if originals[id] == nil {
            guard !plain else { return }
            var red = [CGGammaValue](repeating: 0, count: 256), green = red, blue = red
            var samples: UInt32 = 0
            guard CGGetDisplayTransferByTable(id, 256, &red, &green, &blue, &samples) == .success, samples > 0 else { return }
            originals[id] = (Array(red.prefix(Int(samples))), Array(green.prefix(Int(samples))), Array(blue.prefix(Int(samples))))
        }
        guard let (red, green, blue) = originals[id] else { return }
        let shape = { (table: [CGGammaValue]) in
            plain ? table : table.map { DisplayRules.tone($0, contrast: contrast, dim: dim) }
        }
        CGSetDisplayTransferByTable(id, UInt32(red.count), shape(red), shape(green), shape(blue))
        if plain { originals[id] = nil }
    }

    // MARK: - Dithering

    /// The connections that have a monitor on them; the built-in screen is left alone.
    private func monitorPorts(_ body: (io_service_t) -> Void) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMobileFramebufferShim"), &iterator) == KERN_SUCCESS
        else { return }
        defer { IOObjectRelease(iterator) }
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            let external = IORegistryEntryCreateCFProperty(entry, "external" as CFString, nil, 0)?.takeRetainedValue() as? Bool
            let link = IORegistryEntryCreateCFProperty(entry, "Transport" as CFString, nil, 0)?.takeRetainedValue() as? [String: Any]
            if external == true && link?.isEmpty == false { body(entry) }
        }
    }

    func dithering() -> Bool? {
        var found: Bool?
        monitorPorts { entry in
            if let on = IORegistryEntryCreateCFProperty(entry, "enableDither" as CFString, nil, 0)?.takeRetainedValue() as? Bool {
                found = (found ?? false) || on
            }
        }
        return found
    }

    /// The same switch tools like Stillcolor use. It lasts until the Mac restarts or the screen reconnects.
    /// Written, then read back, so that a Mac which ignores it is known.
    func setDithering(_ on: Bool) -> DitherResult {
        var ports = 0, matching = 0, readable = 0, failed = 0
        monitorPorts { entry in
            ports += 1
            let key = "enableDither" as CFString
            if IORegistryEntrySetCFProperty(entry, key, on ? kCFBooleanTrue : kCFBooleanFalse) != KERN_SUCCESS { failed += 1 }
            if let now = IORegistryEntryCreateCFProperty(entry, key, nil, 0)?.takeRetainedValue() as? Bool {
                readable += 1
                if now == on { matching += 1 }
            }
        }
        if ports == 0 { return .noMonitor }
        if readable == 0 { return failed == ports ? .ignored : .unverified }
        return matching == readable ? .applied : .ignored
    }

    // MARK: - Modes and arrangement

    func apply(_ changes: [DisplayChange], permanently: Bool) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        for change in changes {
            var result = CGError.success
            switch change {
            case .mode(let id, let mode):
                // By number through the window server, which also takes the modes the public call cannot.
                if let configure = Self.configure, serverModes(id).contains(where: { $0.id == mode.id }) {
                    result = configure(config, id, mode.id) == 0 ? .success : .failure
                } else if let found = allModes(id).first(where: { $0.ioDisplayModeID == mode.id }) {
                    result = CGConfigureDisplayWithDisplayMode(config, id, found, nil)
                } else {
                    result = .failure
                }
            case .origin(let id, let point):
                result = CGConfigureDisplayOrigin(config, id, Int32(point.x), Int32(point.y))
            case .mirror(let id, let master):
                result = CGConfigureDisplayMirrorOfDisplay(config, id, master ?? kCGNullDirectDisplay)
            }
            guard result == .success else {
                CGCancelDisplayConfiguration(config)
                return false
            }
        }
        return CGCompleteDisplayConfiguration(config, permanently ? .permanently : .forAppOnly) == .success
    }

    func restore() {
        CGRestorePermanentDisplayConfiguration()
    }

    // MARK: - Color profiles

    func profiles() -> [ColorProfile] {
        var found: [ColorProfile] = []
        let collect: ColorSyncProfileIterateCallback = { info, context in
            guard let info = info as? [String: Any],
                  info[kColorSyncProfileClass.takeUnretainedValue() as String] as? String
                    == kColorSyncSigDisplayClass.takeUnretainedValue() as String,
                  let url = info[kColorSyncProfileURL.takeUnretainedValue() as String] as? URL,
                  let name = info[kColorSyncProfileDescription.takeUnretainedValue() as String] as? String else { return true }
            guard SystemDisplays.isRGB(url) else { return true }
            context!.assumingMemoryBound(to: [ColorProfile].self).pointee.append(ColorProfile(name: name, url: url))
            return true
        }
        withUnsafeMutablePointer(to: &found) { ColorSyncIterateInstalledProfiles(collect, nil, $0, nil) }
        return found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// A display takes an RGB profile only. The gray ones ("Generic Gray Profile") are also of the display class,
    /// but giving one to a display makes the window server abort the whole process (seen on macOS 26). The data
    /// colour space is the four bytes at offset 16 of an ICC header.
    static func isRGB(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: 16)) != nil, let space = try? handle.read(upToCount: 4) else { return false }
        return space == Data("RGB ".utf8)
    }

    private func uuid(_ id: CGDirectDisplayID) -> CFUUID? { CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() }

    func profile(of id: CGDirectDisplayID) -> URL? {
        guard let uuid = uuid(id),
              let info = ColorSyncDeviceCopyDeviceInfo(kColorSyncDisplayDeviceClass.takeUnretainedValue(), uuid)?
                .takeRetainedValue() as? [String: Any] else { return nil }
        let custom = info[kColorSyncCustomProfiles.takeUnretainedValue() as String] as? [String: Any]
        return custom?[kColorSyncDeviceDefaultProfileID.takeUnretainedValue() as String] as? URL ?? custom?["1"] as? URL
    }

    /// Safe to call from any thread: it touches nothing of this object's.
    func setProfile(_ url: URL?, of id: CGDirectDisplayID) {
        guard let uuid = uuid(id) else { return }
        if let url, !SystemDisplays.isRGB(url) { return Log.debug("profile \(url.lastPathComponent) is not an RGB profile, not applied") }
        let value: Any = url.map { $0 as CFURL } ?? kCFNull as Any
        let profiles = [kColorSyncDeviceDefaultProfileID.takeUnretainedValue() as String: value,
                        kColorSyncProfileUserScope.takeUnretainedValue() as String: kCFPreferencesCurrentUser as Any]
        ColorSyncDeviceSetCustomProfiles(kColorSyncDisplayDeviceClass.takeUnretainedValue(), uuid, profiles as CFDictionary)
    }

    /// Measured on a real monitor: setting a profile makes the window server load the new profile's curve into
    /// that display (the picture dimmed to 70% came back to full), so the curve we kept is the old profile's.
    /// Only this display is touched: restoring every display's curve would also undo Night Shift on the others.
    func profileApplied(of id: CGDirectDisplayID) {
        toneLock.lock()
        originals[id] = nil
        toneLock.unlock()
    }

    // MARK: - Rotation

    /// Rotation has no public call; this is the panel System Settings uses.
    private func panel(_ id: CGDirectDisplayID) -> NSObject? {
        _ = Bundle(path: "/System/Library/PrivateFrameworks/MonitorPanel.framework")?.load()
        guard let type = NSClassFromString("MPDisplayMgr") as? NSObject.Type,
              let displays = type.init().value(forKey: "displays") as? [NSObject] else { return nil }
        return displays.first { ($0.value(forKey: "displayID") as? NSNumber)?.uint32Value == id }
    }

    func canRotate(_ id: CGDirectDisplayID) -> Bool {
        guard CGDisplayIsBuiltin(id) == 0, let display = panel(id),
              display.responds(to: NSSelectorFromString("canChangeOrientation")) else { return false }
        return (display.value(forKey: "canChangeOrientation") as? NSNumber)?.boolValue == true
    }

    func rotate(_ id: CGDirectDisplayID, to degrees: Int) {
        guard canRotate(id), let display = panel(id) else { return }
        display.setValue(NSNumber(value: degrees), forKey: "orientation")
    }
}
