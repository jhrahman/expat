import Cocoa
import CoreAudio

/// Volume and mute for a monitor's speakers that neither macOS nor the monitor's own channel can set: the
/// sound is passed through Expat on its way there. It needs "System Audio Recording", and only runs while
/// sound goes to such a monitor and the level is below full.
protocol MonitorSound: AnyObject {
    /// Sound goes out through a display that has no volume of its own.
    var applies: Bool { get }
    var level: Double { get }
    var muted: Bool { get }
    func set(level: Double)
    func toggleMute()
    func stop()
}

final class SoftwareSound: ObservableObject, MonitorSound {
    static let shared = SoftwareSound()

    @Published private(set) var level: Double
    @Published private(set) var muted: Bool
    private let defaults: UserDefaults
    private var tap: AnyObject?
    private var tapKey = ""
    private let builder = DispatchQueue(label: "expat.monitorsound")
    private var listening = false
    private var observer: NSObjectProtocol?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: ["displays.soundLevel": 1.0])
        level = defaults.double(forKey: "displays.soundLevel")
        muted = defaults.bool(forKey: "displays.soundMuted")
    }

    var applies: Bool {
        guard #available(macOS 14.2, *) else { return false }
        return AudioOutput.displayDevice != nil
    }

    func set(level value: Double) {
        level = min(max(value, 0), 1)
        muted = false
        save()
        apply()
    }

    func toggleMute() {
        muted.toggle()
        save()
        apply()
    }

    private func save() {
        defaults.set(level, forKey: "displays.soundLevel")
        defaults.set(muted, forKey: "displays.soundMuted")
    }

    /// Puts the tap on, takes it off or turns it, to match the level and where sound goes.
    func apply() {
        guard #available(macOS 14.2, *) else { return }
        let gain = Float(muted ? 0 : level * level) // by ear, half way is a quarter of the signal
        let device = AudioOutput.displayDevice
        guard let device, gain < 0.999 else { return release() }
        watch()
        guard AudioPermission.status == .granted else {
            if AudioPermission.status == .unknown { AudioPermission.request { [weak self] in self?.apply() } }
            return
        }
        // Everything but Expat itself, and apps the mixer already plays.
        let own = AudioSystem.process(of: getpid()).map { [$0] } ?? []
        let left = own + AudioTap.takenProcesses
        let key = "\(device.uid)|\(left)"
        OutputGain.value = gain
        if key == tapKey, let tap = tap as? AudioTap {
            tap.gain = gain
            return
        }
        tapKey = key
        let old = tap as? AudioTap
        tap = nil
        builder.async {
            let next = AudioTap(processes: left, outputUID: device.uid, gain: gain, everythingBut: true)
            old?.invalidate()
            DispatchQueue.main.async {
                guard self.tapKey == key else { return next?.invalidate() ?? () }
                self.tap = next
            }
        }
    }

    private func release() {
        OutputGain.value = 1
        tapKey = ""
        if #available(macOS 14.2, *), let tap = tap as? AudioTap { tap.fadeOut(on: builder) }
        tap = nil
    }

    /// Follows the output changing, and apps being taken by the mixer.
    private func watch() {
        guard !listening else { return }
        listening = true
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            self?.apply()
        }
        if #available(macOS 14.2, *) {
            observer = NotificationCenter.default.addObserver(forName: AudioTap.takenChanged, object: nil, queue: .main) { [weak self] _ in
                self?.apply()
            }
        }
    }

    func stop() {
        release()
    }
}
