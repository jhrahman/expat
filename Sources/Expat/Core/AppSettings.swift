import Cocoa

/// App-wide preferences, persisted in UserDefaults. Utility settings live with their utility.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    /// How Expat's own windows and panel look: as macOS has it, or always light or dark.
    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        var value: NSAppearance? { self == .system ? nil : NSAppearance(named: self == .light ? .aqua : .darkAqua) }
    }

    private let defaults: UserDefaults

    @Published var startHiddenAtLogin: Bool { didSet { defaults.set(startHiddenAtLogin, forKey: "startHidden") } }
    @Published var showMenuBarIcon: Bool { didSet { defaults.set(showMenuBarIcon, forKey: "showMenuIcon") } }
    @Published var showDockIcon: Bool { didSet { defaults.set(showDockIcon, forKey: "showDockIcon") } }

    @Published var appearance: Appearance {
        didSet {
            defaults.set(appearance.rawValue, forKey: "appearance")
            Self.apply(appearance)
        }
    }

    /// Sets the whole app's appearance; every window and the panel follow it.
    static func apply(_ appearance: Appearance) {
        guard let app = NSApp else { return }
        app.appearance = appearance.value
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: ["startHidden": true, "showMenuIcon": true, "showDockIcon": true])
        startHiddenAtLogin = defaults.bool(forKey: "startHidden")
        showMenuBarIcon = defaults.bool(forKey: "showMenuIcon")
        showDockIcon = defaults.bool(forKey: "showDockIcon")
        appearance = defaults.string(forKey: "appearance").flatMap(Appearance.init) ?? .system
    }
}
