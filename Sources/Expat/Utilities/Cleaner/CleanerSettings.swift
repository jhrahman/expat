import Foundation

struct CleanerConfig: Equatable {
    var categories: Set<CleanerRules.Category> = [.caches, .logs, .developer, .leftovers]
    var days = 7
    var permanently = false
    var schedule = CleanerRules.Schedule.off
    /// Names never to be offered.
    var excluded: [String] = []
}

final class CleanerSettings: ObservableObject {
    static let shared = CleanerSettings()
    static let ages = [0, 1, 7, 30]

    private let defaults: UserDefaults
    let power: UtilitySwitch
    var onChange: (() -> Void)?

    @Published var config: CleanerConfig {
        didSet {
            guard config != oldValue else { return }
            let values: [String: Any] = [
                "categories": config.categories.map(\.rawValue).sorted(), "days": config.days,
                "permanently": config.permanently, "schedule": config.schedule.rawValue, "excluded": config.excluded,
            ]
            values.forEach { defaults.set($0.value, forKey: "cleaner.\($0.key)") }
            onChange?()
        }
    }

    /// When the schedule last cleaned, or was switched on.
    var lastRun: Date? {
        get { defaults.object(forKey: "cleaner.lastRun") as? Date }
        set { defaults.set(newValue, forKey: "cleaner.lastRun") }
    }

    var lastResult: String? {
        get { defaults.string(forKey: "cleaner.lastResult") }
        set { defaults.set(newValue, forKey: "cleaner.lastResult") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        power = UtilitySwitch(key: "cleaner.enabled", default: true, defaults: defaults)
        var config = CleanerConfig()
        if let found = defaults.stringArray(forKey: "cleaner.categories") {
            config.categories = Set(found.compactMap(CleanerRules.Category.init))
        }
        if defaults.object(forKey: "cleaner.days") != nil, Self.ages.contains(defaults.integer(forKey: "cleaner.days")) {
            config.days = defaults.integer(forKey: "cleaner.days")
        }
        config.permanently = defaults.bool(forKey: "cleaner.permanently")
        config.excluded = defaults.stringArray(forKey: "cleaner.excluded") ?? []
        if let schedule = defaults.string(forKey: "cleaner.schedule").flatMap(CleanerRules.Schedule.init) { config.schedule = schedule }
        self.config = config
    }
}
