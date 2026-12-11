import Cocoa

/// Minimizes the active app when its Dock icon is clicked, and brings the same windows back on the next click.
/// State lives on `queue`, because it is all Accessibility work.
final class DockClicker {
    private struct Press {
        let point: CGPoint
        let time: TimeInterval
        let app: NSRunningApplication
        let action: DockRules.Action
        /// Windows to minimize or restore, front to back.
        let windows: [AXWindow]
    }

    private let queue = DispatchQueue(label: "hoverfocus.dock", qos: .userInitiated)
    private let settings = DockClickSettings.shared
    private var running = false
    private var press: Press?
    /// The frontmost app and when it became so, and the last app the user really left.
    private var current: (pid: pid_t, since: TimeInterval)?
    private var left: (pid: pid_t, at: TimeInterval)?
    private var lastClick: (point: CGPoint, time: TimeInterval)?
    private var activations: NSObjectProtocol?
    /// The windows we minimized, front to back, per app. Memory only.
    private var minimized: [pid_t: [CGWindowID]] = [:]

    /// Counts clicks, so a late check never fights a newer one.
    private var clicks = 0

    /// The Dock handles the same click. A short pause lets it go first; `perform` checks it did not win.
    private var delay: TimeInterval {
        #if DEV
        if let ms = UserDefaults.standard.object(forKey: "dock.delayMs") as? Int { return TimeInterval(ms) / 1000 }
        #endif
        return 0.02
    }

