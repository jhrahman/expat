import SwiftUI

final class CleanerUtility: Utility {
    let id = "cleaner"
    let name = "Cleaner"
    let summary = "Clear caches, logs and what removed apps left behind"
    let icon = "utility-cleaner"
    let permissions: [Permission] = []
    let group = UtilityGroup.tool
    let hasTile = false
    var power: UtilitySwitch { CleanerSettings.shared.power }

    private var on = false

    init() {
        #if !DEV
        CleanerSettings.shared.onChange = { [weak self] in CleanerModel.shared.schedule(self?.on == true) }
        #endif
    }

    // Test builds never clean on their own.
    func start() {
        on = true
        #if !DEV
        CleanerModel.shared.schedule(true)
        #endif
    }

    func stop() {
        on = false
        CleanerModel.shared.schedule(false)
    }

    func reset() {}
    func settingsView() -> AnyView { AnyView(CleanerView()) }

    func panelAction() -> PanelAction? {
        PanelAction(id: id, title: "Clean up", symbol: "sparkles") { SettingsRouter.shared.open("cleaner") }
    }
}
