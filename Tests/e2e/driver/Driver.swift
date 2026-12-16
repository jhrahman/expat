// Shared test driver: synthetic mouse input, probe processes, window order and results.
import Cocoa

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let out = root.appendingPathComponent("build/e2e")
let devID = "com.hoverfocus.app.dev"
let devLog = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/ExpatDev.log")

var children: [Process] = []

func finish(_ code: Int32) -> Never {
    CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: cursor(), mouseButton: .left)?.post(tap: .cghidEventTap)
    children.filter(\.isRunning).forEach { $0.terminate() }
    exit(code)
}

func abort(_ why: String) -> Never {
    print("ABORTED: \(why)")
    finish(2)
}

func wait(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }

/// Polls until the condition holds. Only the test driver polls, never the app.
@discardableResult
func eventually(_ timeout: TimeInterval = 2, _ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    repeat {
        if condition() { return true }
        wait(0.05)
    } while Date() < deadline
    return false
}

@discardableResult
func spawn(_ path: String, _ args: [String]) -> Process {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    p.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("VSCODE_") && !$0.key.hasPrefix("ELECTRON_") }
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { abort("cannot start \(path): \(error)") }
    children.append(p)
    return p
}

func run(_ path: String, _ args: [String]) {
    let p = spawn(path, args)
    p.waitUntilExit()
    children.removeAll { $0 === p }
}

// MARK: - Mouse

private var lastPosted: CGPoint?

func cursor() -> CGPoint { CGEvent(source: nil)!.location }

/// Stops the run if someone else moved the mouse, so a test never fights the user.
func checkUser() {
    if let p = lastPosted, hypot(cursor().x - p.x, cursor().y - p.y) > 4 { abort("the mouse was moved by someone else") }
    if let session = CGSessionCopyCurrentDictionary() as? [String: Any], session["CGSSessionScreenIsLocked"] as? Bool == true {
        abort("the screen is locked")
    }
}

private func post(_ type: CGEventType, _ p: CGPoint, flags: CGEventFlags = []) {
    checkUser()
    let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)!
    event.flags = flags
    event.post(tap: .cghidEventTap)
    lastPosted = p
    wait(0.05)
}

/// Jumps straight to the point, so the pointer does not rest on the user's windows on the way.
func move(_ p: CGPoint) { post(.mouseMoved, p) }

/// Pushes against the bottom screen edge, which is what brings up an auto-hidden Dock.
func push(into edge: CGPoint) {
    move(CGPoint(x: edge.x, y: edge.y - 40))
    for _ in 0..<12 {
        checkUser()
        let event = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: edge, mouseButton: .left)!
        event.setIntegerValueField(.mouseEventDeltaY, value: 12)
        event.post(tap: .cghidEventTap)
        lastPosted = edge
        wait(0.05)
    }
    wait(1)
}

/// After something other than the driver or the user has moved the pointer, such as a display change.
func forgetPointer() { lastPosted = nil }

/// A system dialog, such as a permission prompt: a click meant for a probe must never answer one.
func systemDialog() -> Bool {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.contains { ["UserNotificationCenter", "SecurityAgent", "universalAccessAuthWarn"].contains($0[kCGWindowOwnerName as String] as? String ?? "") }
}

/// Presses only on a probe window, never on anything belonging to the user.
func press(_ p: CGPoint) {
    if systemDialog() { abort("a system dialog is open: answer it first") }
    guard let top = topWindow(at: p), probes.contains(where: { $0.pid == top.pid }) else {
        abort("refusing to click at \(p): not a probe window")
    }
    post(.leftMouseDown, p)
}

func release(_ p: CGPoint) { post(.leftMouseUp, p) }
func drag(_ p: CGPoint) { post(.leftMouseDragged, p) }

func click(_ p: CGPoint) {
    move(p)
    press(p)
    release(p)
    wait(0.3)
}

// MARK: - Scrolling

enum ScrollSource {
    /// A notched mouse wheel: counted in lines.
    case wheel
    /// A wheel whose driver sends points, with no gesture phase.
    case fineWheel
    /// A trackpad gesture.
    case trackpad
}

