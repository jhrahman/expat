import SwiftUI

final class VolumeMixerUtility: Utility {
    let id = "mixer"
    let name = "Volume Mixer"
    let summary = "A volume for each app, quieter or louder than usual"
    let icon = "utility-mixer"
    let permissions: [Permission] = []
    let group = UtilityGroup.tool
    var power: UtilitySwitch { MixerSettings.shared.power }

    init() {
        MixerSettings.shared.onLevel = { MixerModel.shared.apply() }
        MixerSettings.shared.onList = { MixerModel.shared.refresh() }
    }

    func start() { MixerModel.shared.start() }
    func stop() { MixerModel.shared.stop() }
    func reset() { MixerModel.shared.refresh() }
    func settingsView() -> AnyView { AnyView(MixerView()) }
    func panelTab() -> PanelTab? { PanelTab(id: id, title: "Mixer") { AnyView(MixerPanel()) } }
}
