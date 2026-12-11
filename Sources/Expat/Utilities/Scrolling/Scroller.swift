import Cocoa
import CoreVideo

/// Rewrites wheel events: reverses them, and replaces each notch with a short glide of small events.
/// The display link only runs while there is something left to scroll.
final class Scroller {
    /// Marks the events we post, so they are not processed again.
    private static let marker: Int64 = 0x45585041

    private let lock = NSLock()
    // Guarded by `lock`: the tap's thread, the display link and the main thread all come here.
    private var config = ScrollConfig()
    private var glide = ScrollRules.Glide()
    private var flags = CGEventFlags()
    private var origin = CGPoint.zero
    private var originWindow: CGWindowID?
    private var lastFrame: UInt64 = 0
    private var animating = false
    /// When the display link last called, or was last asked to start.
    private var lastTick: TimeInterval = 0

    private lazy var tap = EventTap(types: [.scrollWheel]) { [weak self] _, event in
        guard let self else { return event }
        return self.handle(event)
    }
    private var link: CVDisplayLink?
    private let linkQueue = DispatchQueue(label: "hoverfocus.scroll", qos: .userInteractive)

    func start() {
        guard !tap.isRunning else { return }
        let created = tap.start()
        Log.debug("scroll starting, trusted=\(AXIsProcessTrusted()) tap=\(created)")
        guard created else { return }
        // A click means the user has seen enough.
        EventHub.shared.subscribe("scroll", to: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.cancel() }
    }

    func stop() {
        EventHub.shared.unsubscribe("scroll")
        tap.stop()
        reset()
    }

    /// Forget any glide, and the display link with it: the displays may have changed.
    func reset() {
        cancel()
        linkQueue.async {
            if let link = self.link { CVDisplayLinkStop(link) }
            self.link = nil
            self.lock.lock(); self.animating = false; self.lock.unlock()
        }
    }

    func update(_ new: ScrollConfig) {
        lock.lock(); config = new; lock.unlock()
        cancel()
    }

    private func cancel() {
        lock.lock(); glide.cancel(); lock.unlock()
    }

    // MARK: - Tap thread

