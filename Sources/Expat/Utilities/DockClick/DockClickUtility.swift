import SwiftUI

final class DockClickUtility: Utility {
    let id = "dock"
    let name = "Dock Click"
    let summary = "Click the active app in the Dock to minimize it"
    let icon = "utility-dock"
    let permissions: [Permission] = [.accessibility]
    var power: UtilitySwitch { DockClickSettings.shared.power }

    private let clicker = DockClicker()

    func start() { clicker.start() }
    func stop() { clicker.stop() }
    func reset() { clicker.reset() }
    func settingsView() -> AnyView { AnyView(DockClickView()) }
}
