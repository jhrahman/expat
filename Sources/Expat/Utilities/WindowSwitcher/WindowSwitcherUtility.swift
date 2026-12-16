import SwiftUI

final class WindowSwitcherUtility: Utility {
    let id = "switcher"
    let name = "Switcher"
    let summary = "Switch between windows with ⌥ Tab, like Alt+Tab"
    let icon = "utility-switcher"
    let permissions: [Permission] = [.accessibility]
    var power: UtilitySwitch { SwitcherSettings.shared.power }

    private let switcher = WindowSwitcher()

    func start() { switcher.start() }
    func stop() { switcher.stop() }
    func reset() { switcher.reset() }
    func settingsView() -> AnyView { AnyView(WindowSwitcherView()) }
}
