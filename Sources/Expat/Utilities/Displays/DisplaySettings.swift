import Foundation

final class DisplaySettings: ObservableObject {
    static let shared = DisplaySettings()

    struct Size: Equatable {
        let width: Int
        let height: Int
    }

    private let defaults: UserDefaults
    let power: UtilitySwitch
    var onChange: (() -> Void)?

    @Published var keys: Bool { didSet { store(keys, "keys") } }
    @Published var step: DisplayRules.Step { didSet { store(step.rawValue, "step") } }
    /// The keys change every display instead of the one under the pointer.
    @Published var keysAllDisplays: Bool { didSet { store(keysAllDisplays, "allDisplays") } }
    /// The volume keys drive a monitor's speakers when sound goes to them.
    @Published var volumeKeys: Bool { didSet { store(volumeKeys, "volumeKeys") } }
    /// Dim the picture below the monitor's own minimum.
    @Published var extraDimming: Bool { didSet { store(extraDimming, "extraDimming") } }
    /// The midtone curve of each display that has one, by name key.
    @Published var contrast: [String: Double] { didSet { store(contrast, "contrast") } }
    /// GPU dithering switched off for monitors.
    @Published var noDithering: Bool { didSet { store(noDithering, "noDithering") } }
    /// Monitors the user switched HiDPI on for, by name key, so it comes back after a reconnect.
    @Published var sharp: [String: Bool] { didSet { store(sharp, "sharp") } }
    /// Monitors to send commands to though they never answer, by name key.
    @Published var blind: [String] { didSet { store(blind, "blind") } }
    /// Given names, by `DisplayRules.nameKey`.
    @Published var names: [String: String] { didSet { store(names, "names") } }
    /// The last brightness set by software, so it survives a restart.
    var dimmed: [String: Double] {
        get { defaults.dictionary(forKey: "displays.dimmed") as? [String: Double] ?? [:] }
        set { defaults.set(newValue, forKey: "displays.dimmed") }
    }

    private var moving = false

    private func store(_ value: Any, _ key: String) {
        defaults.set(value, forKey: "displays.\(key)")
        if !moving { onChange?() }
    }

    /// The native panel size of each monitor key seen, to tell a monitor that changed identity from a new one.
    var seen: [String: String] {
        get { defaults.dictionary(forKey: "displays.seen") as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: "displays.seen") }
    }

    /// Every monitor key something is saved for.
    var savedKeys: Set<String> {
        Set(sharp.keys).union(contrast.keys).union(dimmed.keys).union(names.keys).union(blind)
    }

    func hasSettings(_ key: String) -> Bool { savedKeys.contains(key) }

    /// A monitor came back under another key: what was saved for the old one is now the new one's. Anything
    /// already under the new key stays.
    func move(from old: String, to new: String) {
        moving = true
        defer { moving = false }
        if let value = sharp[old] { if sharp[new] == nil { sharp[new] = value }; sharp[old] = nil }
        if let value = contrast[old] { if contrast[new] == nil { contrast[new] = value }; contrast[old] = nil }
        if let value = names[old] { if names[new] == nil { names[new] = value }; names[old] = nil }
        if let value = dimmed[old] {
            var all = dimmed
            if all[new] == nil { all[new] = value }
            all[old] = nil
            dimmed = all
        }
        if blind.contains(old) { blind = blind.filter { $0 != old } + (blind.contains(new) ? [] : [new]) }
        var all = seen
        all[old] = nil
        seen = all
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        power = UtilitySwitch(key: "displays.enabled", default: true, defaults: defaults)
        defaults.register(defaults: ["displays.volumeKeys": true])
        keys = defaults.bool(forKey: "displays.keys")
        step = defaults.string(forKey: "displays.step").flatMap(DisplayRules.Step.init) ?? .whole
        keysAllDisplays = defaults.bool(forKey: "displays.allDisplays")
        volumeKeys = defaults.bool(forKey: "displays.volumeKeys")
        extraDimming = defaults.bool(forKey: "displays.extraDimming")
        contrast = defaults.dictionary(forKey: "displays.contrast") as? [String: Double] ?? [:]
        noDithering = defaults.bool(forKey: "displays.noDithering")
        sharp = defaults.dictionary(forKey: "displays.sharp") as? [String: Bool] ?? [:]
        blind = defaults.stringArray(forKey: "displays.blind") ?? []
        names = defaults.dictionary(forKey: "displays.names") as? [String: String] ?? [:]
    }

}
