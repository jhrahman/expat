import SwiftUI

final class KeepAwakeUtility: Utility {
    let id = "keepAwake"
    let name = "Keep Awake"
    let summary = "Stop your Mac sleeping, for a time or while something is happening"
    let icon = "utility-awake"
    let permissions: [Permission] = []
    var power: UtilitySwitch { KeepAwakeSettings.shared.power }

    init() {
        KeepAwakeSettings.shared.onChange = { KeepAwake.shared.evaluate() }
    }

    func start() { KeepAwake.shared.start() }
    func stop() { KeepAwake.shared.stop() }
    func reset() { KeepAwake.shared.evaluate() }
    func settingsView() -> AnyView { AnyView(KeepAwakeView()) }
    func panelRow() -> AnyView? { AnyView(KeepAwakePanelRow()) }
}