/// Scrolls over a probe window, and never over anything else.
func scroll(_ p: CGPoint, dy: Int32 = 0, dx: Int32 = 0, from source: ScrollSource = .wheel, flags: CGEventFlags = []) {
    move(p)
    guard let top = topWindow(at: p), probes.contains(where: { $0.pid == top.pid }) else {
        abort("refusing to scroll at \(p): not a probe window")
    }
    let event = CGEvent(scrollWheelEvent2Source: nil, units: source == .wheel ? .line : .pixel, wheelCount: 2,
                        wheel1: dy, wheel2: dx, wheel3: 0)!
    if source == .trackpad { event.setIntegerValueField(.scrollWheelEventScrollPhase, value: 2) }
    event.flags = flags
    event.post(tap: .cghidEventTap)
}

struct Scrolled { let y: Double, x: Double, precise: Bool, time: Double }

/// What a probe has received since the last `forget()`, once it has gone quiet.
func scrolled(_ p: Probe) -> [Scrolled] {
    var count = -1
    let deadline = Date().addingTimeInterval(4)
    repeat {
        count = p.news.count
        wait(0.45)
    } while p.news.count != count && Date() < deadline
    return p.news.compactMap { line in
        let f = line.split(separator: " ")
        guard f.first == "scroll", f.count == 6 else { return nil }
        return Scrolled(y: Double(f[2])!, x: Double(f[3])!, precise: f[4] == "1", time: Double(f[5])!)
    }
}

/// Event taps the dev app holds right now.
func devTapCount() -> Int {
    var count: UInt32 = 0
    CGGetEventTapList(0, nil, &count)
    var taps = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
    CGGetEventTapList(count, &taps, &count)
    return taps.prefix(Int(count)).filter { $0.tappingProcess == devPID && $0.options == .defaultTap && $0.enabled }.count
}

func killDev() {
    kill(devPID, SIGKILL)
    quitDev()
}

// MARK: - Settings window controls

/// Finds a control in the dev app's settings window by role and the start of its VoiceOver name.
func control(_ role: String, _ name: String) -> AXUIElement? {
    func value(_ e: AXUIElement, _ a: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
    }
    func find(_ e: AXUIElement) -> AXUIElement? {
        if value(e, kAXRoleAttribute) as? String == role, (value(e, kAXDescriptionAttribute) as? String)?.hasPrefix(name) == true { return e }
        return (value(e, kAXChildrenAttribute) as? [AXUIElement] ?? []).lazy.compactMap(find).first
    }
    let windows = value(AXUIElementCreateApplication(devPID), kAXWindowsAttribute) as? [AXUIElement] ?? []
    return windows.lazy.compactMap(find).first
}

@discardableResult
func pressControl(_ element: AXUIElement?) -> Bool {
    guard let element, AXUIElementPerformAction(element, kAXPressAction as CFString) == .success else { return false }
    wait(0.4)
    return true
}

/// Picks a segment of a segmented control.
func choose(_ segment: String, in group: String) -> Bool {
    guard let radio = control("AXRadioGroup", group) else { return false }
    var children: CFTypeRef?
    AXUIElementCopyAttributeValue(radio, kAXChildrenAttribute as CFString, &children)
    return pressControl((children as? [AXUIElement])?.first { child in
        var name: CFTypeRef?
        AXUIElementCopyAttributeValue(child, kAXDescriptionAttribute as CFString, &name)
        return name as? String == segment
    })
}

/// Moves a slider up by pressing its increment action.
func raiseSlider(_ name: String, times: Int) -> Bool {
    guard let slider = control("AXSlider", name) else { return false }
    for _ in 0..<times where AXUIElementPerformAction(slider, kAXIncrementAction as CFString) != .success { return false }
    wait(0.4)
    return true
}

// MARK: - Dock

