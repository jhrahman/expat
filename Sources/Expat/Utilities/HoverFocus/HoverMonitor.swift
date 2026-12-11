import Cocoa

/// Watches the mouse and focuses the window it rests on after the configured delay.
/// Event-driven: no work happens while the mouse is idle.
final class HoverMonitor {
    private let settings = HoverFocusSettings.shared
    private var running = false
    private var hoveredID: CGWindowID?
    private var pending: DispatchWorkItem?
    private var trailing: DispatchWorkItem?
    private var lastEval: TimeInterval = 0
    /// Where the pointer was when the delay last started.
    private var restPoint = CGPoint.zero
    private let minInterval: TimeInterval = 0.03

    func start() {
        guard !running else { return }
        running = true
        Log.debug("monitor starting, trusted=\(AXIsProcessTrusted())")
        EventHub.shared.subscribe("hover", to: [.mouseMoved, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            if event.type == .mouseMoved {
                self?.mouseMoved()
            } else {
                WindowFocuser.noteClick(on: CGEvent(source: nil).flatMap { WindowDetector.window(at: $0.location) })
            }
        }
    }

    func stop() {
        EventHub.shared.unsubscribe("hover")
        running = false
        reset()
    }

    /// Forget the current hover (after sleep/wake, display changes, or being toggled).
    func reset() {
        hoveredID = nil
        pending?.cancel(); pending = nil
        trailing?.cancel(); trailing = nil
    }

    private func mouseMoved() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastEval >= minInterval else {
            // Throttled: make sure the final resting position still gets evaluated.
            if trailing == nil {
                let item = DispatchWorkItem { [weak self] in self?.trailing = nil; self?.evaluate() }
                trailing = item
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: item)
            }
            return
        }
        evaluate()
    }

    private func evaluate() {
        lastEval = ProcessInfo.processInfo.systemUptime
        guard settings.power.isOn, AXIsProcessTrusted(), NSEvent.pressedMouseButtons == 0,
              let loc = CGEvent(source: nil)?.location else {
            hoveredID = nil
            pending?.cancel(); pending = nil
            WindowFocuser.cancelPending()
            return
        }

        guard let target = WindowDetector.window(at: loc) else {
            #if DEV
            Log.debug("no window at \(loc)")
            #endif
            hoveredID = nil
            pending?.cancel(); pending = nil
            WindowFocuser.cancelPending()
            return
        }
        guard target.id != hoveredID else {
            // Still in the same window. If asked to wait for a resting pointer, real movement restarts the delay.
            if settings.waitForRest, pending != nil, hypot(loc.x - restPoint.x, loc.y - restPoint.y) > 3 {
                pending?.cancel()
                schedule(target, at: loc)
            }
            return
        }
        Log.debug("hover \(target.id) pid \(target.pid) at \(loc)")
        hoveredID = target.id
        pending?.cancel(); pending = nil
        WindowFocuser.cancelPending()

        if settings.delay == .instant {
            WindowFocuser.focus(target)
        } else {
            schedule(target, at: loc)
        }
    }

    private func schedule(_ target: HoverWindow, at point: CGPoint) {
        restPoint = point
        let item = DispatchWorkItem { [weak self] in
            self?.pending = nil
            WindowFocuser.focus(target)
        }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + settings.delay.seconds, execute: item)
    }
}
