import Cocoa

/// An event tap that can change or swallow events, on its own thread so a busy settings window never delays
/// input. Needs Accessibility only. Start and stop it from the main thread.
final class EventTap {
    typealias Handler = (CGEventType, CGEvent) -> CGEvent?

    private let mask: CGEventMask
    /// Runs on the tap's thread. Return nil to swallow the event. It must be quick: input waits for it.
    private let handler: Handler
    private var port: CFMachPort?
    private var loop: CFRunLoop?

    init(types: [CGEventType], handler: @escaping Handler) {
        mask = types.reduce(0) { $0 | CGEventMask(1) << $1.rawValue }
        self.handler = handler
    }

    var isRunning: Bool { port != nil }

    /// False if macOS refuses, which means Accessibility access is missing.
    @discardableResult
    func start() -> Bool {
        guard port == nil else { return true }
        let callback: CGEventTapCallBack = { _, type, event, info in
            let tap = Unmanaged<EventTap>.fromOpaque(info!).takeUnretainedValue()
            // macOS switches off a tap that was too slow once; switch it back on. Not if Accessibility access
            // has been taken away: forcing the tap on then can freeze mouse input.
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                Log.debug("event tap was switched off by macOS (\(type == .tapDisabledByTimeout ? "too slow" : "user input"))")
                if AXIsProcessTrusted(), let port = tap.port { CGEvent.tapEnable(tap: port, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            return tap.handler(type, event).map { Unmanaged.passUnretained($0) }
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        self.port = port
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread {
            let source = CFMachPortCreateRunLoopSource(nil, port, 0)
            self.loop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(self.loop, source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "hoverfocus.tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return true
    }

    func stop() {
        guard let port else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        CFMachPortInvalidate(port)
        if let loop { CFRunLoopStop(loop) }
        self.port = nil
        loop = nil
    }
}
