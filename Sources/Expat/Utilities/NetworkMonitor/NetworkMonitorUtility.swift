import SwiftUI

final class NetworkMonitorUtility: Utility {
    let id = "network"
    let name = "Network"
    let summary = "Live traffic, session totals, your local IP and a speed test"
    let icon = "utility-network"
    let permissions: [Permission] = []
    let group = UtilityGroup.tool
    var power: UtilitySwitch { NetworkSettings.shared.power }

    init() {
        NetworkSettings.shared.onChange = { NetworkModel.shared.update() }
    }

    func start() { NetworkModel.shared.start() }
    func stop() { NetworkModel.shared.stop() }
    func reset() { NetworkModel.shared.reset() }
    func settingsView() -> AnyView { AnyView(NetworkView()) }
    func panelTab() -> PanelTab? { PanelTab(id: id, title: "Network") { AnyView(NetworkPanel()) } }
}
