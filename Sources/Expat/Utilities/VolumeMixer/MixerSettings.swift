import Foundation

final class MixerSettings: ObservableObject {
    static let shared = MixerSettings()

    private let defaults: UserDefaults
    let power: UtilitySwitch
    /// A level changed: only the taps need to follow. Sliders report this many times a second.
    var onLevel: (() -> Void)?
    /// Something that changes what is listed.
    var onList: (() -> Void)?

    /// Volume by bundle ID, 1 being untouched; only changed ones are kept.
    @Published var volumes: [String: Double] { didSet { defaults.set(volumes, forKey: "mixer.volumes"); onLevel?() } }
    @Published var muted: [String] { didSet { defaults.set(muted, forKey: "mixer.muted"); onLevel?() } }
    /// Favorites, in their order.
    @Published var pinned: [String] { didSet { defaults.set(pinned, forKey: "mixer.pinned"); onList?() } }
    /// Allows up to 200%.
    @Published var boost: Bool { didSet { defaults.set(boost, forKey: "mixer.boost"); onLevel?() } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        power = UtilitySwitch(key: "mixer.enabled", default: false, defaults: defaults)
        defaults.register(defaults: ["mixer.boost": true])
        volumes = defaults.dictionary(forKey: "mixer.volumes") as? [String: Double] ?? [:]
        muted = defaults.stringArray(forKey: "mixer.muted") ?? []
        pinned = defaults.stringArray(forKey: "mixer.pinned") ?? []
        boost = defaults.bool(forKey: "mixer.boost")
    }

    func volume(of id: String) -> Double { volumes[id] ?? 1 }

    func set(volume: Double, of id: String) {
        // Close to 100% snaps to it, so the app is let go of completely.
        volumes[id] = abs(volume - 1) < 0.03 ? nil : volume
    }

    func toggleMute(_ id: String) {
        if muted.contains(id) { muted.removeAll { $0 == id } } else { muted.append(id) }
    }

    func togglePin(_ id: String) {
        if pinned.contains(id) { pinned.removeAll { $0 == id } } else { pinned.append(id) }
    }
}
