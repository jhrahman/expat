import Cocoa

/// Puts a bar on the chosen displays, keeps it in step with the windows, and acts on clicks.
/// Everything here runs on the main thread, except talking to other apps.
final class TaskbarController {
    private let settings = TaskbarSettings.shared
    private let queue = DispatchQueue(label: "hoverfocus.taskbar", qos: .userInitiated)
    private var running = false
    private var config = TaskbarConfig()
    private var snapshot = WindowSnapshot()
    private var displays: [Display] = []
    private var dockDisplay: Int?
    private var panels: [Int: TaskbarPanel] = [:]
    private var screenObserver: NSObjectProtocol?
    private var icons: [pid_t: NSImage] = [:]
    private var focus = RecentFocus<CGWindowID>()
    private var lastClick: (point: CGPoint, time: TimeInterval)?
    private var hideTimer: DispatchWorkItem?
    /// What was last asked of a window, while it animates and cannot be asked how it is.
    private var asked: [CGWindowID: (minimized: Bool, until: TimeInterval)] = [:]
    /// Frames already shortened, so a window that will not shrink is not nagged.
    private var movedUp: [CGWindowID: CGRect] = [:]

    func start() {
        guard !running else { return }
        running = true
        Log.debug("taskbar starting, trusted=\(AXIsProcessTrusted())")
        config = settings.config
        // Names should appear as promptly as the Dock's do. Applies to this app only.
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 150])
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.screensChanged() }
        subscribeEvents()
        screensChanged()
        WindowTracker.shared.subscribe("taskbar") { [weak self] in self?.windowsChanged($0) }
    }

    func stop() {
        guard running else { return }
        running = false
        WindowTracker.shared.unsubscribe("taskbar")
        EventHub.shared.unsubscribe("taskbar")
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        ReservedSpace.set("taskbar", [])
        panels.values.forEach { $0.orderOut(nil) }
        panels = [:]
        snapshot = WindowSnapshot()
        icons = [:]
        movedUp = [:]
        asked = [:]
        focus = RecentFocus()
    }

    func reset() {
        guard running else { return }
        movedUp = [:]
        screensChanged()
        WindowTracker.shared.refresh()
    }

    func update(_ new: TaskbarConfig) {
        guard running else { return }
        config = new
        movedUp = [:]
        subscribeEvents()
        rebuild()
    }

    private func subscribeEvents() {
        // Pointer movement is only needed to bring a hidden bar back.
        var mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp]
        if config.autoHide { mask.insert(.mouseMoved) }
        EventHub.shared.subscribe("taskbar", to: mask) { [weak self] event in
            guard let self, let point = CGEvent(source: nil)?.location else { return }
            switch event.type {
            case .mouseMoved: self.pointerMoved(point)
            case .leftMouseDown: self.lastClick = (point, ProcessInfo.processInfo.systemUptime)
            // A window may just have been dropped over the bar.
            default: DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.moveWindowsUp() }
            }
        }
    }

    private func screensChanged() {
        displays = ScreenGeometry.displays(includingReserved: true)
        dockDisplay = Self.dockDisplay(displays)
        rebuild()
    }

    /// The display the Dock is on, from where its list of icons is.
    private static func dockDisplay(_ displays: [Display]) -> Int? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var children: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXChildrenAttribute as CFString, &children) == .success,
              let list = (children as? [AXUIElement])?.first else { return nil }
        var position: CFTypeRef?, size: CFTypeRef?
        AXUIElementCopyAttributeValue(list, kAXPositionAttribute as CFString, &position)
        AXUIElementCopyAttributeValue(list, kAXSizeAttribute as CFString, &size)
        var origin = CGPoint.zero, extent = CGSize.zero
        guard let position, let size, AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
        return ScreenGeometry.index(of: CGRect(origin: origin, size: extent), in: displays)
    }

    private func windowsChanged(_ new: WindowSnapshot) {
        guard running else { return }
        snapshot = new
        let now = ProcessInfo.processInfo.systemUptime
        if let focused = new.focused { focus.focused(focused, at: now, lastClick: lastClick?.time ?? 0) }
        asked = asked.filter { $0.value.until > now }
        rebuild()
        moveWindowsUp()
    }

    private var shownWindows: [TrackedWindow] {
        snapshot.windows.filter { window in !(window.bundleID.map(config.excluded.contains) ?? false) }
    }

    private func rebuild() {
        guard running else { return }
        let wanted = TaskbarRules.barDisplays(count: displays.count, dockDisplay: dockDisplay, screens: config.screens)
        for (index, panel) in panels where !wanted.contains(index) {
            panel.orderOut(nil)
            panels[index] = nil
        }
        let windows = shownWindows
        var strips: [CGRect] = []
        for index in wanted {
            let panel = panels[index] ?? makePanel(index)
            panels[index] = panel
            let visible = displays[index].visible
            let items = windows.filter { ScreenGeometry.index(of: $0.frame, in: displays) == index }.map(item)
            // A floating bar with nothing to show would be an empty blob, so it goes away.
            guard config.shape == .full || !items.isEmpty else {
                panel.orderOut(nil)
                continue
            }
            let needed = TaskbarRules.contentWidth(available: visible.width - TaskbarRules.floatGap * 2,
                                                   count: items.count, style: config.style)
            panel.place(TaskbarRules.barFrame(visible: visible, shape: config.shape, position: config.position, contentWidth: needed))
            panel.style(config)
            panel.bar.magnify = config.magnify
            panel.bar.update(items, style: config.style, position: config.shape == .full ? config.position : .left,
                             overClear: config.background == .clear)
            let strip = TaskbarRules.strip(visible: visible, shape: config.shape)
            if !config.autoHide {
                strips.append(strip)
                panel.appear()
            } else if panel.isVisible && !contains(strip, NSEvent.mouseLocation) {
                // A hiding bar stays only while the pointer is on it.
                panel.leave()
            }
        }
        ReservedSpace.set("taskbar", strips)
    }

    private func makePanel(_ index: Int) -> TaskbarPanel {
        let panel = TaskbarPanel()
        panel.bar.onClick = { [weak self] in self?.click($0) }
        panel.bar.onClose = { id in WindowTracker.shared.window(id) { $0.close() } }
        panel.bar.menuFor = { [weak self] in self?.menu(for: $0) }
        panel.onLeave = { [weak self] in self?.pointerLeft(index) }
        return panel
    }

    private func item(_ window: TrackedWindow) -> BarItem {
        if icons[window.pid] == nil { icons[window.pid] = NSRunningApplication(processIdentifier: window.pid)?.icon.map(DockIcon.make) }
        return BarItem(id: window.id, appName: window.appName, title: window.title, icon: icons[window.pid],
                       focused: window.id == snapshot.focused && !window.isMinimized && !window.isAppHidden,
                       minimized: window.isMinimized, hidden: window.isAppHidden)
    }

    // MARK: - Hiding

    private func contains(_ frame: CGRect, _ appKitPoint: NSPoint) -> Bool {
        ScreenGeometry.flipped(frame, primaryHeight: ScreenGeometry.primaryHeight).insetBy(dx: 0, dy: -2).contains(appKitPoint)
    }

    private func pointerMoved(_ point: CGPoint) {
        for (index, panel) in panels where index < displays.count {
            let screen = displays[index].frame
            let atEdge = point.x >= screen.minX && point.x < screen.maxX && point.y >= screen.maxY - 2 && point.y <= screen.maxY + 1
            if atEdge, !panel.isVisible || panel.isLeaving, !panel.bar.items.isEmpty || config.shape == .full {
                hideTimer?.cancel()
                panel.appear()
            } else if panel.isVisible, point.y < TaskbarRules.strip(visible: displays[index].visible, shape: config.shape).minY - 12
                        || point.x < screen.minX || point.x >= screen.maxX {
                // The pointer slipped away without ever entering the bar.
                panel.leave()
            }
        }
    }

    private func pointerLeft(_ index: Int) {
        guard config.autoHide else { return }
        hideTimer?.cancel()
        let item = DispatchWorkItem { [weak self] in
            // Anywhere in the bar's strip counts, including the gap under a floating bar: like the Dock, it
            // stays while the pointer rests on the screen edge.
            guard let self, self.config.autoHide, let panel = self.panels[index], index < self.displays.count,
                  !self.contains(TaskbarRules.strip(visible: self.displays[index].visible, shape: self.config.shape),
                                 NSEvent.mouseLocation) else { return }
            panel.leave()
        }
        hideTimer = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    // MARK: - Acting

    private func click(_ id: CGWindowID) {
        guard let window = snapshot.windows.first(where: { $0.id == id }) else { return }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let cached = snapshot.focused
        // Whether the window is in use is asked now: what the bar remembers can be stale, because apps
        // answer late or not at all while they animate, and Electron apps are slow to report focus.
        queue.async {
            let active = front == window.pid || AXWindow.isActive(pid: window.pid)
            let reported = active ? AXWindow.focusedID(pid: window.pid) : nil
            let topmost = WindowDetector.orderedWindows().first { $0.pid == window.pid }?.id
            let inUse = active && (reported == id || (reported == nil && topmost == id))
            Log.debug("taskbar click \(id): front=\(front ?? 0) active=\(active) reported=\(reported ?? 0) topmost=\(topmost ?? 0) cached=\(cached ?? 0)")
            DispatchQueue.main.async { self.act(on: window, inUse: inUse, current: reported) }
        }
    }

    private func act(on window: TrackedWindow, inUse: Bool, current: CGWindowID?) {
        guard running else { return }
        let id = window.id
        let now = ProcessInfo.processInfo.systemUptime
        let busy = asked[id].flatMap { $0.until > now ? $0.minimized : nil }
        let minimized = busy ?? window.isMinimized
        let focused = busy == nil && (inUse || stillCounts(window))
        let action = TaskbarRules.click(isMinimized: minimized, isAppHidden: window.isAppHidden, isFocused: focused)
        Log.debug("taskbar \(action) window \(id) of pid \(window.pid)")
        let app = NSRunningApplication(processIdentifier: window.pid)
        switch action {
        case .minimize:
            asked[id] = (true, now + 0.5)
            minimize(id, of: window.pid)
        case .restore, .show, .focus:
            if action == .show { app?.unhide() }
            if action == .restore { asked[id] = (false, now + 0.5) }
            WindowTracker.shared.window(id) { [queue] ax in
                queue.async { Self.focus(ax, pid: window.pid, current: current) }
            }
        }
        // A request made while an animation runs can be dropped, so look once more.
        if action == .minimize || action == .restore {
            let away = action == .minimize
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, self.asked[id]?.minimized == away || self.asked[id] == nil,
                      (self.lastClick?.time ?? 0) < now else { return }
                WindowTracker.shared.window(id) { ax in
                    if ax.isMinimized != away { ax.setMinimized(away) }
                }
            }
        }
    }

    private func minimize(_ id: CGWindowID, of pid: pid_t) {
        WindowTracker.shared.window(id) { [queue] ax in
            queue.async {
                FocusHandoff.beforeMinimizing([id], of: pid)
                ax.setMinimized(true)
            }
        }
    }

    /// Gives one window focus and brings it, and only it, to the front.
    private static func focus(_ window: AXWindow, pid: pid_t, current: CGWindowID?) {
        if window.isMinimized { window.setMinimized(false) }
        if !SkyLight.focusWithoutRaise(pid: pid, windowID: window.id, currentWindowID: current) {
            NSRunningApplication(processIdentifier: pid)?.activate(options: [])
        }
        window.raise()
    }

    /// The window lost focus a moment ago, with nothing to show the user meant it to.
    private func stillCounts(_ window: TrackedWindow) -> Bool {
        guard let left = focus.left, left.id == window.id, !window.isMinimized else { return false }
        let clickedElsewhere = lastClick.map {
            $0.time >= left.at - 0.5 && WindowDetector.window(at: $0.point)?.id != window.id
        } ?? false
        let onScreen = WindowDetector.orderedWindows()
        let uncovered = onScreen.firstIndex { $0.id == window.id }.map { index in
            !onScreen.prefix(index).contains { $0.pid != ProcessInfo.processInfo.processIdentifier
                && $0.bounds.insetBy(dx: 1, dy: 1).intersects(onScreen[index].bounds) }
        } ?? false
        return RecentFocusRules.stillActive(leftAgo: ProcessInfo.processInfo.systemUptime - left.at,
                                            lastKeyAgo: CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown),
                                            clickedElsewhere: clickedElsewhere, uncovered: uncovered)
    }

    private func menu(for id: CGWindowID) -> NSMenu? {
        guard let window = snapshot.windows.first(where: { $0.id == id }) else { return nil }
        let menu = NSMenu()
        func add(_ title: String, _ action: @escaping () -> Void) {
            let item = NSMenuItem(title: title, action: #selector(MenuAction.run), keyEquivalent: "")
            let target = MenuAction(action)
            item.target = target
            item.representedObject = target
            menu.addItem(item)
        }
        add(window.isMinimized ? "Restore" : "Minimize") { [weak self] in
            if window.isMinimized {
                WindowTracker.shared.window(id) { $0.setMinimized(false) }
            } else {
                self?.minimize(id, of: window.pid)
            }
        }
        add("Close window") { WindowTracker.shared.window(id) { $0.close() } }
        menu.addItem(.separator())
        add("Quit \(window.appName)") { NSRunningApplication(processIdentifier: window.pid)?.terminate() }
        return menu
    }

    // MARK: - Keeping clear of the bar

    private func moveWindowsUp() {
        // Never while the button is down: that window may still be moving.
        guard running, config.moveWindows, !config.autoHide, NSEvent.pressedMouseButtons == 0 else { return }
        for window in shownWindows where !window.isMinimized && !window.isAppHidden {
            #if DEV
            // Test builds must never resize the windows of whoever is running the tests.
            guard window.bundleID?.hasPrefix("com.hoverfocus.probe") == true else { continue }
            #endif
            guard let index = ScreenGeometry.index(of: window.frame, in: displays), panels[index] != nil else { continue }
            let bar = TaskbarRules.strip(visible: displays[index].visible, shape: config.shape)
            guard TaskbarRules.movedUp(window.frame, bar: bar) != nil else {
                // Clear of the bar now, so the next time it reaches under counts afresh.
                movedUp[window.id] = nil
                continue
            }
            guard movedUp[window.id] != window.frame else { continue }
            movedUp[window.id] = window.frame
            WindowTracker.shared.window(window.id) { ax in
                // Ask again: the snapshot may be a moment old.
                guard ax.isStandard, !ax.isFullScreen, ax.canMoveAndResize, let now = ax.frame,
                      let target = TaskbarRules.movedUp(now, bar: bar) else { return }
                ax.setSize(target.size)
            }
        }
    }
}

/// A menu item's action as a closure.
private final class MenuAction: NSObject {
    private let body: () -> Void
    init(_ body: @escaping () -> Void) { self.body = body }
    @objc func run() { body() }
}
