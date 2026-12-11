import Foundation

struct TaskbarConfig: Equatable {
    var screens = TaskbarRules.Screens.withoutDock
    var style = TaskbarRules.Style.both
    var shape = TaskbarRules.Shape.floating
    var position = TaskbarRules.Position.center
    var background = TaskbarRules.Background.glass
    /// For the color background, "#RRGGBB" or "#RRGGBBAA".
    var color = "#2B2E32"
    var magnify = true
    var autoHide = false
    var moveWindows = true
    /// Bundle IDs.
    var excluded: [String] = []
}

final class TaskbarSettings: ObservableObject {
    static let shared = TaskbarSettings()

    private let defaults: UserDefaults
    let power: UtilitySwitch
    var onChange: ((TaskbarConfig) -> Void)?

    @Published var config: TaskbarConfig {
        didSet {
            guard config != oldValue else { return }
            defaults.set(config.screens.rawValue, forKey: "taskbar.screens")
            defaults.set(config.style.rawValue, forKey: "taskbar.style")
            defaults.set(config.shape.rawValue, forKey: "taskbar.shape")
            defaults.set(config.position.rawValue, forKey: "taskbar.position")
            defaults.set(config.background.rawValue, forKey: "taskbar.background")
            defaults.set(config.color, forKey: "taskbar.color")
            defaults.set(config.magnify, forKey: "taskbar.magnify")
            defaults.set(config.autoHide, forKey: "taskbar.autoHide")
            defaults.set(config.moveWindows, forKey: "taskbar.moveWindows")
            defaults.set(config.excluded, forKey: "taskbar.excluded")
            onChange?(config)
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        power = UtilitySwitch(key: "taskbar.enabled", default: false, defaults: defaults)
        let fresh = TaskbarConfig()
        defaults.register(defaults: ["taskbar.screens": fresh.screens.rawValue, "taskbar.style": fresh.style.rawValue,
                                     "taskbar.shape": fresh.shape.rawValue, "taskbar.position": fresh.position.rawValue,
                                     "taskbar.background": fresh.background.rawValue, "taskbar.color": fresh.color,
                                     "taskbar.magnify": fresh.magnify, "taskbar.autoHide": fresh.autoHide, "taskbar.moveWindows": fresh.moveWindows,
                                     "taskbar.excluded": fresh.excluded])
        config = TaskbarConfig(
            screens: TaskbarRules.Screens(rawValue: defaults.string(forKey: "taskbar.screens") ?? "") ?? fresh.screens,
            style: TaskbarRules.Style(rawValue: defaults.string(forKey: "taskbar.style") ?? "") ?? fresh.style,
            shape: TaskbarRules.Shape(rawValue: defaults.string(forKey: "taskbar.shape") ?? "") ?? fresh.shape,
            position: TaskbarRules.Position(rawValue: defaults.string(forKey: "taskbar.position") ?? "") ?? fresh.position,
            background: TaskbarRules.Background(rawValue: defaults.string(forKey: "taskbar.background") ?? "") ?? fresh.background,
            color: defaults.string(forKey: "taskbar.color") ?? fresh.color,
            magnify: defaults.bool(forKey: "taskbar.magnify"),
            autoHide: defaults.bool(forKey: "taskbar.autoHide"),
            moveWindows: defaults.bool(forKey: "taskbar.moveWindows"),
            excluded: defaults.stringArray(forKey: "taskbar.excluded") ?? [])
    }
}
