// Records how every screen is set up, puts it back, and checks that it matches. Used around live tests of
// the Displays tool. Build and run through ./displays-live.sh.
// Usage: display_guard save|restore|verify <file>
//
// The built-in screen is never written to except to put its own recorded mode and position back, and only
// if something moved them. Its brightness and picture are only read.
import Cocoa

struct Screen: Codable {
    var uuid: String
    var builtIn: Bool
    var mode: Int32
    var size: String
    var x: Double, y: Double
    var mirrors: String
    var rotation: Int
    var brightness: Double?
    /// The monitor's own settings, by DDC code.
    var controls: [UInt8: UInt16]
    var profile: String?
}

struct State: Codable {
    var dithering: Bool?
    var screens: [Screen]
    var betterDisplay: Bool
}

let hardware = SystemDisplays()
let betterDisplayID = "pro.betterdisplay.BetterDisplay"

func uuid(_ id: CGDirectDisplayID) -> String {
    guard id != 0, let value = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return "" }
    return CFUUIDCreateString(nil, value) as String
}

func capture() -> State {
    let screens = hardware.displays().map { info -> Screen in
        let mode = hardware.currentMode(of: info.id)
        var controls: [UInt8: UInt16] = [:]
        if !info.builtIn {
            for code in DisplayRules.Code.allCases {
                if let value = hardware.control(code, of: info.id) { controls[code.rawValue] = value.current }
            }
        }
        return Screen(uuid: uuid(info.id), builtIn: info.builtIn, mode: mode?.id ?? 0,
                      size: mode.map { "\($0.width)x\($0.height) pixels \($0.pixelWidth)x\($0.pixelHeight) \(Int($0.refresh.rounded())) Hz" } ?? "",
                      x: info.frame.minX, y: info.frame.minY, mirrors: uuid(info.mirrors), rotation: info.rotation,
                      brightness: hardware.brightness(of: info.id), controls: controls,
                      profile: hardware.profile(of: info.id)?.path)
    }
    return State(dithering: hardware.dithering(), screens: screens, betterDisplay: !NSRunningApplication.runningApplications(withBundleIdentifier: betterDisplayID).isEmpty)
}

func load(_ path: String) -> State {
    try! JSONDecoder().decode(State.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
}

/// What differs from the record. Brightness of the built-in screen changes by itself with the light in the
/// room, so it is compared loosely.
func differences(_ saved: State) -> [String] {
    let now = capture()
    var found: [String] = []
    if now.dithering != saved.dithering { found.append("GPU dithering: \(now.dithering as Any), was \(saved.dithering as Any)") }
    for screen in saved.screens {
        let name = screen.builtIn ? "built-in" : "monitor"
        guard let current = now.screens.first(where: { $0.uuid == screen.uuid }) else {
            found.append("\(name) is not listed")
            continue
        }
        if current.size != screen.size { found.append("\(name) resolution: \(current.size), was \(screen.size)") }
        if current.x != screen.x || current.y != screen.y { found.append("\(name) position: \(current.x),\(current.y), was \(screen.x),\(screen.y)") }
        if current.mirrors != screen.mirrors { found.append("\(name) mirroring changed") }
        if current.rotation != screen.rotation { found.append("\(name) rotation: \(current.rotation), was \(screen.rotation)") }
        if current.profile != screen.profile { found.append("\(name) color profile changed") }
        if let was = screen.brightness, let value = current.brightness, abs(was - value) > 0.08 {
            found.append("\(name) brightness: \(value), was \(was)")
        }
        for (code, value) in screen.controls where current.controls[code].map({ $0 != value }) ?? false {
            found.append("\(name) setting 0x\(String(code, radix: 16)): \(current.controls[code]!), was \(value)")
        }
    }
    if saved.betterDisplay != now.betterDisplay { found.append("BetterDisplay running: \(now.betterDisplay), was \(saved.betterDisplay)") }
    return found
}

/// BetterDisplay's own command line, the only thing that can bring back a mode it added.
func askBetterDisplay(_ arguments: [String]) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/Applications/BetterDisplay.app/Contents/MacOS/BetterDisplay")
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return }
    DispatchQueue.global().asyncAfter(deadline: .now() + 25) { if process.isRunning { process.terminate() } }
    process.waitUntilExit()
    RunLoop.main.run(until: Date().addingTimeInterval(6))
}

