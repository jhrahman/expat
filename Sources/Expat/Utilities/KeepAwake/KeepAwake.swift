import Cocoa
import IOKit.ps
import IOKit.pwr_mgt

/// Holds the power assertions that keep the Mac awake, and lets go of them. Event driven: it looks again
/// when an app opens or closes, the power source or displays change, or the time is up. Main thread.
final class KeepAwake: ObservableObject {
    static let shared = KeepAwake()

    @Published private(set) var status = "Off"
    @Published private(set) var awake = false
    @Published private(set) var lidProblem: String?

    private let settings: KeepAwakeSettings
    let lid = LidGuard()
    /// What the Mac is doing; replaced in tests.
    var situation: (([String]) -> KeepAwakeRules.Situation)?
    private var running = false
    private var systemAssertion = IOPMAssertionID(0)
    private var displayAssertion = IOPMAssertionID(0)
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var powerSource: CFRunLoopSource?

    init(settings: KeepAwakeSettings = .shared) {
        self.settings = settings
    }

    func start() {
        if !running {
            running = true
            observe()
        }
        evaluate()
    }

    func stop() {
        guard running else { return }
        running = false
        observers.forEach {
            NSWorkspace.shared.notificationCenter.removeObserver($0)
            NotificationCenter.default.removeObserver($0)
        }
        observers = []
        if let powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .commonModes) }
        powerSource = nil
        timer?.invalidate()
        timer = nil
        // Switched off, the next session starts afresh. Quitting Expat does not come through here.
        settings.until = nil
        hold(false)
        status = "Off"
    }

    private func observe() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.evaluate() })
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.evaluate() })
        let context = Unmanaged.passUnretained(self).toOpaque()
        powerSource = IOPSNotificationCreateRunLoopSource({ context in
            Unmanaged<KeepAwake>.fromOpaque(context!).takeUnretainedValue().evaluate()
        }, context)?.takeRetainedValue()
        if let powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .commonModes) }
    }

    func evaluate() {
        guard running else { return }
        let config = settings.config
        var remaining: TimeInterval?
        if config.choices.mode == .timer {
            let until = settings.until ?? Date().addingTimeInterval(Double(config.minutes * 60))
            settings.until = until
            remaining = until.timeIntervalSinceNow
        }
        let now = (situation ?? Self.current)(config.apps)
        switch KeepAwakeRules.verdict(config.choices, now, remaining: remaining) {
        case .awake(let text):
            status = text
            hold(true)
        case .waiting(let text):
            status = text
            hold(false)
        case .expired:
            settings.until = nil
            hold(false)
            status = "Off"
            settings.power.isOn = false
            return
        }
        schedule(remaining)
    }

    /// Once a minute while a time is counting down, so what is shown stays right.
    private func schedule(_ remaining: TimeInterval?) {
        timer?.invalidate()
        timer = nil
        guard let remaining else { return }
        let next = Timer(timeInterval: max(1, min(remaining, 60)), repeats: false) { [weak self] _ in self?.evaluate() }
        next.tolerance = 1
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    private func hold(_ on: Bool) {
        let config = settings.config
        awake = on
        assert(&systemAssertion, on, "PreventUserIdleSystemSleep")
        assert(&displayAssertion, on && config.keepDisplay, "PreventUserIdleDisplaySleep")
        if on && config.lidClosed {
            lid.engage { [weak self] granted in
                guard let self else { return }
                self.lidProblem = granted ? nil : "Without an administrator the Mac still sleeps when the lid is closed."
                if !granted { self.settings.config.lidClosed = false }
                // Switched off while the password was being asked for.
                if !self.awake { self.lid.release() }
            }
        } else {
            lid.release()
        }
    }

    private func assert(_ id: inout IOPMAssertionID, _ on: Bool, _ type: String) {
        if on && id == 0 {
            IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                        "Expat keeps awake" as CFString, &id)
        } else if !on && id != 0 {
            IOPMAssertionRelease(id)
            id = 0
        }
    }

    static func current(apps: [String]) -> KeepAwakeRules.Situation {
        var now = KeepAwakeRules.Situation()
        now.apps = apps.compactMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first?.localizedName }
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        now.onPower = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == kIOPSACPowerValue
        for source in IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef] {
            let found = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any]
            if let level = found?[kIOPSCurrentCapacityKey] as? Int, let full = found?[kIOPSMaxCapacityKey] as? Int, full > 0 {
                now.battery = Double(level) / Double(full)
            }
        }
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &count)
        now.externalDisplay = ids.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
        return now
    }
}
