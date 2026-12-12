import Cocoa

final class MixerSettings: ObservableObject {
    static let shared = MixerSettings()

    private let defaults: UserDefaults
    let power: UtilitySwitch
    /// A level changed: only the taps need to follow. Sliders report this many times a second.
    var onLevel: (() -> Void)?
    /// Something that changes what is listed.
    var onList: (() -> Void)?

    /// Volume by bundle ID, 1 being untouched; only changed ones are kept.
    @Published var volumes: [String: Double] { didSet { save(); onLevel?() } }
    @Published var muted: [String] { didSet { defaults.set(muted, forKey: "mixer.muted"); onLevel?() } }
    /// Favorites, in their order.
    @Published var pinned: [String] { didSet { defaults.set(pinned, forKey: "mixer.pinned"); onList?() } }
    /// Apps whose quiet sound is lifted.
    @Published var loudness: [String] { didSet { defaults.set(loudness, forKey: "mixer.loudness"); onLevel?() } }
    /// Allows up to 400%.
    @Published var boost: Bool { didSet { defaults.set(boost, forKey: "mixer.boost"); onLevel?() } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        power = UtilitySwitch(key: "mixer.enabled", default: false, defaults: defaults)
        defaults.register(defaults: ["mixer.boost": true])
        loudness = defaults.stringArray(forKey: "mixer.loudness") ?? []
        volumes = defaults.dictionary(forKey: "mixer.volumes") as? [String: Double] ?? [:]
        muted = defaults.stringArray(forKey: "mixer.muted") ?? []
        pinned = defaults.stringArray(forKey: "mixer.pinned") ?? []
        boost = defaults.bool(forKey: "mixer.boost")
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) {
            [weak self] _ in
            if self?.saving != nil { self?.flush() }
        }
    }

    private var saving: DispatchWorkItem?

    /// A slider reports many times a second: preferences are written once it rests.
    private func save() {
        saving?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.defaults.set(self.volumes, forKey: "mixer.volumes")
        }
        saving = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: item)
    }

    /// Writes anything still waiting, as when Expat quits or the mixer is switched off.
    func flush() {
        saving?.cancel()
        saving = nil
        defaults.set(volumes, forKey: "mixer.volumes")
    }

    func volume(of id: String) -> Double { volumes[id] ?? 1 }

    func toggleLoudness(_ id: String) {
        if loudness.contains(id) { loudness.removeAll { $0 == id } } else { loudness.append(id) }
    }

    func set(volume: Double, of id: String) {
        // Close to 100% snaps to it, so the app is let go of completely.
        volumes[id] = abs(volume - 1) < 0.005 ? nil : volume
    }

    func toggleMute(_ id: String) {
        if muted.contains(id) { muted.removeAll { $0 == id } } else { muted.append(id) }
    }

    func togglePin(_ id: String) {
        if pinned.contains(id) { pinned.removeAll { $0 == id } } else { pinned.append(id) }
    }
}