private func axValue(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

private func dockElement() -> AXUIElement {
    AXUIElementCreateApplication(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")[0].processIdentifier)
}

private func isBundle(_ element: AXUIElement, _ app: String) -> Bool {
    (axValue(element, kAXURLAttribute) as? URL)?.standardizedFileURL.path == out.appendingPathComponent("\(app).app").standardizedFileURL.path
}

/// Where a probe app's Dock icon is right now.
private func dockIcon(_ app: String) -> CGPoint? {
    for list in axValue(dockElement(), kAXChildrenAttribute) as? [AXUIElement] ?? [] {
        for item in axValue(list, kAXChildrenAttribute) as? [AXUIElement] ?? [] where isBundle(item, app) {
            var origin = CGPoint.zero, size = CGSize.zero
            guard let p = axValue(item, kAXPositionAttribute), let s = axValue(item, kAXSizeAttribute) else { return nil }
            AXValueGetValue(p as! AXValue, .cgPoint, &origin)
            AXValueGetValue(s as! AXValue, .cgSize, &size)
            return CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
        }
    }
    return nil
}

/// Set while the Dock auto-hides: where the pointer has to go to bring it up.
var dockEdge: CGPoint?

/// Clicks a probe app's own Dock icon, and nothing else in the Dock.
func clickDockIcon(_ app: String, flags: CGEventFlags = [], hold: TimeInterval = 0) -> Bool {
    guard eventually(5, { dockIcon(app) != nil }) else { return false }
    if let edge = dockEdge { push(into: edge) }
    // Magnification shifts the icons as the pointer arrives, so keep adjusting until it is really on the icon.
    func onIcon() -> Bool {
        let p = cursor()
        var hit: AXUIElement?
        return AXUIElementCopyElementAtPosition(dockElement(), Float(p.x), Float(p.y), &hit) == .success
            && hit.map { isBundle($0, app) } == true
    }
    for attempt in 0..<10 where attempt < 3 || !onIcon() {
        guard let icon = dockIcon(app) else { return false }
        move(icon)
        wait(0.4)
    }
    guard onIcon() else {
        print("      Dock icon of \(app) not under the pointer: pointer \(cursor()), icon centre \(String(describing: dockIcon(app)))")
        return false
    }
    let p = cursor()
    post(.leftMouseDown, p, flags: flags)
    wait(hold)
    post(.leftMouseUp, p, flags: flags)
    return true
}

// MARK: - Windows

struct Win { let id: CGWindowID; let pid: pid_t; let bounds: CGRect }

/// Normal windows on screen, front to back.
func windows() -> [Win] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { w in
        guard (w[kCGWindowLayer as String] as? Int) == 0,
              let b = CGRect(dictionaryRepresentation: w[kCGWindowBounds as String] as! NSDictionary) else { return nil }
        return Win(id: w[kCGWindowNumber as String] as! CGWindowID, pid: w[kCGWindowOwnerPID as String] as! pid_t, bounds: b)
    }
}

func topWindow(at p: CGPoint) -> Win? { windows().first { $0.bounds.contains(p) } }

func frontmostPID() -> pid_t? {
    var app: CFTypeRef?
    guard AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedApplicationAttribute as CFString, &app) == .success else { return nil }
    var pid: pid_t = 0
    return AXUIElementGetPid(app as! AXUIElement, &pid) == .success ? pid : nil
}

/// Asks the app itself, which also works for apps whose focused window is slow to report.
func isFront(_ pid: pid_t) -> Bool {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, &value)
    return value as? Bool == true
}

// MARK: - Probes

final class Probe {
    let pid: pid_t
    let log: URL
    private var mark = 0

    init(_ executable: String, _ args: [String], log: URL) {
        try? FileManager.default.removeItem(at: log)
        self.log = log
        pid = spawn(executable, args).processIdentifier
    }

    var lines: [String] { ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }
    /// Lines written since the last `forget()`.
    var news: [String] { Array(lines.dropFirst(mark)) }
    func forget() { mark = lines.count }
    func saw(_ line: String, within: TimeInterval = 1.5) -> Bool { eventually(within) { news.contains(line) } }

    func id(_ name: String) -> CGWindowID? {
        lines.first { $0.hasPrefix("window \(name) ") }.flatMap { CGWindowID($0.split(separator: " ")[2]) }
    }

