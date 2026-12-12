import Foundation

struct KeepAwakeConfig: Equatable {
    var choices = KeepAwakeRules.Choices()
    /// Minutes, for `timer`.
    var minutes = 60
    /// Bundle IDs, for `conditions`.
    var apps: [String] = []
    /// The screen stays on too.
    var keepDisplay = true
    /// Also with the lid closed, which needs an administrator password.
    var lidClosed = false
}

final class KeepAwakeSettings: ObservableObject {
    static let shared = KeepAwakeSettings()
    static let durations = [15, 30, 60, 120, 300]

    private let defaults: UserDefaults
    let power: UtilitySwitch
    var onChange: (() -> Void)?

    @Published var config: KeepAwakeConfig {
        didSet {
            guard config != oldValue else { return }
            let values: [String: Any] = [
                "mode": config.choices.mode.rawValue, "onPower": config.choices.onPower,
                "externalDisplay": config.choices.externalDisplay, "lowBattery": config.choices.stopOnLowBattery,
                "minutes": config.minutes, "apps": config.apps, "keepDisplay": config.keepDisplay, "lidClosed": config.lidClosed,
            ]
            values.forEach { defaults.set($0.value, forKey: "keepAwake.\($0.key)") }
            // A new length starts the clock again.
            if config.minutes != oldValue.minutes || config.choices.mode != oldValue.choices.mode { until = nil }
            onChange?()
        }
    }

    /// When a timed session ends; kept, so that restarting Expat does not extend it.
    var until: Date? {
        get { defaults.object(forKey: "keepAwake.until") as? Date }
        set { defaults.set(newValue, forKey: "keepAwake.until") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        power = UtilitySwitch(key: "keepAwake.enabled", default: false, defaults: defaults)
        var config = KeepAwakeConfig()
        func flag(_ key: String, _ value: inout Bool) {
            if defaults.object(forKey: "keepAwake.\(key)") != nil { value = defaults.bool(forKey: "keepAwake.\(key)") }
        }
        flag("onPower", &config.choices.onPower)
        flag("externalDisplay", &config.choices.externalDisplay)
        flag("lowBattery", &config.choices.stopOnLowBattery)
        flag("keepDisplay", &config.keepDisplay)
        flag("lidClosed", &config.lidClosed)
        if let mode = defaults.string(forKey: "keepAwake.mode").flatMap(KeepAwakeRules.Mode.init) { config.choices.mode = mode }
        if Self.durations.contains(defaults.integer(forKey: "keepAwake.minutes")) {
            config.minutes = defaults.integer(forKey: "keepAwake.minutes")
        }
        config.apps = defaults.stringArray(forKey: "keepAwake.apps") ?? []
        self.config = config
    }
}
