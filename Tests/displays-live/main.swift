// Live checks of the Displays tool on the real external monitor. Run only through ./displays-live.sh,
// which records the screens first and puts them back afterwards. The built-in screen is never written to.
import Cocoa

/// The real screens, refusing every write aimed at the built-in one.
final class Guarded: DisplayHardware {
    let real = SystemDisplays()
    private(set) var refused: [String] = []

    /// Where the built-in screen was: putting it back there is the one thing allowed on it.
    let home = SystemDisplays().displays().first { $0.builtIn }?.frame.origin

    private func allowed(_ id: CGDirectDisplayID, _ what: String) -> Bool {
        if CGDisplayIsBuiltin(id) == 0 { return true }
        refused.append(what)
        print("REFUSED: \(what) on the built-in screen")
        return false
    }

    func displays() -> [DisplayInfo] { real.displays() }
    func modes(of id: CGDirectDisplayID) -> [DisplayRules.Mode] { real.modes(of: id) }
    func currentMode(of id: CGDirectDisplayID) -> DisplayRules.Mode? { real.currentMode(of: id) }
    func brightness(of id: CGDirectDisplayID) -> Double? { real.brightness(of: id) }
    func setBrightness(_ value: Double, of id: CGDirectDisplayID) { if allowed(id, "brightness") { real.setBrightness(value, of: id) } }
    func control(_ code: DisplayRules.Code, of id: CGDirectDisplayID) -> (current: UInt16, max: UInt16)? { real.control(code, of: id) }
    func setControl(_ code: DisplayRules.Code, _ value: UInt16, of id: CGDirectDisplayID) -> Bool {
        // The input is never switched: the Mac could not switch it back.
        guard code != .input, allowed(id, "\(code)") else { return false }
        return real.setControl(code, value, of: id)
    }
    func tone(dim: Double, contrast: Double, of id: CGDirectDisplayID) {
        if allowed(id, "picture") { real.tone(dim: dim, contrast: contrast, of: id) }
    }
    func dithering() -> Bool? { real.dithering() }
    // Monitor connections only: the built-in screen's is never touched.
    func setDithering(_ on: Bool) -> DitherResult { real.setDithering(on) }
    func apply(_ changes: [DisplayChange], permanently: Bool) -> Bool {
        for change in changes {
            let id: CGDirectDisplayID
            switch change {
            case .mode(let display, _), .mirror(let display, _): id = display
            case .origin(let display, let point):
                if CGDisplayIsBuiltin(display) != 0 && point == home { continue }
                id = display
            }
            guard allowed(id, "\(change)") else { return false }
        }
        // Never more than for the life of this process.
        return real.apply(changes, permanently: false)
    }
    func profiles() -> [ColorProfile] { real.profiles() }
    func profile(of id: CGDirectDisplayID) -> URL? { real.profile(of: id) }
    // The monitor only: a profile change to the MacBook screen is never made.
    func setProfile(_ url: URL?, of id: CGDirectDisplayID) { if allowed(id, "profile") { real.setProfile(url, of: id) } }
    func profileApplied(of id: CGDirectDisplayID) { if allowed(id, "profile reset") { real.profileApplied(of: id) } }
    func restore() { real.restore() }
    func canRotate(_ id: CGDirectDisplayID) -> Bool { real.canRotate(id) }
    func rotate(_ id: CGDirectDisplayID, to degrees: Int) {}
}

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)

let hardware = Guarded()
let all = hardware.displays()
guard let monitor = all.first(where: { !$0.builtIn }), let laptop = all.first(where: \.builtIn) else {
    print("SKIP  live: needs the laptop screen and one monitor")
    exit(0)
}
let laptopBefore = (mode: hardware.currentMode(of: laptop.id)?.id, origin: laptop.frame.origin,
                    brightness: hardware.brightness(of: laptop.id))
func laptopUnchanged(_ when: String) {
    let now = hardware.displays().first { $0.id == laptop.id }
    check(now != nil && hardware.currentMode(of: laptop.id)?.id == laptopBefore.mode && now!.frame.size == laptop.frame.size,
          "the MacBook screen keeps its resolution \(when)")
}

let settings = DisplaySettings(defaults: testDefaults)
let model = DisplayModel(hardware: hardware, settings: settings)
model.start()
pause(1)
model.drain()
let id = monitor.id
func state() -> DisplayState? { model.state(id) }

