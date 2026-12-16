import Foundation

final class SwitcherSettings: ObservableObject {
    static let shared = SwitcherSettings()

    /// The modifier held with Tab.
    enum Trigger: String, CaseIterable, Identifiable {
        case option, control
        var id: String { rawValue }
        var label: String { self == .option ? "⌥ Tab" : "⌃ Tab" }
        var symbol: String { self == .option ? "⌥" : "⌃" }
    }

    enum Scope: String, CaseIterable, Identifiable {
        case all, pointer
        var id: String { rawValue }
        var label: String { self == .all ? "All displays" : "This display" }
    }

    private let defaults: UserDefaults
    let power: UtilitySwitch

    @Published var trigger: Trigger { didSet { defaults.set(trigger.rawValue, forKey: "switcher.trigger") } }
    @Published var scope: Scope { didSet { defaults.set(scope.rawValue, forKey: "switcher.scope") } }
    @Published var includeMinimized: Bool { didSet { defaults.set(includeMinimized, forKey: "switcher.minimized") } }
    @Published var previews: Bool { didSet { defaults.set(previews, forKey: "switcher.previews") } }
    @Published var excluded: [String] { didSet { defaults.set(excluded, forKey: "switcher.excluded") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        power = UtilitySwitch(key: "switcher.enabled", default: false, defaults: defaults)
        defaults.register(defaults: ["switcher.trigger": Trigger.option.rawValue, "switcher.scope": Scope.all.rawValue,
                                     "switcher.minimized": true, "switcher.previews": true, "switcher.excluded": [String]()])
        trigger = Trigger(rawValue: defaults.string(forKey: "switcher.trigger") ?? "") ?? .option
        scope = Scope(rawValue: defaults.string(forKey: "switcher.scope") ?? "") ?? .all
        includeMinimized = defaults.bool(forKey: "switcher.minimized")
        previews = defaults.bool(forKey: "switcher.previews")
        excluded = defaults.stringArray(forKey: "switcher.excluded") ?? []
    }
}
