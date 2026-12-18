// Test probe: opens windows at the given positions and logs what reaches them.
// Usage: probe <log file> <name:x,y,w,h[:fixed|dialog|tabs]>...   (CG coordinates, top-left origin)
import Cocoa

let args = Array(CommandLine.arguments.dropFirst())
let logURL = URL(fileURLWithPath: args[0])
FileManager.default.createFile(atPath: logURL.path, contents: nil)
let logHandle = try! FileHandle(forWritingTo: logURL)

func log(_ line: String) {
    logHandle.write(Data((line + "\n").utf8))
}

/// A click that only activates the window never reaches mouseDown, which is how lost first clicks show up.
final class ProbeView: NSView {
    override func mouseDown(with event: NSEvent) { log("mouseDown \(window!.title)") }
    override func scrollWheel(with event: NSEvent) {
        log("scroll \(window!.title) \(event.scrollingDeltaY) \(event.scrollingDeltaX) \(event.hasPreciseScrollingDeltas ? 1 : 0) \(event.timestamp)")
    }
}

/// Stands in for a browser's tab strip: a drag that starts at the top of the window does not move it.
final class TabStripView: NSView {
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) { log("mouseDown \(window!.title)") }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
// With "Prefer tabs: Always" in System Settings, macOS would merge a probe's windows into one.
NSWindow.allowsAutomaticWindowTabbing = false
let primaryHeight = NSScreen.screens[0].frame.height
var windows: [NSWindow] = []

for spec in args.dropFirst() {
    let parts = spec.split(separator: ":")
    let n = parts[1].split(separator: ",").map { CGFloat(Double($0)!) }
    let kind = parts.count > 2 ? String(parts[2]) : ""
    let style: NSWindow.StyleMask = kind == "fixed" ? [.titled] : [.titled, .closable, .resizable, .miniaturizable]
    let w = NSWindow(contentRect: .zero, styleMask: style, backing: .buffered, defer: false)
    w.title = String(parts[0])
    w.isReleasedWhenClosed = false
    w.contentView = kind == "tabs" ? TabStripView() : ProbeView()
    if kind == "tabs" {
        w.styleMask.insert(.fullSizeContentView)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovable = false
    }
    if kind == "dialog" { w.setAccessibilitySubrole(.dialog) }
    w.setFrame(NSRect(x: n[0], y: primaryHeight - n[1] - n[3], width: n[2], height: n[3]), display: true)
    w.orderFrontRegardless()
    windows.append(w)
    NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: w, queue: .main) { _ in log("key \(w.title)") }
    NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: w, queue: .main) { _ in log("resignKey \(w.title)") }
    log("window \(w.title) \(w.windowNumber)")
}
// SIGUSR1 renames the first window, for tests of title changes.
signal(SIGUSR1, SIG_IGN)
let rename = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
rename.setEventHandler { windows.first?.title = "Renamed" }
rename.resume()
app.run()