func restore(_ saved: State) {
    CGRestorePermanentDisplayConfiguration()
    if let dithering = saved.dithering, hardware.dithering() != dithering { hardware.setDithering(dithering) }
    RunLoop.main.run(until: Date().addingTimeInterval(4))
    let online = hardware.displays()
    let id = { (key: String) in online.first { uuid($0.id) == key }?.id }
    // Position, mode and mirroring first, all at once.
    var changes: [DisplayChange] = []
    for screen in saved.screens {
        guard let display = id(screen.uuid), let info = online.first(where: { $0.id == display }) else { continue }
        if uuid(info.mirrors) != screen.mirrors { changes.append(.mirror(display, of: id(screen.mirrors))) }
        if hardware.currentMode(of: display)?.id != screen.mode,
           let mode = hardware.modes(of: display).first(where: { $0.id == screen.mode }) {
            changes.append(.mode(display, mode))
        }
        if info.frame.minX != screen.x || info.frame.minY != screen.y {
            changes.append(.origin(display, CGPoint(x: screen.x, y: screen.y)))
        }
    }
    // For good, or macOS undoes it the moment this tool exits.
    if !changes.isEmpty { hardware.apply(changes, permanently: true) }
    for screen in saved.screens where !screen.builtIn {
        guard let display = id(screen.uuid) else { continue }
        for (code, value) in screen.controls {
            guard let known = DisplayRules.Code(rawValue: code), known != .input,
                  hardware.control(known, of: display)?.current != value else { continue }
            hardware.setControl(known, value, of: display)
        }
    }
    // Still not the recorded resolution: a mode BetterDisplay added, so ask it for it.
    for screen in saved.screens where !screen.builtIn && saved.betterDisplay {
        guard let display = id(screen.uuid), capture().screens.first(where: { $0.uuid == screen.uuid })?.size != screen.size
        else { continue }
        let words = screen.size.split(separator: " ")
        guard words.count > 2 else { continue }
        let sharp = words[0] != words[2]
        for arguments in [["-hiDPI=\(sharp ? "on" : "off")"], ["-resolution=\(words[0])"], ["-hiDPI=\(sharp ? "on" : "off")"]] {
            askBetterDisplay(["set", "-displayID=\(display)"] + arguments)
        }
    }
}

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    print("usage: display_guard save|restore|verify <file>")
    exit(2)
}
_ = NSApplication.shared
switch arguments[1] {
case "idle":
    // Seconds since the keyboard or mouse was last used.
    print(Int([CGEventType.mouseMoved, .keyDown, .leftMouseDown, .scrollWheel]
        .map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min()!))
case "save":
    let state = capture()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try! encoder.encode(state).write(to: URL(fileURLWithPath: arguments[2]))
    for screen in state.screens {
        print("saved \(screen.builtIn ? "built-in" : "monitor"): \(screen.size) at \(screen.x),\(screen.y), \(screen.controls.count) monitor settings")
    }
    print("BetterDisplay running: \(state.betterDisplay)")
case "quit-bd":
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: betterDisplayID)
    apps.forEach { $0.terminate() }
    for _ in 0..<50 where apps.contains(where: { !$0.isTerminated }) { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
    print(apps.allSatisfy(\.isTerminated) ? "BetterDisplay quit" : "BetterDisplay did not quit")
    exit(apps.allSatisfy(\.isTerminated) ? 0 : 1)
case "open-bd":
    if NSRunningApplication.runningApplications(withBundleIdentifier: betterDisplayID).isEmpty,
       let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: betterDisplayID) {
        let done = DispatchSemaphore(value: 0)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, _ in done.signal() }
        _ = done.wait(timeout: .now() + 20)
    }
    print("BetterDisplay opened")
case "restore":
    restore(load(arguments[2]))
    print("restored")
case "verify":
    let found = differences(load(arguments[2]))
    if found.isEmpty { print("verified: screens are as recorded") }
    else {
        found.forEach { print("DIFFERENT: \($0)") }
        exit(1)
    }
default:
    exit(2)
}
