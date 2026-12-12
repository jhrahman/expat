import SwiftUI

final class ColorPickerUtility: Utility {
    let id = "colorPicker"
    let name = "Color Picker"
    let summary = "Copy any color on screen as HEX, RGB, HSL or SwiftUI code"
    let icon = "utility-color"
    let permissions: [Permission] = []
    let group = UtilityGroup.tool
    let hasTile = false
    var power: UtilitySwitch { ColorSettings.shared.power }

    // Nothing runs until somebody asks.
    func start() {}
    func stop() {}
    func reset() {}
    func settingsView() -> AnyView { AnyView(ColorPickerView()) }
    func panelRow() -> AnyView? { AnyView(ColorPanelRow()) }

    func panelAction() -> PanelAction? {
        PanelAction(id: id, title: "Pick color", symbol: "eyedropper") { ColorPickerModel.shared.pick() }
    }
}