    func frame(_ name: String) -> CGRect? {
        windows().first { $0.id == id(name) }?.bounds
    }

    /// Titles of the minimized windows, asked through Accessibility.
    var minimized: Set<String> {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value)
        return Set((value as? [AXUIElement] ?? []).compactMap { window in
            var flag: CFTypeRef?, title: CFTypeRef?
            AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &flag)
            AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &title)
            return flag as? Bool == true ? title as? String : nil
        })
    }

    /// 1 is the front window. Java probes report no window number, so they are matched by process.
    func depth(_ name: String) -> Int? {
        guard let line = lines.first(where: { $0.hasPrefix("window \(name) ") }),
              let id = CGWindowID(line.split(separator: " ")[2]) else { return nil }
        return windows().firstIndex { id == 0 ? $0.pid == pid : $0.id == id }.map { $0 + 1 }
    }
}

var probes: [Probe] = []

/// Builds one of the probe apps and waits for its windows.
func launchProbe(_ app: String, _ specs: [String]) -> Probe {
    let log = out.appendingPathComponent("\(app).log")
    let p = Probe(out.appendingPathComponent("\(app).app/Contents/MacOS/probe").path, [log.path] + specs, log: log)
    probes.append(p)
    guard eventually(10, { p.lines.filter { $0.hasPrefix("window ") }.count == specs.count }) else { abort("\(app) did not open") }
    return p
}

/// Some apps ignore a polite request, and a test must never hang on one.
func stop(_ child: Process) {
    child.terminate()
    if !eventually(5, { !child.isRunning }) { kill(child.processIdentifier, SIGKILL) }
}

func closeProbes() {
    for child in children where child !== devApp { stop(child) }
    children.removeAll { $0 !== devApp }
    probes = []
}

// MARK: - App under test

private var devApp: Process?

/// Starts the dev app with exactly these settings, and confirms it is really monitoring.
func launchDev(_ settings: [String: String] = [:], window: String? = nil) {
    quitDev()
    run("/usr/bin/defaults", ["delete", devID])
    var all = ["enabled": "-bool true", "delayMs": "-int 100", "raiseOnFocus": "-bool false", "debug": "-bool true",
               "snap.enabled": "-bool false", "dock.enabled": "-bool false", "scroll.enabled": "-bool false", "taskbar.enabled": "-bool false", "quitOnClose.enabled": "-bool false", "switcher.enabled": "-bool false", "keys.enabled": "-bool false", "showDockIcon": "-bool false", "promptedAccessibility": "-bool true"]
    all.merge(settings) { $1 }
    for (key, value) in all {
        run("/usr/bin/defaults", ["write", devID, key] + value.split(separator: " ").map(String.init))
    }
    try? Data().write(to: devLog)
    devApp = spawn(root.appendingPathComponent("build/dev/Expat Dev.app/Contents/MacOS/ExpatDev").path, window.map { ["--tab", $0] } ?? ["--hidden"])
    for (key, started) in [("enabled", "monitor starting, trusted=true"), ("snap.enabled", "snap starting, trusted=true"),
                          ("dock.enabled", "dock starting, trusted=true"),
                          ("scroll.enabled", "scroll starting, trusted=true tap=true"),
                          ("taskbar.enabled", "taskbar starting, trusted=true"),
                          ("switcher.enabled", "switcher starting, trusted=true"),
                          ("keys.enabled", "keys starting, trusted=true")]
    where all[key] == "-bool true" {
        guard eventually(5, { (try? String(contentsOf: devLog, encoding: .utf8))?.contains(started) == true }) else {
            abort("the dev app is not monitoring (is Accessibility available to this terminal?)")
        }
    }
    wait(0.5)
}

var devPID: pid_t { devApp?.processIdentifier ?? 0 }

// MARK: - Menu bar panel

