import Carbon
import Cocoa

/// Follows a left-button drag. If it is moving a window and ends in a zone of a display (the top edge, a side
/// edge or a corner), the window takes that layout. Also moves windows with the arrow shortcuts and fills
/// them from the green button. State lives on `queue`, because it is all Accessibility work.
final class WindowSnapper {
    private struct Zone: Equatable {
        let display: Display
        let layout: SnapLayout
    }

    private struct Drag {
        let target: HoverWindow
        /// Looked up once the window is seen moving, so clicks and text selection never reach the app.
        var window: AXWindow?
        let start: CGRect
        /// Pointer position inside the window at mouse down.
        let grab: CGPoint
        let displays: [Display]
        var moving = false
        /// Taken for a move although the window had not moved, because it cannot go up. Checked again as
        /// the drag goes on.
        var pinned = false
        var zone: Zone?
        /// The pointer has rested in the zone long enough, so releasing snaps.
        var armed = false
        /// Size to give back, once a snapped window has been dragged away.
        var restoreSize: CGSize?
    }

    private let queue = DispatchQueue(label: "hoverfocus.snap", qos: .userInitiated)
    private let preview = SnapPreview()
    private let glow = SnapGlow()
    private let greenButton = GreenButton()
    private let settings = WindowSnapSettings.shared
    private var running = false
    private var drag: Drag?
    private var dwell: DispatchWorkItem?
    private var lastCheck: TimeInterval = 0
    /// Where the pointer was at the last mouse event of the drag.
    private var pointer = CGPoint.zero
    private var observer: Any?
    /// Frames of the windows we have filled. Memory only.
    private var snapped: [CGWindowID: (previous: CGRect, filled: CGRect)] = [:]

