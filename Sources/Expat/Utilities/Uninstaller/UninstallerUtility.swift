import SwiftUI

final class UninstallerUtility: Utility {
    let id = "uninstaller"
    let name = "Uninstaller"
    let summary = "Remove an app together with its caches, preferences and helpers"
    let icon = "utility-uninstall"
    let permissions: [Permission] = []
    let group = UtilityGroup.tool
    let power = UtilitySwitch(key: "uninstaller.enabled", default: true)

    // Nothing runs until somebody asks.
    func start() {}
    func stop() {}
    func reset() {}
    func settingsView() -> AnyView { AnyView(UninstallerView()) }

    let hasTile = false

    func panelAction() -> PanelAction? {
        PanelAction(id: id, title: "Uninstall", symbol: "trash") { SettingsRouter.shared.open("uninstaller") }
    }
}
