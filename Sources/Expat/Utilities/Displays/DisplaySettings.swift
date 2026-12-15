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

    private func store(_ value: Any, _ key: String) {
        defaults.set(value, forKey: "displays.\(key)")
        onChange?()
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
