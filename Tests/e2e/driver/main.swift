// Runs the suites. "./e2e.sh hover" (or snap, dock, scroll, journey, taskbar, app, feature, tools, real, matrix) runs one of them.
// The matrix changes system settings, so it only runs when asked for by name.
import Cocoa

// Run in a separate process, because a running one keeps the old screen frames.
if only == "--frames" {
    let height = NSScreen.screens[0].frame.height
    for s in NSScreen.screens {
        let f = s.frame, v = s.visibleFrame
        print(f.minX, height - f.maxY, f.width, f.height, v.minX, height - v.maxY, v.width, v.height)
    }
    exit(0)
}

signal(SIGINT, SIG_IGN)
let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
interrupt.setEventHandler { abort("interrupted") }
interrupt.resume()

guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else { abort("this terminal has no Accessibility access") }
if systemDialog() { abort("a system dialog is open: answer it first") }

// Wait for a quiet moment instead of grabbing the mouse out of the user's hand.
let idle = { [CGEventType.mouseMoved, .keyDown, .leftMouseDown, .scrollWheel]
    .map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min()! }
if !eventually(600, { idle() > 8 }) { abort("the Mac was never idle") }

let displays: [CGRect] = {
    var ids = [CGDirectDisplayID](repeating: 0, count: 8)
    var count: UInt32 = 0
    CGGetActiveDisplayList(8, &ids, &count)
    return ids.prefix(Int(count)).map(CGDisplayBounds)
}()
let main = CGDisplayBounds(CGMainDisplayID())
let second = displays.first { $0 != main }


func rect(_ screen: CGRect, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> String {
    "\(Int(screen.minX + x)),\(Int(screen.minY + y)),\(Int(w)),\(Int(h))"
}
func point(_ screen: CGRect, _ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: screen.minX + x, y: screen.minY + y) }

let neutral = point(main, main.width - 5, main.height / 2)

// A filter naming one suite skips opening the others' windows.
let suites = [("hover", hoverSuite), ("snap", snapSuite), ("dock", dockSuite), ("scroll", scrollSuite), ("journey", journeySuite), ("taskbar", taskbarSuite), ("switcher", switcherSuite), ("keys", keysSuite), ("app", appSuite), ("feature", featureSuite),
              ("tools", toolsSuite), ("real", realSuite),
              ("matrix", matrixSuite)]
for (name, suite) in suites {
    if suites.contains(where: { only.hasPrefix($0.0) && $0.0 != name }) { continue }
    if name == "matrix" && !only.hasPrefix("matrix") { continue }
    suite()
    closeProbes()
}

move(neutral)
report()