print("-- The monitor's own channel")
let answered = DisplayRules.Code.allCases.filter { hardware.control($0, of: id) != nil }
if answered.isEmpty {
    skip("live: this monitor or its adapter does not answer over the cable, so brightness darkens the picture instead")
} else {
    check(true, "it answers for: \(answered.map { "\($0)" }.joined(separator: ", "))")
    for code in [DisplayRules.Code.brightness, .contrast, .volume, .sharpness] {
        guard let before = hardware.control(code, of: id), before.current > 5 else { continue }
        // Always downwards, and by little.
        let lower = max(before.current - max(before.max / 10, 1), code == .brightness ? before.max * 3 / 10 : 0)
        guard lower < before.current else { continue }
        hardware.setControl(code, lower, of: id)
        pause(1)
        let read = hardware.control(code, of: id)?.current
        hardware.setControl(code, before.current, of: id)
        pause(1)
        check(read == lower && hardware.control(code, of: id)?.current == before.current,
              "\(code) goes from \(before.current) to \(lower) and back")
    }
}

print("-- Picture: dimming, text contrast, dithering")
func curve() -> (middle: Float, top: Float) {
    var red = [CGGammaValue](repeating: 0, count: 256), green = red, blue = red
    var count: UInt32 = 0
    CGGetDisplayTransferByTable(id, 256, &red, &green, &blue, &count)
    return count > 0 ? (red[Int(count) / 2], red[Int(count) - 1]) : (0, 0)
}
let bright = curve()
hardware.tone(dim: 0.7, contrast: 1, of: id)
pause(1.5)
let dimmed = curve()
hardware.tone(dim: 1, contrast: 1, of: id)
pause(0.5)
check(abs(dimmed.top - bright.top * 0.7) < 0.03 && abs(curve().top - bright.top) < 0.01,
      String(format: "the picture dims to 70%% and comes back (%.2f, %.2f, %.2f)", bright.top, dimmed.top, curve().top))
hardware.tone(dim: 1, contrast: 1.2, of: id)
pause(1.5)
let firm = curve()
hardware.tone(dim: 1, contrast: 1, of: id)
pause(0.5)
check(firm.middle < bright.middle - 0.03 && abs(firm.top - bright.top) < 0.01 && abs(curve().middle - bright.middle) < 0.01,
      String(format: "text contrast darkens the midtones only, and comes back (%.2f, %.2f, %.2f)", bright.middle, firm.middle, curve().middle))
if hardware.dithering() == true {
    hardware.setDithering(false)
    pause(1.5)
    let off = hardware.dithering()
    hardware.setDithering(true)
    pause(0.5)
    check(off == false && hardware.dithering() == true, "GPU dithering switches off for the monitor and back on")
} else {
    skip("live: dithering is not on, or cannot be read")
}

print("-- Dithering, as read back")
if hardware.dithering() != nil {
    let was = hardware.dithering()!
    let off = hardware.setDithering(!was)
    pause(1)
    check(off == .applied && hardware.dithering() == !was, "the chip reports the change it was asked for (\(off))")
    check(hardware.setDithering(was) == .applied && hardware.dithering() == was, "and the old value back")
} else {
    skip("live: dithering cannot be read on this Mac")
}

print("-- Color profile")
let profileBefore = hardware.profile(of: id)
let others = hardware.profiles().filter { $0.url != profileBefore && $0.name.localizedCaseInsensitiveContains("srgb") }
if let other = others.first {
    // Where the picture's curve ends, with the picture dimmed to 70% first: does the change reset it?
    hardware.tone(dim: 0.7, contrast: 1, of: id)
    pause(1)
    let dark = curve().top
    let began = Date()
    hardware.setProfile(other.url, of: id)
    let took = Date().timeIntervalSince(began)
    pause(1.5)
    let after = curve().top
    print("INFO  setting the profile took \(Int(took * 1000)) ms; the curve ended at \(String(format: "%.2f", dark)), then \(String(format: "%.2f", after)) (\(after > dark + 0.1 ? "reset by the change" : "kept"))")
    check(hardware.profile(of: id) == other.url, "the profile is set (\(other.name))")
    hardware.tone(dim: 1, contrast: 1, of: id)
    hardware.setProfile(profileBefore, of: id)
    pause(1.5)
    check(hardware.profile(of: id) == profileBefore, "and put back")
    check(abs(curve().top - bright.top) < 0.02, "with the picture's curve as it was")
} else {
    skip("live: no other sRGB profile to try")
}