    func start() {
        guard !running else { return }
        running = true
        Log.debug("snap starting, trusted=\(AXIsProcessTrusted())")
        EventHub.shared.subscribe("snap", to: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            guard let self, let point = CGEvent(source: nil)?.location else { return }
            switch event.type {
            case .leftMouseDown:
                let displays = ScreenGeometry.displays()
                self.queue.async { self.mouseDown(point, displays) }
            case .leftMouseDragged: self.queue.async { self.dragged(point) }
            default: self.queue.async { self.mouseUp(point) }
            }
        }
        greenButton.toggle = { [weak self] id, pid in self?.queue.async { self?.toggleFill(id, pid: pid) } }
        refreshOptions()
        // The shortcuts and the green button follow their settings at once, with no restart.
        observer = settings.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            DispatchQueue.main.async { self?.refreshOptions() }
        }
    }

    func stop() {
        EventHub.shared.unsubscribe("snap")
        HotKeys.shared.unregister("snap")
        greenButton.stop()
        observer = nil
        running = false
        reset()
    }

    func reset() {
        queue.async {
            self.drag = nil
            self.leaveZone()
        }
    }

    /// Registers the shortcuts and runs the green button tap, as far as the settings ask for them. Main thread.
    private func refreshOptions() {
        guard running else { return }
        if settings.shortcuts {
            let mask = settings.modifiers == .controlOption ? HotKeys.control | HotKeys.option
                : settings.modifiers == .controlCommand ? HotKeys.control | HotKeys.command : HotKeys.option | HotKeys.command
            func key(_ code: Int, _ arrow: SnapLayout.Arrow, shift: Bool) -> (keyCode: Int, modifiers: UInt32, handler: () -> Void) {
                (code, shift ? mask | HotKeys.shift : mask, { [weak self] in self?.shortcut(arrow, toNextDisplay: shift) })
            }
            let arrows: [(Int, SnapLayout.Arrow)] = [(kVK_LeftArrow, .left), (kVK_RightArrow, .right), (kVK_UpArrow, .up), (kVK_DownArrow, .down)]
            let refused = HotKeys.shared.register("snap", arrows.map { key($0.0, $0.1, shift: false) }
                                    + arrows.filter { $0.1 == .left || $0.1 == .right }.map { key($0.0, $0.1, shift: true) })
            if settings.shortcutsTaken != (refused > 0) { settings.shortcutsTaken = refused > 0 }
        } else {
            HotKeys.shared.unregister("snap")
            if settings.shortcutsTaken { settings.shortcutsTaken = false }
        }
        if settings.greenButton {
            if !greenButton.isRunning, AXIsProcessTrusted() { greenButton.start() }
        } else {
            greenButton.stop()
        }
    }

    // MARK: - Dragging

    private func mouseDown(_ point: CGPoint, _ displays: [Display]) {
        pointer = point
        drag = nil
        leaveZone()
        guard AXIsProcessTrusted(), let target = WindowDetector.window(at: point, clickThroughOutlines: true) else { return }
        let frame = target.bounds
        drag = Drag(target: target, start: frame,
                    grab: CGPoint(x: point.x - frame.minX, y: point.y - frame.minY), displays: displays)
    }

    private func zone(at point: CGPoint, _ displays: [Display]) -> Zone? {
        if settings.edges {
            return SnapLayout.zone(at: point, displays: displays).map { Zone(display: $0.display, layout: $0.layout) }
        }
        return SnapRules.snapDisplay(at: point, displays: displays).map { Zone(display: $0, layout: .fill) }
    }

    private func dragged(_ point: CGPoint) {
        pointer = point
        guard var current = drag else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if !current.moving || current.pinned, now - lastCheck >= 0.016 {
            lastCheck = now
            let wasSettled = current.moving && !current.pinned
            if !confirmMoving(&current) { return }
            if current.moving, !wasSettled { showFeedback(current) }
        }
        if stray(current) { hideFeedback() }

        let zone = zone(at: point, current.displays)
        guard zone != current.zone else {
            drag = current
            return
        }
        let wasArmed = current.armed
        current.zone = zone
        dwell?.cancel()
        dwell = nil
        if zone == nil {
            current.armed = false
            drag = current
            leaveZone()
        } else if wasArmed, current.moving {
            // Already snapping: the outline moves to the new zone at once, with no new wait.
            current.armed = true
            drag = current
            showFeedback(current)
        } else {
            current.armed = false
            drag = current
            showFeedback(current)
            enterZone()
        }
    }

    /// Returns false if this drag turned out to be none of our business: a resize, or a window we leave alone.
    private func confirmMoving(_ current: inout Drag) -> Bool {
        guard let frame = WindowDetector.bounds(of: current.target.id) else { return true }
        let change = SnapRules.change(from: current.start, to: frame)
        if current.moving {
            checkPinned(&current, frame)
            return true
        }
        if change == .resized {
            drag = nil
            leaveZone()
            return false
        }
        // A window that sits against the top of its display cannot follow the pointer up, so it never reports a
        // move. A drag that began in its title bar and has gone a little way up is still a drag of it. One that
        // goes elsewhere is not taken yet: the window may still start to move.
        let pinned = change == .none && SnapRules.pinnedDrag(start: current.start, grab: current.grab, pointer: pointer,
                                                            displays: current.displays) == .drag
        guard change == .moved || pinned else { return true }
        guard let window = AXWindow.standard(id: current.target.id, pid: current.target.pid),
              !window.isFullScreen, window.canMoveAndResize else {
            drag = nil
            leaveZone()
            return false
        }
        current.window = window
        current.moving = true
        current.pinned = pinned
        // Nothing is done to a window taken on trust until it is seen to move.
        if !pinned { giveBackSize(&current) }
        return true
    }

    private func giveBackSize(_ current: inout Drag) {
        guard settings.restoreSize, let window = current.window, let memory = snapped[window.id],
              SnapRules.matches(current.start, memory.filled) else { return }
        current.restoreSize = memory.previous.size
        window.setSize(memory.previous.size)
        snapped[window.id] = nil
    }

    /// A drag taken on trust is settled once the window moves, which some apps report a little late.
    private func checkPinned(_ current: inout Drag, _ frame: CGRect) {
        guard current.pinned, abs(frame.minX - current.start.minX) > 1 || abs(frame.minY - current.start.minY) > 1 else { return }
        current.pinned = false
        giveBackSize(&current)
    }

    /// The window has stayed put while the pointer left the one direction it could not follow, so this is
    /// something inside it, such as a browser tab being pulled out. It gets no outline and no snap.
    private func stray(_ current: Drag) -> Bool {
        current.pinned && SnapRules.pinnedDrag(start: current.start, grab: current.grab, pointer: pointer,
                                               displays: current.displays) == .notOurs
    }

    private func enterZone() {
        let item = DispatchWorkItem { [weak self] in self?.arm() }
        dwell = item
        if settings.dwell == .instant {
            item.perform()
        } else {
            queue.asyncAfter(deadline: .now() + settings.dwell.seconds, execute: item)
        }
    }

    private func arm() {
        guard var current = drag, current.zone != nil else { return }
        // The pointer may have reached the edge before the window reported that it moved.
        if !current.moving || current.pinned, !confirmMoving(&current) { return }
        current.armed = true
        drag = current
        // If nothing has moved yet, the next drag event or the release looks again.
        if current.moving { showFeedback(current) }
    }

    /// The glow says a snap is near; once the pointer has rested, the outline says where the window will land.
    private func showFeedback(_ current: Drag) {
        guard settings.showPreview, current.moving, !stray(current), let zone = current.zone else { return }
        let target = zone.layout.frame(in: zone.display.visible)
        let from = WindowDetector.bounds(of: current.target.id) ?? target
        DispatchQueue.main.async {
            if current.armed {
                self.glow.hide()
                self.preview.show(target, from: from)
            } else {
                self.glow.show(zone.layout, on: zone.display)
            }
        }
    }

    private func leaveZone() {
        dwell?.cancel()
        dwell = nil
        hideFeedback()
    }

    private func hideFeedback() {
        DispatchQueue.main.async {
            self.preview.hide()
            self.glow.hide()
        }
    }

    private func mouseUp(_ point: CGPoint) {
        pointer = point
        defer {
            drag = nil
            leaveZone()
        }
        guard var current = drag else { return }
        if !current.moving || current.pinned, !confirmMoving(&current) { return }
        guard current.moving, let window = current.window else { return }

        if current.armed, !stray(current), let zone = zone(at: point, current.displays), zone == current.zone {
            let before = window.frame ?? current.start
            // Snapping a window that is already filled must not forget its original size.
            let previous = current.restoreSize.map { CGRect(origin: before.origin, size: $0) }
                ?? snapped[window.id].flatMap { SnapRules.matches(current.start, $0.filled) ? $0.previous : nil }
                ?? current.start
            forgetClosedWindows()
            let target = zone.layout.frame(in: zone.display.visible)
            window.setFrame(target)
            // Some apps limit their size, so remember what they actually did.
            snapped[window.id] = (previous, window.frame ?? target)
            Log.debug("snap window \(window.id) to \(zone.layout) \(target)")
        } else if let size = current.restoreSize, let frame = window.frame {
            // Leave the window where it was dropped unless the pointer ended up beside it: moving it is a visible jump.
            if point.x < frame.minX + 8 || point.x > frame.minX + size.width - 8 {
                window.setFrame(SnapRules.restored(size: size, dragged: CGRect(origin: frame.origin, size: current.start.size),
                                                   pointer: point, grab: current.grab))
            }
            Log.debug("restored size of window \(window.id)")
        }
    }

    // MARK: - Shortcuts and the green button

    /// The window that has focus right now, asked of the system at this moment: a remembered one goes stale.
    private func focusedWindow() -> (window: AXWindow, pid: pid_t)? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.3)
        var app: CFTypeRef?
        var pid: pid_t = 0
        if AXUIElementCopyAttributeValue(system, kAXFocusedApplicationAttribute as CFString, &app) == .success, let app {
            AXUIElementGetPid(app as! AXUIElement, &pid)
        }
        if pid == 0 { pid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0 }
        guard pid != 0, pid != ProcessInfo.processInfo.processIdentifier,
              let id = AXWindow.focusedID(pid: pid), let window = AXWindow.standard(id: id, pid: pid),
              !window.isFullScreen, window.canMoveAndResize else { return nil }
        return (window, pid)
    }

    /// An arrow shortcut. `toNextDisplay` is the shifted one: the window goes to the next display, layout kept.
    private func shortcut(_ arrow: SnapLayout.Arrow, toNextDisplay: Bool) {
        Log.debug("snap shortcut \(arrow) shift=\(toNextDisplay)")
        let displays = ScreenGeometry.displays()
        queue.async {
            guard AXIsProcessTrusted(), self.drag == nil else { return Log.debug("snap shortcut: not trusted, or a drag is going on") }
            guard let (window, pid) = self.focusedWindow() else { return Log.debug("snap shortcut: no window to move") }
            guard let frame = window.frame, let index = ScreenGeometry.index(of: frame, in: displays) else { return Log.debug("snap shortcut: window has no frame") }
            Log.debug("snap shortcut: window \(window.id) of pid \(pid) at \(frame)")
            let display = displays[index]
            let layout = SnapLayout.current(frame, in: display.visible)
            let memory = self.snapped[window.id].flatMap { SnapRules.matches(frame, $0.filled) ? $0 : nil }

            var target: CGRect?
            if toNextDisplay {
                guard let other = SnapLayout.neighbour(of: index, toward: arrow, in: displays) else { return }
                target = layout.map { $0.frame(in: displays[other].visible) }
                    ?? SnapLayout.relocated(frame, from: display.visible, to: displays[other].visible)
            } else {
                switch SnapLayout.next(from: layout, arrow, hasNeighbour: { SnapLayout.neighbour(of: index, toward: $0, in: displays) != nil }) {
                case .apply(let next): target = next.frame(in: display.visible)
                case .neighbour(let direction, let next):
                    target = SnapLayout.neighbour(of: index, toward: direction, in: displays).map { next.frame(in: displays[$0].visible) }
                case .restore:
                    guard let memory else { return }
                    self.snapped[window.id] = nil
                    self.finish(window, to: memory.previous, from: frame)
                    return
                case .minimize:
                    FocusHandoff.beforeMinimizing([window.id], of: pid)
                    window.setMinimized(true)
                    return
                case .stay: return
                }
            }
            guard let target, !SnapRules.matches(frame, target, tolerance: 1) else { return }
            self.forgetClosedWindows()
            self.snapped[window.id] = (memory?.previous ?? frame, target)
            self.finish(window, to: target, from: frame)
            if let actual = window.frame { self.snapped[window.id]?.filled = actual }
        }
    }

    /// Moves the window, then lets the outline flash where it went, so the change is easy to spot across displays.
    private func finish(_ window: AXWindow, to target: CGRect, from old: CGRect) {
        window.setFrame(target)
        guard settings.showPreview else { return }
        let landed = window.frame ?? target
        DispatchQueue.main.async { self.preview.flash(landed, from: old) }
    }

    /// The green button: fill the display, or give the old frame back if the window was filled already.
    private func toggleFill(_ id: CGWindowID, pid: pid_t) {
        guard AXIsProcessTrusted() else { return Log.debug("green button: not trusted") }
        guard let window = AXWindow.standard(id: id, pid: pid) else { return Log.debug("green button: window \(id) is not an ordinary window") }
        guard !window.isFullScreen else { return Log.debug("green button: window \(id) is full screen") }
        guard window.canMoveAndResize else { return Log.debug("green button: window \(id) cannot be moved or resized") }
        guard let frame = window.frame else { return Log.debug("green button: window \(id) has no frame") }
        Log.debug("green button: filling window \(id), now \(frame)")
        // Main-thread screen state, asked from this queue.
        var displays: [Display] = []
        DispatchQueue.main.sync { displays = ScreenGeometry.displays() }
        guard let index = ScreenGeometry.index(of: frame, in: displays) else { return }
        let fill = SnapLayout.fill.frame(in: displays[index].visible)
        Log.debug("green button: display \(index) visible \(displays[index].visible), fill \(fill)")
        if SnapRules.matches(frame, fill, tolerance: 6), let memory = snapped[id] {
            snapped[id] = nil
            finish(window, to: memory.previous, from: frame)
        } else {
            let previous = snapped[id].flatMap { SnapRules.matches(frame, $0.filled) ? $0.previous : nil } ?? frame
            forgetClosedWindows()
            finish(window, to: fill, from: frame)
            Log.debug("green button: window now \(String(describing: window.frame)), full screen \(window.isFullScreen)")
            snapped[id] = (previous, window.frame ?? fill)
        }
    }

    private func forgetClosedWindows() {
        let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        let open = Set(list.compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
        snapped = snapped.filter { open.contains($0.key) }
    }
}
