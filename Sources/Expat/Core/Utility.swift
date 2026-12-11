import SwiftUI

enum Permission { case accessibility }

/// The on/off switch of one utility. The sidebar, the menu and the app delegate all observe it.
final class UtilitySwitch: ObservableObject {
    @Published var isOn: Bool { didSet { defaults.set(isOn, forKey: key) } }
    private let key: String
    private let defaults: UserDefaults

    init(key: String, default value: Bool, defaults: UserDefaults = .standard) {
        self.key = key
        self.defaults = defaults
        defaults.register(defaults: [key: value])
        isOn = defaults.bool(forKey: key)
    }
}

/// One self-contained behaviour with its own settings tab. Utilities never use each other.
protocol Utility: AnyObject {
    /// Also the prefix for any new preference keys.
    var id: String { get }
    var name: String { get }
    var summary: String { get }
    /// Image resource name (PNG or SVG), kept in the utility's folder.
    var icon: String { get }
    var permissions: [Permission] { get }
    var power: UtilitySwitch { get }

    /// Called whenever the utility should be running, so it must be safe to call twice.
    func start()
    func stop()
    /// Forget any state in progress (after sleep/wake or display changes).
    func reset()
    /// The rows below the header in the utility's tab.
    func settingsView() -> AnyView
}
