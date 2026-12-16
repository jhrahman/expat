import Cocoa

/// Turns a click on a window's green button into "fill the display", the way Windows maximizes, in place of
/// macOS's own full screen. Holding Option while clicking gives the macOS behaviour back.
///
/// The tap sits on its own thread and must be quick: almost every click is let through after one rectangle
/// test. Only a click in the corner where the buttons are asks the window's app what is under the pointer.
final class GreenButton {
    private struct Press {
        let windowID: CGWindowID
        let pid: pid_t
        let button: CGRect
    }

    /// Called off the main thread when a click on the button completed.
    var toggle: (CGWindowID, pid_t) -> Void = { _, _ in }
    /// Tap thread only.
    private var press: Press?
    private lazy var tap = EventTap(types: [.leftMouseDown, .leftMouseUp]) { [weak self] type, event in
        guard let self else { return event }
        return self.handle(type, event)
    }

    /// The corner of a window that can hold the three buttons.
    private static let corner = CGSize(width: 110, height: 52)

    var isRunning: Bool { tap.isRunning }

    /// False if macOS refuses the tap, which means Accessibility access is missing. Main thread.
    @discardableResult
    func start() -> Bool { tap.start() }

    func stop() {
        tap.stop()
        press = nil
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> CGEvent? {
        let point = event.location
        if type == .leftMouseUp {
            guard let current = press else { return event }
            press = nil
            Log.debug("green button: released at \(point), inside=\(current.button.contains(point))")
            if current.button.contains(point) { toggle(current.windowID, current.pid) }
            return nil
        }
        press = nil
        // Option keeps macOS's own full screen; a click with other keys held is something else.
        guard event.flags.intersection([.maskAlternate, .maskCommand, .maskControl, .maskShift]).isEmpty,
              let window = WindowDetector.window(at: point, clickThroughOutlines: true),
              CGRect(origin: window.bounds.origin, size: Self.corner).contains(point) else { return event }
        let began = ProcessInfo.processInfo.systemUptime
        defer { Log.debug("green button: the click took \(Int((ProcessInfo.processInfo.systemUptime - began) * 1000)) ms to look at") }
        guard let button = Self.fullScreenButton(at: point, pid: window.pid) else {
            Log.debug("green button: nothing usable under the pointer at \(point) in window \(window.id)")
            return event
        }
        Log.debug("green button: taken at \(point), button \(button)")
        press = Press(windowID: window.id, pid: window.pid, button: button)
        return nil
    }

    /// The frame of the window's green button, if that is what lies under `point` and it can be used.
    private static func fullScreenButton(at point: CGPoint, pid: pid_t) -> CGRect? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.1)
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &found) == .success, let element = found else { return nil }
        func attribute<T>(_ name: String) -> T? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value as? T : nil
        }
        guard attribute("AXSubrole") == "AXFullScreenButton", attribute("AXEnabled") == true,
              let frame: AXValue = attribute("AXFrame") else { return nil }
        var rect = CGRect.zero
        return AXValueGetValue(frame, .cgRect, &rect) ? rect : nil
    }
}
