import SwiftUI

final class DisplaysUtility: Utility {
    let id = "displays"
    let name = "Displays"
    let summary = "Brightness, monitor sound, sharper text and arrangement for every screen"
    let icon = "utility-display"
    let permissions: [Permission] = []
    let group = UtilityGroup.tool
    var power: UtilitySwitch { DisplaySettings.shared.power }

    private let keys = DisplayKeys()
    private let question = DisplayQuestion()
    private var running = false

    init() {
        DisplaySettings.shared.onChange = { [weak self] in
            self?.updateKeys()
            DisplayModel.shared.refresh()
        }
        DisplayModel.shared.ask = { [question] in question.show($0, model: .shared) }
    }

    func start() {
        running = true
        DisplayModel.shared.start()
        updateKeys()
    }

    func stop() {
        running = false
        question.hide()
        DisplayModel.shared.stop()
        keys.update(wanted: false)
    }

    /// The volume keys only matter where a monitor has speakers, but which one can change at any time.
    private func updateKeys() {
        let settings = DisplaySettings.shared
        keys.update(wanted: running && (settings.keys || (settings.volumeKeys && AudioOutput.isDisplay)))
    }

    func reset() {
        updateKeys()
        DisplayModel.shared.screensChanged()
    }

    func settingsView() -> AnyView { AnyView(DisplaysView()) }
    func panelTab() -> PanelTab? { PanelTab(id: id, title: "Displays") { AnyView(DisplayPanel()) } }
}