print("-- Resolution")
if let now = state()?.mode, let other = DisplayRules.sizes(state()!.modes, refresh: now.refresh).first(where: { $0.width == 1600 })
    ?? DisplayRules.sizes(state()!.modes, refresh: now.refresh).first(where: { $0.label != now.label && $0.width >= 1280 }) {
    model.setMode(other, of: id)
    pause(3)
    check(hardware.currentMode(of: id)?.width == other.width && model.pending != nil, "switches to \(other.label) and asks")
    laptopUnchanged("during it")
    model.revert()
    pause(3)
    check(hardware.currentMode(of: id)?.width == now.width, "and goes back to \(now.label)")
    model.setMode(other, of: id)
    check(eventually(DisplayModel.confirmTime + 8) { model.pending == nil && hardware.currentMode(of: id)?.width == now.width },
          "left unanswered, it goes back by itself")
    pause(2)
}

print("-- HiDPI, native modes")
/// The signal to the monitor itself: it must not change when only the sharpness does.
func signal() -> Int {
    var iterator: io_iterator_t = 0
    IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMobileFramebufferShim"), &iterator)
    defer { IOObjectRelease(iterator) }
    while case let entry = IOIteratorNext(iterator), entry != 0 {
        defer { IOObjectRelease(entry) }
        let link = IORegistryEntryCreateCFProperty(entry, "Transport" as CFString, nil, 0)?.takeRetainedValue() as? [String: Any]
        if link?.isEmpty == false {
            return IORegistryEntryCreateCFProperty(entry, "DPTimingModeId" as CFString, nil, 0)?.takeRetainedValue() as? Int ?? -1
        }
    }
    return -1
}
model.refresh()
let timingBefore = signal()
let online = { () -> Int in
    var count: UInt32 = 0
    CGGetOnlineDisplayList(0, nil, &count)
    return Int(count)
}
let screensBefore = online()
let place = CGDisplayBounds(id).origin, laptopPlace = CGDisplayBounds(laptop.id).origin
/// The pointer must go where it is sent, all over the screen.
func pointerFollows() -> Bool {
    let bounds = CGDisplayBounds(id)
    var good = true
    for point in [CGPoint(x: bounds.minX + 40, y: bounds.minY + 40), CGPoint(x: bounds.midX, y: bounds.midY),
                  CGPoint(x: bounds.maxX - 40, y: bounds.maxY - 40)] {
        CGWarpMouseCursorPosition(point)
        pause(0.15)
        if let now = CGEvent(source: nil)?.location, abs(now.x - point.x) > 2 || abs(now.y - point.y) > 2 { good = false }
    }
    return good
}
let start = CGEvent(source: nil)?.location
check(model.canSharpen(id), "this monitor has sharp modes")
model.setHiDPI(!model.isSharp(id), of: id)
if !model.isSharp(id) { model.setHiDPI(true, of: id) }
pause(2)
check(model.isSharp(id) && state()?.mode?.pixelWidth == (state()?.mode?.width ?? 0) * 2,
      "HiDPI on: \(state()?.mode?.label ?? "?") drawn at \(state()?.mode?.pixelWidth ?? 0) × \(state()?.mode?.pixelHeight ?? 0)")
check(model.pending == nil && online() == screensBefore && CGDisplayMirrorsDisplay(id) == 0, "with no extra screen, no mirroring and no question")
check(pointerFollows(), "and the pointer goes where it is sent")
for size in model.sizes(id) {
    model.setSize(size, of: id)
    pause(2.5)
    let mode = hardware.currentMode(of: id)
    check(mode?.width == size.width && mode?.isSharp == true && signal() == timingBefore && online() == screensBefore && pointerFollows(),
          "\(size.width) × \(size.height) sharp: applied, the monitor's signal unchanged, the pointer true")
    check(CGDisplayBounds(id).origin == place && CGDisplayBounds(laptop.id).origin == laptopPlace || CGDisplayBounds(id).origin == place,
          "the monitor stays in its place")
}
laptopUnchanged("during it")
model.setHiDPI(false, of: id)
pause(2.5)
check(!model.isSharp(id) && state()?.mode?.width == Int(monitor.native.width), "HiDPI off: the monitor's own pixels")
model.setHiDPI(true, of: id)
pause(2.5)
check(model.isSharp(id), "and on again, which the old way could not do")
if let start { CGWarpMouseCursorPosition(start) }

model.stop()
pause(2)
laptopUnchanged("at the end")
check(hardware.refused.isEmpty, "nothing tried to write to the MacBook screen")
print(failures == 0 ? "All live display checks passed (\(skipped) skipped)." : "\(failures) FAILED (\(skipped) skipped).")
exit(failures == 0 ? 0 : 1)
