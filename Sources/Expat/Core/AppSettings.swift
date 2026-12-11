import Foundation

/// App-wide preferences, persisted in UserDefaults. Utility settings live with their utility.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults: UserDefaults

    @Published var startHiddenAtLogin: Bool { didSet { defaults.set(startHiddenAtLogin, forKey: "startHidden") } }
    @Published var showMenuBarIcon: Bool { didSet { defaults.set(showMenuBarIcon, forKey: "showMenuIcon") } }
    @Published var showDockIcon: Bool { didSet { defaults.set(showDockIcon, forKey: "showDockIcon") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: ["startHidden": true, "showMenuIcon": true, "showDockIcon": true])
        startHiddenAtLogin = defaults.bool(forKey: "startHidden")
        showMenuBarIcon = defaults.bool(forKey: "showMenuIcon")
        showDockIcon = defaults.bool(forKey: "showDockIcon")
    }
}
