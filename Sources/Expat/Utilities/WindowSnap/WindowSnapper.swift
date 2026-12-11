import Cocoa

/// Follows a left-button drag. If it is moving a window and ends in the top zone of a display, the window
/// fills that display's visible frame. State lives on `queue`, because it is all Accessibility work.
final class WindowSnapper {
    private struct Drag {
        let target: HoverWindow
        /// Looked up once the window is seen moving, so clicks and text selection never reach the app.
        var window: AXWindow?
        let start: CGRect
        /// Pointer position inside the window at mouse down.
        let grab: CGPoint
        let displays: [Display]
        var moving = false
        var zone: Display?
        /// The pointer has rested in the zone long enough, so releasing snaps.
        var armed = false
        /// Size to give back, once a snapped window has been dragged away.
        var restoreSize: CGSize?
    }

    private let queue = DispatchQueue(label: "hoverfocus.snap", qos: .userInitiated)
    private let preview = SnapPreview()
    private let settings = WindowSnapSettings.shared
    private var running = false
    private var drag: Drag?
    private var dwell: DispatchWorkItem?
    private var lastCheck: TimeInterval = 0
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
    }

    func stop() {
        EventHub.shared.unsubscribe("snap")
        running = false
        reset()
    }

    func reset() {
        queue.async {
            self.drag = nil
            self.leaveZone()
        }
    }

    private func mouseDown(_ point: CGPoint, _ displays: [Display]) {
        drag = nil
        leaveZone()
        guard AXIsProcessTrusted(), let target = WindowDetector.window(at: point) else { return }
        let frame = target.bounds
        drag = Drag(target: target, start: frame,
                    grab: CGPoint(x: point.x - frame.minX, y: point.y - frame.minY), displays: displays)
    }

    private func dragged(_ point: CGPoint) {
        guard var current = drag else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if !current.moving, now - lastCheck >= 0.016 {
            lastCheck = now
            if !confirmMoving(&current) { return }
            if current.moving, current.armed { showPreview(current) }
        }

        let zone = SnapRules.snapDisplay(at: point, displays: current.displays)
        if zone != current.zone {
            current.zone = zone
            current.armed = false
            leaveZone()
            drag = current
            if zone != nil { enterZone() }
        } else {
            drag = current
        }
    }

    /// Returns false if this drag turned out to be none of our business: a resize, or a window we leave alone.
    private func confirmMoving(_ current: inout Drag) -> Bool {
        guard let frame = WindowDetector.bounds(of: current.target.id) else { return true }
        switch SnapRules.change(from: current.start, to: frame) {
        case .none:
            return true
        case .resized:
            drag = nil
            leaveZone()
            return false
        case .moved:
            guard let window = AXWindow.standard(id: current.target.id, pid: current.target.pid),
                  !window.isFullScreen, window.canMoveAndResize else {
                drag = nil
                leaveZone()
                return false
            }
            current.window = window
            current.moving = true
            if settings.restoreSize, let memory = snapped[window.id], SnapRules.matches(current.start, memory.filled) {
                current.restoreSize = memory.previous.size
                window.setSize(memory.previous.size)
                snapped[window.id] = nil
            }
            return true
        }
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
        // The pointer may have reached the top before the window reported that it moved.
        if !current.moving, !confirmMoving(&current) { return }
        current.armed = true
        drag = current
        // If nothing has moved yet, the next drag event or the release looks again.
        if current.moving { showPreview(current) }
    }

    private func showPreview(_ current: Drag) {
        guard settings.showPreview, let target = current.zone?.visible else { return }
        let from = WindowDetector.bounds(of: current.target.id) ?? target
        DispatchQueue.main.async { self.preview.show(target, from: from) }
    }

    private func leaveZone() {
        dwell?.cancel()
        dwell = nil
        DispatchQueue.main.async { self.preview.hide() }
    }

    private func mouseUp(_ point: CGPoint) {
        defer {
            drag = nil
            leaveZone()
        }
        guard var current = drag else { return }
        if !current.moving, !confirmMoving(&current) { return }
        guard current.moving, let window = current.window else { return }

        if current.armed, let zone = SnapRules.snapDisplay(at: point, displays: current.displays), zone == current.zone {
            let before = window.frame ?? current.start
            // Snapping a window that is already filled must not forget its original size.
            let previous = current.restoreSize.map { CGRect(origin: before.origin, size: $0) }
                ?? snapped[window.id].flatMap { SnapRules.matches(current.start, $0.filled) ? $0.previous : nil }
                ?? current.start
            forgetClosedWindows()
            window.setFrame(zone.visible)
            // Some apps limit their size, so remember what they actually did.
            snapped[window.id] = (previous, window.frame ?? zone.visible)
            Log.debug("snap window \(window.id) to \(zone.visible)")
        } else if let size = current.restoreSize, let frame = window.frame {
            // Leave the window where it was dropped unless the pointer ended up beside it: moving it is a visible jump.
            if point.x < frame.minX + 8 || point.x > frame.minX + size.width - 8 {
                window.setFrame(SnapRules.restored(size: size, dragged: CGRect(origin: frame.origin, size: current.start.size),
                                                   pointer: point, grab: current.grab))
            }
            Log.debug("restored size of window \(window.id)")
        }
    }

    private func forgetClosedWindows() {
        let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        let open = Set(list.compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
        snapped = snapped.filter { open.contains($0.key) }
    }
}
