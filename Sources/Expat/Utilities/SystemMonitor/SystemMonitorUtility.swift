import SwiftUI

final class SystemMonitorUtility: Utility {
    let id = "system"
    let name = "System"
    let summary = "Processor, graphics, memory, temperatures, battery and power"
    let icon = "utility-system"
    let permissions: [Permission] = []
    let group = UtilityGroup.tool
    var power: UtilitySwitch { SystemSettings.shared.power }

    init() {
        SystemSettings.shared.onChange = { SystemModel.shared.update() }
    }

    func start() { SystemModel.shared.start() }
    func stop() { SystemModel.shared.stop() }
    func reset() { SystemModel.shared.reset() }
    func settingsView() -> AnyView { AnyView(SystemView()) }
    func panelTab() -> PanelTab? { PanelTab(id: id, title: "System") { AnyView(SystemPanel()) } }
}