private func panelValue(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

/// A button of the open panel, by its exact VoiceOver name.
func panelButton(_ name: String) -> AXUIElement? {
    func find(_ element: AXUIElement, _ depth: Int) -> AXUIElement? {
        if panelValue(element, kAXRoleAttribute) as? String == "AXButton" || panelValue(element, kAXRoleAttribute) as? String == "AXCheckBox",
           panelValue(element, kAXDescriptionAttribute) as? String == name { return element }
        guard depth < 12 else { return nil }
        return (panelValue(element, kAXChildrenAttribute) as? [AXUIElement] ?? []).lazy.compactMap { find($0, depth + 1) }.first
    }
    return find(AXUIElementCreateApplication(devPID), 0)
}

/// Opens or closes the panel by pressing the menu bar icon, without moving the pointer.
func pressStatusItem() -> Bool {
    var bar: CFTypeRef?
    guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(devPID), "AXExtrasMenuBar" as CFString, &bar) == .success,
          let item = (panelValue(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement])?.first,
          AXUIElementPerformAction(item, kAXPressAction as CFString) == .success else { return false }
    wait(0.5)
    return true
}

/// Presses a utility's tile, or "Settings", in the panel, and closes the panel again.
func pressMenuItem(_ title: String) -> Bool {
    let name = title == "Settings…" ? "Settings" : title
    guard pressStatusItem(), pressControl(panelButton(name)) else { return false }
    // Opening the settings window closes the panel by itself.
    if name != "Settings" { _ = pressStatusItem() }
    return true
}

func quitDev() {
    guard let p = devApp else { return }
    p.terminate()
    p.waitUntilExit()
    children.removeAll { $0 === p }
    devApp = nil
}

// MARK: - Results

private var results: [(String, String)] = []
struct Failure: Error { let reason: String; let skip: Bool }

func expect(_ condition: Bool, _ what: String) throws {
    if !condition { throw Failure(reason: what, skip: false) }
}

/// For things the test needs before it can say anything about the app.
func require(_ condition: Bool, _ what: String) throws {
    if !condition { throw Failure(reason: what, skip: true) }
}

/// Optional second argument: only run cases whose name contains it.
let only = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : ""

/// Everything stacked under the pointer, on every layer, to explain a failure.
func stackAtCursor() -> String {
    let p = cursor()
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    let under = list.compactMap { w -> String? in
        guard let b = CGRect(dictionaryRepresentation: w[kCGWindowBounds as String] as! NSDictionary), b.contains(p) else { return nil }
        return "  layer \(w[kCGWindowLayer as String]!) \(w[kCGWindowOwnerName as String] ?? "?") \(w[kCGWindowNumber as String]!) \(b)"
    }
    return "pointer \(p)\n" + under.joined(separator: "\n")
}

func test(_ name: String, _ body: () throws -> Void) {
    guard only.isEmpty || name.contains(only) else { return }
    checkUser()
    probes.forEach { $0.forget() }
    do {
        try body()
        results.append(("PASS", name))
    } catch let f as Failure {
        results.append((f.skip ? "SKIP" : "FAIL", "\(name): \(f.reason)"))
        if !f.skip {
            // One file per display.
            let shots = displayCount().map { out.appendingPathComponent("fail-\(results.count)-display\($0).png").path }
            try? stackAtCursor().write(to: out.appendingPathComponent("fail-\(results.count).txt"), atomically: true, encoding: .utf8)
            run("/usr/sbin/screencapture", ["-x"] + shots)
            try? FileManager.default.copyItem(at: devLog, to: out.appendingPathComponent("fail-\(results.count).log"))
        }
    } catch {
        results.append(("FAIL", "\(name): \(error)"))
    }
    print("\(results.last!.0)  \(results.last!.1)")
}

private func displayCount() -> [Int] {
    var count: UInt32 = 0
    CGGetActiveDisplayList(0, nil, &count)
    return Array(1...Int(count))
}

func untested(_ name: String) {
    guard only.isEmpty else { return }
    results.append(("SKIP", "\(name): no test written yet"))
    print("SKIP  \(results.last!.1)")
}

func report() -> Never {
    let count = { (kind: String) in results.filter { $0.0 == kind }.count }
    print("\n\(count("PASS")) passed, \(count("FAIL")) failed, \(count("SKIP")) skipped (untested)")
    finish(count("FAIL") == 0 ? 0 : 1)
}
