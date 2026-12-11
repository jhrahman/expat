import Foundation

final class DockClickSettings: ObservableObject {
    static let shared = DockClickSettings()

    enum Mode: String, CaseIterable, Identifiable {
        case front, all
        var id: String { rawValue }
        var label: String { self == .front ? "Front window" : "All windows" }
    }

    /// Which of the app's windows a click is about.
    enum Scope: String, CaseIterable, Identifiable {
        case dockDisplay, everyDisplay
        var id: String { rawValue }
        var label: String { self == .dockDisplay ? "This screen only" : "Every screen" }
        var detail: String {
            self == .dockDisplay ? "Windows on other screens stay open" : "The app's windows on all screens go together"
        }
    }

    private let defaults: UserDefaults
    let power: UtilitySwitch

    @Published var mode: Mode { didSet { defaults.set(mode.rawValue, forKey: "dock.mode") } }
    @Published var scope: Scope { didSet { defaults.set(scope.rawValue, forKey: "dock.scope") } }
    /// Bundle IDs.
    @Published var excluded: [String] { didSet { defaults.set(excluded, forKey: "dock.excluded") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        power = UtilitySwitch(key: "dock.enabled", default: false, defaults: defaults)
        defaults.register(defaults: ["dock.mode": Mode.all.rawValue, "dock.scope": Scope.dockDisplay.rawValue, "dock.excluded": [String]()])
        mode = Mode(rawValue: defaults.string(forKey: "dock.mode") ?? "") ?? .all
        scope = Scope(rawValue: defaults.string(forKey: "dock.scope") ?? "") ?? .dockDisplay
        excluded = defaults.stringArray(forKey: "dock.excluded") ?? []
    }
}
