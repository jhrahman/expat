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

/// Habits change how macOS behaves; tools are things to look at or run.
enum UtilityGroup: CaseIterable {
    case habit, tool

    var title: String { self == .habit ? "Utilities" : "Tools" }
}

/// A tab a utility adds to the menu bar panel.
struct PanelTab: Identifiable {
    /// The utility's id.
    let id: String
    let title: String
    let view: () -> AnyView
}

/// A button a utility adds to the menu bar panel, for something to do rather than to switch.
struct PanelAction: Identifiable {
    /// The utility's id.
    let id: String
    let title: String
    /// An SF Symbol.
    let symbol: String
    let run: () -> Void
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

    var group: UtilityGroup { get }
    /// A tab in the menu bar panel, shown while the utility is on.
    func panelTab() -> PanelTab?
    /// False for a tool that is only ever used on request, so there is nothing to switch in the panel.
    var hasTile: Bool { get }
    /// A row under the switches in the panel, shown while the utility is on.
    func panelRow() -> AnyView?
    /// A button under them, shown while the utility is on.
    func panelAction() -> PanelAction?
}

extension Utility {
    var group: UtilityGroup { .habit }
    func panelTab() -> PanelTab? { nil }
    var hasTile: Bool { true }
    func panelRow() -> AnyView? { nil }
    func panelAction() -> PanelAction? { nil }
}
