import Foundation

final class WindowSnapSettings: ObservableObject {
    static let shared = WindowSnapSettings()

    enum Dwell: Int, CaseIterable, Identifiable {
        case instant = 0, ms100 = 100, ms250 = 250, ms500 = 500
        var id: Int { rawValue }
        var label: String { self == .instant ? "Instant" : "\(rawValue) ms" }
        var seconds: TimeInterval { TimeInterval(rawValue) / 1000 }
    }

    /// The keys held with the arrows. Control and Option by default: Command and the arrows move the text cursor.
    enum Modifiers: String, CaseIterable, Identifiable {
        case controlOption, controlCommand, optionCommand
        var id: String { rawValue }
        var label: String {
            switch self {
            case .controlOption: return "⌃⌥"
            case .controlCommand: return "⌃⌘"
            case .optionCommand: return "⌥⌘"
            }
        }
    }

    private let defaults: UserDefaults
    let power: UtilitySwitch

    @Published var dwell: Dwell { didSet { defaults.set(dwell.rawValue, forKey: "snap.dwellMs") } }
    @Published var showPreview: Bool { didSet { defaults.set(showPreview, forKey: "snap.preview") } }
    @Published var restoreSize: Bool { didSet { defaults.set(restoreSize, forKey: "snap.restore") } }
    /// Halves and quarters from the side edges and corners, besides the top.
    @Published var edges: Bool { didSet { defaults.set(edges, forKey: "snap.edges") } }
    @Published var shortcuts: Bool { didSet { defaults.set(shortcuts, forKey: "snap.shortcuts") } }
    @Published var modifiers: Modifiers { didSet { defaults.set(modifiers.rawValue, forKey: "snap.modifiers") } }
    /// The green button fills the display instead of going full screen.
    @Published var greenButton: Bool { didSet { defaults.set(greenButton, forKey: "snap.greenButton") } }

    /// Set while another app holds some of the shortcut keys. Not saved.
    @Published var shortcutsTaken = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        power = UtilitySwitch(key: "snap.enabled", default: false, defaults: defaults)
        defaults.register(defaults: ["snap.dwellMs": 100, "snap.preview": true, "snap.restore": true, "snap.edges": true,
                                     "snap.shortcuts": true, "snap.modifiers": Modifiers.controlOption.rawValue, "snap.greenButton": true])
        dwell = Dwell(rawValue: defaults.integer(forKey: "snap.dwellMs")) ?? .ms100
        showPreview = defaults.bool(forKey: "snap.preview")
        restoreSize = defaults.bool(forKey: "snap.restore")
        edges = defaults.bool(forKey: "snap.edges")
        shortcuts = defaults.bool(forKey: "snap.shortcuts")
        modifiers = Modifiers(rawValue: defaults.string(forKey: "snap.modifiers") ?? "") ?? .controlOption
        greenButton = defaults.bool(forKey: "snap.greenButton")
    }
}
