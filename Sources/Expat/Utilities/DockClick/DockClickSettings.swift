import Foundation

final class DockClickSettings: ObservableObject {
    static let shared = DockClickSettings()

    enum Mode: String, CaseIterable, Identifiable {
        case front, all
        var id: String { rawValue }
        var label: String { self == .front ? "Front window" : "All windows" }
    }

    private let defaults: UserDefaults
    let power: UtilitySwitch

    @Published var mode: Mode { didSet { defaults.set(mode.rawValue, forKey: "dock.mode") } }
    /// Bundle IDs.
    @Published var excluded: [String] { didSet { defaults.set(excluded, forKey: "dock.excluded") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        power = UtilitySwitch(key: "dock.enabled", default: false, defaults: defaults)
        defaults.register(defaults: ["dock.mode": Mode.all.rawValue, "dock.excluded": [String]()])
        mode = Mode(rawValue: defaults.string(forKey: "dock.mode") ?? "") ?? .all
        excluded = defaults.stringArray(forKey: "dock.excluded") ?? []
    }
}
