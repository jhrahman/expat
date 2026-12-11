import SwiftUI

final class WindowSnapUtility: Utility {
    let id = "snap"
    let name = "Window Snap"
    let summary = "Drag a window to the top to fill that display"
    let icon = "utility-snap"
    let permissions: [Permission] = [.accessibility]
    var power: UtilitySwitch { WindowSnapSettings.shared.power }

    private let snapper = WindowSnapper()

    func start() { snapper.start() }
    func stop() { snapper.stop() }
    func reset() { snapper.reset() }
    func settingsView() -> AnyView { AnyView(WindowSnapView()) }
}
