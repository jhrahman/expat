import Foundation

struct QuitConfig: Equatable {
    var mode = QuitRules.Mode.chosen
    /// Bundle IDs. Each mode keeps its own list, so switching modes cannot turn one into the other.
    var chosen: [String] = []
    var exceptions: [String] = []
    /// Seconds between the last window closing and the quit.
    var delay = 1.0

    var apps: [String] { mode == .chosen ? chosen : exceptions }
}

final class QuitSettings: ObservableObject {
    static let shared = QuitSettings()
    static let delays = [0.5, 1.0, 3.0, 10.0]

    private let defaults: UserDefaults
    let power: UtilitySwitch

    @Published var config: QuitConfig {
        didSet {
            guard config != oldValue else { return }
            defaults.set(config.mode.rawValue, forKey: "quitOnClose.mode")
            defaults.set(config.chosen, forKey: "quitOnClose.apps")
            defaults.set(config.exceptions, forKey: "quitOnClose.exceptions")
            defaults.set(config.delay, forKey: "quitOnClose.delay")
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        power = UtilitySwitch(key: "quitOnClose.enabled", default: false, defaults: defaults)
        let fresh = QuitConfig()
        defaults.register(defaults: ["quitOnClose.mode": fresh.mode.rawValue, "quitOnClose.delay": fresh.delay])
        config = QuitConfig(
            mode: QuitRules.Mode(rawValue: defaults.string(forKey: "quitOnClose.mode") ?? "") ?? fresh.mode,
            chosen: defaults.stringArray(forKey: "quitOnClose.apps") ?? [],
            exceptions: defaults.stringArray(forKey: "quitOnClose.exceptions") ?? [],
            delay: defaults.double(forKey: "quitOnClose.delay"))
    }
}
