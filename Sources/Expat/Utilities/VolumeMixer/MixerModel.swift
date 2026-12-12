import Cocoa
import CoreAudio

struct MixerApp: Identifiable, Equatable {
    /// Bundle ID.
    let id: String
    let name: String
    let path: String
    var objects: [UInt32]
    var playing: Bool
}

/// The apps that can make sound, and the taps of those whose volume was changed. Event driven: Core Audio
/// says when processes come, go or start playing. Main thread.
final class MixerModel: ObservableObject {
    static let shared = MixerModel()

    @Published private(set) var apps: [MixerApp] = []
    @Published private(set) var output = ""
    @Published private(set) var permission = AudioPermission.Status.unknown
    /// An app whose sound could not be taken.
    @Published private(set) var problem: String?

    static var isSupported: Bool {
        if #available(macOS 14.2, *) { return true }
        return false
    }

    private let settings: MixerSettings
    private var running = false
    private var watchers = 0
    private var listening: [() -> Void] = []
    private var processListeners: [UInt32: [() -> Void]] = [:]
    /// Keyed by bundle ID; typed loosely because taps need macOS 14.2.
    private var taps: [String: AnyObject] = [:]
    private var asking = false
    /// Core Audio can hold a call for a long time, as while macOS asks for permission.
    private let builder = DispatchQueue(label: "expat.mixer", qos: .userInitiated)
    private var building: Set<String> = []
    /// Taps of apps back at 100%, kept a few seconds so a moving slider does not rebuild them.
    private var releasing: [String: DispatchWorkItem] = [:]

    private var gainObserver: NSObjectProtocol?

    init(settings: MixerSettings = .shared) {
        self.settings = settings
        gainObserver = NotificationCenter.default.addObserver(forName: OutputGain.changed, object: nil, queue: .main) { [weak self] _ in
            self?.apply()
        }
    }

    func start() {
        guard !running else { return }
        running = true
        update()
    }

    func stop() {
        guard running else { return }
        running = false
        settings.flush()
        update()
    }

    func watch(_ on: Bool) {
        watchers = max(0, watchers + (on ? 1 : -1))
        update()
    }

