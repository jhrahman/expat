import Cocoa

/// Bringing one window of another app to the front, and only that window.
enum WindowFocus {
    /// Unminimizes the window, gives it focus without raising its app's other windows, and raises it. Blocks on
    /// the other app, so call it off the main thread. `current` is the window that has focus now, if known.
    static func bringForward(_ window: AXWindow, pid: pid_t, current: CGWindowID?) {
        if let app = NSRunningApplication(processIdentifier: pid), app.isHidden { app.unhide() }
        if window.isMinimized { window.setMinimized(false) }
        if !SkyLight.focusWithoutRaise(pid: pid, windowID: window.id, currentWindowID: current) {
            NSRunningApplication(processIdentifier: pid)?.activate(options: [])
        }
        window.raise()
    }
}
