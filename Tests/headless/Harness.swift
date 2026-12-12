import Cocoa

var failures = 0
var skipped = 0
func check(_ condition: Bool, _ what: String) {
    print("\(condition ? "PASS" : "FAIL")  \(what)")
    if !condition { failures += 1 }
}
func skip(_ what: String) {
    print("SKIP  \(what)")
    skipped += 1
}

/// Waits with the app's events being handled, as the services under test need it. Without that, window
/// server news such as a window coming into sight never arrives.
func pause(_ seconds: TimeInterval) {
    let end = Date().addingTimeInterval(seconds)
    repeat {
        if let event = NSApp.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
    } while Date() < end
}

@discardableResult
func eventually(_ timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while Date() < end {
        if condition() { return true }
        pause(0.05)
    }
    return condition()
}

let testDefaults: UserDefaults = {
    let domain = "com.hoverfocus.app.dev"
    let defaults = UserDefaults(suiteName: domain)!
    defaults.removePersistentDomain(forName: domain)
    return defaults
}()

/// Windows cannot be seen or worked while the screen is locked.
var screenLocked: Bool { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true }

/// The folder holding the probe apps and anything a suite writes.
let work = URL(fileURLWithPath: CommandLine.arguments[1])
