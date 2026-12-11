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
        /// Every window on screen as stacked at mouse down, before the Dock reacted.
        var before: [HoverWindow] = []
        var displays: [Display] = []
    }

    private let queue = DispatchQueue(label: "hoverfocus.dock", qos: .userInitiated)
    private let settings = DockClickSettings.shared
    private var running = false
    private var press: Press?
    private var focus = RecentFocus<pid_t>()
    private var lastClick: (point: CGPoint, time: TimeInterval)?
    private var activations: NSObjectProtocol?
    /// The windows we minimized, front to back, per app. Memory only.
    private var minimized: [pid_t: [CGWindowID]] = [:]

    /// Counts every click, so a late check never fights something the user did since.
    private var clicks = 0
    /// What was last asked of each app, while its animations run. An app does not answer Accessibility
    /// questions during them, so a quick next click has to go by this instead.
    private var animating: [pid_t: (windows: [AXWindow], away: Bool, until: TimeInterval)] = [:]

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
            self.focus = RecentFocus()
            if let front { self.focus.focused(front, at: now, lastClick: 0) }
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
                        self.clicks += 1
                        self.lastClick = (point, ProcessInfo.processInfo.systemUptime)
                    }
                    return
                }
                // Read now: by mouse up the Dock may have activated the clicked app.
                let front = NSWorkspace.shared.frontmostApplication
                let displays = ScreenGeometry.displays()
                self.queue.async { self.mouseDown(point, time, modifiers, front, displays) }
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
            self.focus.forget()
        }
    }

    private func activated(_ pid: pid_t, _ time: TimeInterval) {
        focus.focused(pid, at: time, lastClick: lastClick?.time ?? 0)
    }

    /// The app lost focus a moment ago, with nothing to show the user meant it to.
    private func stillCounts(_ pid: pid_t) -> Bool {
        guard let left = focus.left, left.id == pid else { return false }
        let ago = ProcessInfo.processInfo.systemUptime - left.at
        let clickedElsewhere = lastClick.map {
            $0.time >= left.at - 0.5 && WindowDetector.window(at: $0.point)?.pid != pid
        } ?? false
        return RecentFocusRules.stillActive(leftAgo: ago,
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
                           _ front: NSRunningApplication?, _ displays: [Display]) {
        press = nil
        clicks += 1
        let stacking = WindowDetector.orderedWindows()
        // Remembered after looking, so this click does not count against itself.
        defer { lastClick = (point, ProcessInfo.processInfo.systemUptime) }
        guard AXIsProcessTrusted(), DockRules.isPlainClick(modifiers: modifiers, duration: 0, from: point, to: point),
              let url = DockItem.application(at: point) else { return }
        let path = url.standardizedFileURL.path
        let isClicked = { (app: NSRunningApplication) in
            app.bundleURL.map { DockRules.isSameApp(dockItem: path, running: $0.standardizedFileURL.path) } ?? false
        }
        let app: NSRunningApplication
        var inUse = true
        if let front, isClicked(front) {
            app = front
        } else if let other = NSWorkspace.shared.runningApplications.first(where: isClicked) {
            app = other
            inUse = stillCounts(other.processIdentifier)
            // Otherwise only of interest if we have windows of its to bring back.
            guard inUse || !(minimized[other.processIdentifier] ?? []).isEmpty else { return }
        } else {
            return
        }
        let pid = app.processIdentifier
        guard pid != ProcessInfo.processInfo.processIdentifier else { return }

        guard !(app.bundleIdentifier.map(settings.excluded.contains) ?? false) else { return }
        if let busy = animating[pid], busy.until > ProcessInfo.processInfo.systemUptime, settings.mode == .all {
            // Changed their mind: send the same windows back the other way.
            press = Press(point: point, time: time, app: app, action: busy.away ? .restore : .minimize, windows: busy.windows,
                          before: stacking, displays: displays)
            return
        }

        var windows = AXWindow.standardWindows(pid: pid)
        if settings.scope == .dockDisplay {
            // The Dock that was clicked is on the display under the pointer.
            let here = ScreenGeometry.index(of: CGRect(origin: point, size: CGSize(width: 1, height: 1)), in: displays)
            windows = windows.filter { window in window.frame.flatMap { ScreenGeometry.index(of: $0, in: displays) } == here }
        }
        let visible = windows.filter { !$0.isMinimized }
        let ours = (minimized[pid] ?? []).compactMap { id in windows.first { $0.id == id && $0.isMinimized } }
        let action = DockRules.action(isFrontmost: inUse, isExcluded: false, visibleWindows: visible.count,
                                      hasFullScreen: visible.contains { $0.isFullScreen }, minimizedByUs: ours.count)
        guard action != .nothing else { return }
        let targets = action == .restore ? ours : settings.mode == .front ? Array(visible.prefix(1)) : visible
        press = Press(point: point, time: time, app: app, action: action, windows: targets, before: stacking, displays: displays)
    }

    private func mouseUp(_ point: CGPoint, _ time: TimeInterval, _ modifiers: NSEvent.ModifierFlags) {
        guard let current = press else { return }
        press = nil
        guard DockRules.isPlainClick(modifiers: modifiers, duration: time - current.time, from: current.point, to: point) else { return }
        queue.asyncAfter(deadline: .now() + delay) { self.perform(current) }
    }

    private func perform(_ press: Press) {
        let pid = press.app.processIdentifier
        Log.debug("dock \(press.action) \(press.windows.map(\.id)) of pid \(pid)")
        let away: Bool
        switch press.action {
        case .minimize:
            away = true
            // Otherwise the app's other windows stay pulled forward, on whatever screen they are.
            FocusHandoff.putBack(press.before, moving: Set(press.windows.map(\.id)), of: pid, displays: press.displays, focusNext: true)
            // Front first. macOS animates one window at a time, so the one being looked at has to go first.
            press.windows.forEach { $0.setMinimized(true) }
            // In front window mode earlier ones stay remembered, newest first.
            let earlier = (minimized[pid] ?? []).filter { id in !press.windows.contains { $0.id == id } }
            minimized[pid] = press.windows.map(\.id) + (settings.mode == .front ? earlier : [])
        case .restore:
            away = false
            // Back first, so the stacking order comes out as it was.
            press.windows.reversed().forEach { $0.setMinimized(false) }
            press.windows.first?.raise()
            // The other screens keep what they had on top.
            let here = Set(press.windows.compactMap { $0.frame.flatMap { ScreenGeometry.index(of: $0, in: press.displays) } })
            if !here.isEmpty {
                FocusHandoff.putBack(press.before, moving: Set(press.windows.map(\.id)), of: pid, displays: press.displays,
                                     except: here, focusNext: false)
                if let front = press.windows.first,
                   SkyLight.focusWithoutRaise(pid: pid, windowID: front.id, currentWindowID: nil) { front.raise() }
            }
            minimized[pid] = nil
        case .nothing:
            return
        }
        // Long enough for every queued animation to finish.
        let animations = 0.2 + 0.3 * Double(press.windows.count)
        animating[pid] = (press.windows, away, ProcessInfo.processInfo.systemUptime + animations)
        check(press, away: away, after: animations, click: clicks, attempts: 3)
        minimized = minimized.filter { NSRunningApplication(processIdentifier: $0.key) != nil }
    }

    /// A request made mid-animation can be dropped, and a slow app may handle the Dock's click after ours.
    /// So once things have settled, put right whatever is not as asked.
    private func check(_ press: Press, away: Bool, after: TimeInterval, click: Int, attempts: Int) {
        queue.asyncAfter(deadline: .now() + after) {
            guard click == self.clicks else { return }
            let wrong = press.windows.filter { $0.isMinimized != away }
            guard !wrong.isEmpty else { return }
            wrong.forEach { $0.setMinimized(away) }
            if !away { press.windows.first?.raise() }
            if attempts > 1 {
                self.check(press, away: away, after: 0.2 + 0.3 * Double(wrong.count), click: click, attempts: attempts - 1)
            }
        }
    }
}