    func start() {
        guard !running else { return }
        running = true
        Log.debug("dock starting, trusted=\(AXIsProcessTrusted())")
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let now = ProcessInfo.processInfo.systemUptime
        queue.async {
            self.current = front.map { ($0, now) }
            self.left = nil
        }
        activations = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let time = ProcessInfo.processInfo.systemUptime
            self.queue.async { self.activated(app.processIdentifier, time) }
        }
        EventHub.shared.subscribe("dock", to: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            guard let self, let point = CGEvent(source: nil)?.location else { return }
            let modifiers = event.modifierFlags
            let time = event.timestamp
            if event.type == .leftMouseDown {
                guard DockRules.mayBeInDock(point, displays: ScreenGeometry.displays()) else {
                    self.queue.async {
                        self.press = nil
                        self.lastClick = (point, ProcessInfo.processInfo.systemUptime)
                    }
                    return
                }
                // Read now: by mouse up the Dock may have activated the clicked app.
                let front = NSWorkspace.shared.frontmostApplication
                self.queue.async { self.mouseDown(point, time, modifiers, front) }
            } else {
                self.queue.async { self.mouseUp(point, time, modifiers) }
            }
        }
    }

    func stop() {
        EventHub.shared.unsubscribe("dock")
        if let activations { NSWorkspace.shared.notificationCenter.removeObserver(activations) }
        activations = nil
        running = false
        queue.async {
            self.press = nil
            self.minimized = [:]
        }
    }

    func reset() {
        queue.async {
            self.press = nil
            self.left = nil
        }
    }

    private func activated(_ pid: pid_t, _ time: TimeInterval) {
        guard pid != current?.pid else { return }
        if let current, DockRules.wasInUse(frontFor: time - current.since,
                                           clickedSince: (lastClick?.time ?? 0) >= current.since - 0.5) {
            left = (current.pid, time)
        }
        current = (pid, time)
    }

    /// The app lost focus a moment ago, with nothing to show the user meant it to.
    private func stillCounts(_ pid: pid_t) -> Bool {
        guard let left, left.pid == pid else { return false }
        let ago = ProcessInfo.processInfo.systemUptime - left.at
        let clickedElsewhere = lastClick.map {
            $0.time >= left.at - 0.5 && WindowDetector.window(at: $0.point)?.pid != pid
        } ?? false
        return DockRules.stillActive(leftAgo: ago,
                                     lastKeyAgo: CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown),
                                     clickedElsewhere: clickedElsewhere, uncovered: isUncovered(pid))
    }

    /// No other app's window lies over the app's front window.
    private func isUncovered(_ pid: pid_t) -> Bool {
        let windows = WindowDetector.orderedWindows()
        guard let index = windows.firstIndex(where: { $0.pid == pid }) else { return false }
        return !windows.prefix(index).contains { $0.bounds.insetBy(dx: 1, dy: 1).intersects(windows[index].bounds) }
    }

    private func mouseDown(_ point: CGPoint, _ time: TimeInterval, _ modifiers: NSEvent.ModifierFlags,
                           _ front: NSRunningApplication?) {
        press = nil
        clicks += 1
        // Remembered after looking, so this click does not count against itself.
        defer { lastClick = (point, ProcessInfo.processInfo.systemUptime) }
        guard AXIsProcessTrusted(), DockRules.isPlainClick(modifiers: modifiers, duration: 0, from: point, to: point),
              let url = DockItem.application(at: point) else { return }
        let path = url.standardizedFileURL.path
        let isClicked = { (app: NSRunningApplication) in
            app.bundleURL.map { DockRules.isSameApp(dockItem: path, running: $0.standardizedFileURL.path) } ?? false
        }
        let app: NSRunningApplication
        if let front, isClicked(front) {
            app = front
        } else if let other = NSWorkspace.shared.runningApplications.first(where: isClicked), stillCounts(other.processIdentifier) {
            app = other
        } else {
            return
        }
        let pid = app.processIdentifier
        guard pid != ProcessInfo.processInfo.processIdentifier else { return }

        let windows = AXWindow.standardWindows(pid: pid)
        let visible = windows.filter { !$0.isMinimized }
        let ours = (minimized[pid] ?? []).compactMap { id in windows.first { $0.id == id && $0.isMinimized } }
        let action = DockRules.action(isFrontmost: true,
                                      isExcluded: app.bundleIdentifier.map(settings.excluded.contains) ?? false,
                                      visibleWindows: visible.count, hasFullScreen: visible.contains { $0.isFullScreen },
                                      minimizedByUs: ours.count)
        guard action != .nothing else { return }
        let targets = action == .restore ? ours : settings.mode == .front ? Array(visible.prefix(1)) : visible
        press = Press(point: point, time: time, app: app, action: action, windows: targets)
    }

    private func mouseUp(_ point: CGPoint, _ time: TimeInterval, _ modifiers: NSEvent.ModifierFlags) {
        guard let current = press else { return }
        press = nil
        guard DockRules.isPlainClick(modifiers: modifiers, duration: time - current.time, from: current.point, to: point) else { return }
        queue.asyncAfter(deadline: .now() + delay) { self.perform(current) }
    }

    private func perform(_ press: Press) {
        let pid = press.app.processIdentifier
        let started = ProcessInfo.processInfo.systemUptime
        defer {
            Log.debug("dock \(press.action) \(press.windows.map(\.id)) of pid \(pid) took \(Int((ProcessInfo.processInfo.systemUptime - started) * 1000)) ms")
        }
        switch press.action {
        case .minimize:
            // Front first. macOS animates one window at a time, so the one being looked at has to go first.
            press.windows.forEach { $0.setMinimized(true) }
            // In front window mode earlier ones stay remembered, newest first.
            let earlier = (minimized[pid] ?? []).filter { id in !press.windows.contains { $0.id == id } }
            minimized[pid] = press.windows.map(\.id) + (settings.mode == .front ? earlier : [])
            // A slow app may handle the Dock's click after ours and bring a window back. Look once more.
            let click = clicks
            queue.asyncAfter(deadline: .now() + 0.4) {
                guard click == self.clicks else { return }
                press.windows.filter { !$0.isMinimized }.forEach { $0.setMinimized(true) }
            }
        case .restore:
            // Back first, so the stacking order comes out as it was.
            press.windows.reversed().forEach { $0.setMinimized(false) }
            press.windows.first?.raise()
            minimized[pid] = nil
        case .nothing:
            break
        }
        minimized = minimized.filter { NSRunningApplication(processIdentifier: $0.key) != nil }
    }
}