    private func handle(_ event: CGEvent) -> CGEvent? {
        guard event.getIntegerValueField(.eventSourceUserData) != Self.marker else { return event }
        lock.lock(); let config = config; lock.unlock()

        if !config.excluded.isEmpty, isExcluded(event.location, config.excluded) { return event }
        let device = ScrollRules.device(isContinuous: event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0,
                                        scrollPhase: event.getIntegerValueField(.scrollWheelEventScrollPhase),
                                        momentumPhase: event.getIntegerValueField(.scrollWheelEventMomentumPhase))
        if device == .trackpad {
            if config.reverseTrackpad { rewrite(event) { ScrollRules.reversed($0, horizontal: true, vertical: true) } }
            return event
        }

        let held = event.flags
        let turn = config.horizontalKey.isHeld(held)
        let change = { (delta: CGVector) in
            ScrollRules.turned(ScrollRules.reversed(delta, horizontal: config.reverseHorizontal, vertical: config.reverseVertical),
                               horizontal: turn)
        }
        guard device == .wheel, config.smooth, !config.rawKey.isHeld(held) else {
            rewrite(event, change)
            return event
        }

        let points = change(CGVector(dx: event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2),
                                     dy: event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)))
        let fast = config.fastKey.isHeld(held)
        let distance = CGVector(dx: ScrollRules.distance(points.dx, step: config.step, speed: config.speed, fast: fast),
                                dy: ScrollRules.distance(points.dy, step: config.step, speed: config.speed, fast: fast))
        guard distance != .zero else { return event }
        let location = event.location
        let window = WindowDetector.window(at: location)?.id
        // Our keys have done their job; passed on, apps would act on them a second time.
        var rest = held
        if turn { rest.remove(config.horizontalKey.flag) }
        if fast { rest.remove(config.fastKey.flag) }

        lock.lock()
        glide.add(distance)
        flags = rest
        origin = location
        originWindow = window
        let now = ProcessInfo.processInfo.systemUptime
        // A link that has gone quiet mid-glide (displays changed or slept) would otherwise swallow every notch.
        let stalled = animating && now - lastTick > 0.5
        let begin = !animating || stalled
        if begin {
            animating = true
            lastFrame = 0
            lastTick = now
        }
        lock.unlock()
        if begin { linkQueue.async { self.startLink(at: location, afresh: stalled) } }
        return nil
    }

    private func isExcluded(_ point: CGPoint, _ excluded: [String]) -> Bool {
        guard let pid = WindowDetector.window(at: point)?.pid,
              let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else { return false }
        return excluded.contains(id)
    }

    /// Changes an event in place, keeping its line, fixed-point and point deltas in step.
    private func rewrite(_ event: CGEvent, _ change: (CGVector) -> CGVector) {
        func vector(_ y: CGEventField, _ x: CGEventField) -> CGVector {
            CGVector(dx: event.getDoubleValueField(x), dy: event.getDoubleValueField(y))
        }
        let lines = vector(.scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2)
        let fixed = vector(.scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2)
        let points = vector(.scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2)
        let new = (change(lines), change(fixed), change(points))
        guard new.0 != lines || new.1 != fixed || new.2 != points else { return }
        // Lines first: setting them makes macOS recalculate the other two.
        event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64(new.0.dy))
        event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: Int64(new.0.dx))
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: new.1.dy)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: new.1.dx)
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: new.2.dy)
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: new.2.dx)
    }

    // MARK: - Animation

    private func startLink(at point: CGPoint, afresh: Bool) {
        if afresh, let old = link {
            CVDisplayLinkStop(old)
            link = nil
        }
        if link == nil {
            CVDisplayLinkCreateWithActiveCGDisplays(&link)
            if let link {
                CVDisplayLinkSetOutputHandler(link) { [weak self] _, _, output, _, _ in
                    self?.frame(at: output.pointee.hostTime)
                    return kCVReturnSuccess
                }
            }
        }
        guard let link else {
            // Nothing to animate with: forget the glide, so the next notch tries again.
            lock.lock(); animating = false; glide.cancel(); lock.unlock()
            return
        }
        // Match the refresh rate of the display being scrolled.
        var display = CGDirectDisplayID()
        var count: UInt32 = 0
        if CGGetDisplaysWithPoint(point, 1, &display, &count) == .success, count > 0 {
            CVDisplayLinkSetCurrentCGDisplay(link, display)
        }
        CVDisplayLinkStart(link)
    }

    private func frame(at hostTime: UInt64) {
        let pointer = CGEvent(source: nil)?.location
        lock.lock()
        // Moving on to another window ends the glide, so it never spills into something else.
        if let pointer, !glide.isFinished, hypot(pointer.x - origin.x, pointer.y - origin.y) > 20 {
            if WindowDetector.window(at: pointer)?.id != originWindow { glide.cancel() }
            origin = pointer
        }
        let elapsed = lastFrame == 0 ? 1.0 / 60 : min(Double(hostTime &- lastFrame) / CVGetHostClockFrequency(), 1.0 / 30)
        lastFrame = hostTime
        lastTick = ProcessInfo.processInfo.systemUptime
        let step = glide.frame(elapsed: elapsed, timeConstant: ScrollRules.timeConstant(duration: config.duration))
        let flags = flags
        let finished = glide.isFinished
        if finished { animating = false }
        lock.unlock()

        if step.x != 0 || step.y != 0 { post(step, flags) }
        if finished {
            linkQueue.async {
                self.lock.lock(); let again = self.animating; self.lock.unlock()
                if !again, let link = self.link { CVDisplayLinkStop(link) }
            }
        }
    }

    private func post(_ step: (x: Int, y: Int), _ flags: CGEventFlags) {
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                  wheel1: Int32(step.y), wheel2: Int32(step.x), wheel3: 0) else { return }
        event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
        event.flags = flags
        event.post(tap: .cgSessionEventTap)
    }
}