    /// Listens while something shows the list or a volume is changed, and not otherwise.
    func update() {
        guard Self.isSupported else { return }
        let wanted = watchers > 0 || running
        if wanted && listening.isEmpty {
            for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyProcessObjectListSelector] {
                listening.append(AudioSystem.listen(AudioSystem.object, selector) { [weak self] in self?.refresh() })
            }
        } else if !wanted && !listening.isEmpty {
            listening.forEach { $0() }
            listening = []
            processListeners.values.joined().forEach { $0() }
            processListeners = [:]
        }
        if wanted { refresh() } else { apply() }
    }

    func refresh() {
        guard #available(macOS 14.2, *) else { return }
        permission = AudioPermission.status
        output = AudioSystem.outputDevice?.name ?? ""
        let processes = AudioProcess.all()
        var found: [String: MixerApp] = [:]
        let regular = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let own = Bundle.main.bundlePath
        for process in processes {
            let (name, path) = AudioProcess.app(of: process.pid)
            guard path.hasSuffix(".app"), path != own, let id = Bundle(path: path)?.bundleIdentifier else { continue }
            // Background agents show only while they play, or once a volume was set for them.
            let visible = process.playing || regular.contains { $0.bundleIdentifier == id }
                || settings.volumes[id] != nil || settings.pinned.contains(id) || settings.muted.contains(id)
            guard visible else { continue }
            var app = found[id] ?? MixerApp(id: id, name: name, path: path, objects: [], playing: false)
            app.objects.append(process.object)
            app.playing = app.playing || process.playing
            found[id] = app
        }
        let order = MixerRules.ordered(found.values.map { .init(id: $0.id, name: $0.name, playing: $0.playing) },
                                       pinned: settings.pinned)
        apps = order.compactMap { found[$0.id] }

        // Hear when one starts or stops playing.
        let ids = Set(processes.map(\.object))
        for (id, cancel) in processListeners where !ids.contains(id) {
            cancel.forEach { $0() }
            processListeners[id] = nil
        }
        // macOS announces that a process started its audio, not that it started to play, so the second
        // is looked at again a moment later.
        for id in ids where processListeners[id] == nil {
            processListeners[id] = [kAudioProcessPropertyIsRunning, kAudioProcessPropertyDevices].map { selector in
                AudioSystem.listen(id, selector) { [weak self] in
                    self?.refresh()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        if self?.listening.isEmpty == false { self?.refresh() }
                    }
                }
            }
        }
        apply()
    }

    /// Makes the taps match the settings.
    func apply() {
        guard #available(macOS 14.2, *) else { return }
        var wanted: [String: MixerApp] = [:]
        if running {
            for app in apps where MixerRules.needsTap(volume: settings.volume(of: app.id), muted: settings.muted.contains(app.id),
                                                       loudness: settings.loudness.contains(app.id)) {
                wanted[app.id] = app
            }
        }
        for (id, tap) in taps where wanted[id] == nil {
            guard let tap = tap as? AudioTap else { continue }
            if !running || !apps.contains(where: { $0.id == id }) {
                release(id, tap)
            } else {
                // Back at 100%: pass the sound through unchanged for a few seconds, then let go.
                tap.gain = 1
                tap.loudness = false
                guard releasing[id] == nil else { continue }
                let item = DispatchWorkItem { [weak self] in
                    guard let self, let tap = self.taps[id] as? AudioTap else { return }
                    self.release(id, tap)
                }
                releasing[id] = item
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.idle, execute: item)
            }
        }
        for id in wanted.keys { releasing.removeValue(forKey: id)?.cancel() }
        guard !wanted.isEmpty else { return }
        permission = AudioPermission.status
        // Without it a tap hears nothing, and would leave the app silent.
        guard permission == .granted else { return ask() }
        guard let device = AudioSystem.outputDevice?.uid else { return }
        problem = nil
        for (id, app) in wanted {
            // Also scaled by any level set for an output macOS cannot turn down.
            let gain = MixerRules.gain(volume: settings.volume(of: id), muted: settings.muted.contains(id), boost: settings.boost)
                * OutputGain.value
            let loud = settings.loudness.contains(id) && !settings.muted.contains(id)
            if let tap = taps[id] as? AudioTap, tap.processes == app.objects, tap.outputUID == device {
                tap.gain = gain
                tap.loudness = loud
                continue
            }
            (taps[id] as? AudioTap)?.invalidate()
            taps[id] = nil
            build(app, on: device, gain: gain, loudness: loud)
        }
    }

    static var idle = 5.0

    @available(macOS 14.2, *)
    private func release(_ id: String, _ tap: AudioTap) {
        releasing.removeValue(forKey: id)?.cancel()
        taps[id] = nil
        tap.fadeOut(on: builder)
    }

    @available(macOS 14.2, *)
    private func build(_ app: MixerApp, on device: String, gain: Float, loudness: Bool) {
        guard !building.contains(app.id) else { return }
        building.insert(app.id)
        builder.async {
            let tap = AudioTap(processes: app.objects, outputUID: device, gain: gain, loudness: loudness)
            DispatchQueue.main.async {
                self.building.remove(app.id)
                guard let tap else {
                    self.problem = "\(app.name)'s volume could not be changed on this output."
                    return
                }
                self.taps[app.id] = tap
                // What was wanted may have changed while it was built.
                self.apply()
            }
        }
    }

    private func ask() {
        guard permission == .unknown, !asking else { return }
        asking = true
        AudioPermission.request { [weak self] in
            self?.asking = false
            self?.refresh()
        }
    }

    var activeTaps: Int { taps.count }

    @available(macOS 14.2, *)
    func tap(of id: String) -> AudioTap? { taps[id] as? AudioTap }

    #if DEV
    /// Made-up apps, so that offscreen renders show the list.
    func fill() {
        apps = [
            .init(id: "com.apple.Music", name: "Music", path: "/System/Applications/Music.app", objects: [], playing: true),
            .init(id: "com.apple.Safari", name: "Safari", path: "/Applications/Safari.app", objects: [], playing: true),
            .init(id: "com.apple.FaceTime", name: "FaceTime", path: "/System/Applications/FaceTime.app", objects: [], playing: false),
        ]
        output = "MacBook Air Speakers"
        permission = .granted
    }
    #endif
}

// The constants exist from macOS 14.2; spelled out so the rest of the file builds for 13.
private let kAudioHardwarePropertyProcessObjectListSelector = AudioObjectPropertySelector(0x7072_7323) // 'prs#'
private let kAudioProcessPropertyIsRunning = AudioObjectPropertySelector(0x7069_723F) // 'pir?'
