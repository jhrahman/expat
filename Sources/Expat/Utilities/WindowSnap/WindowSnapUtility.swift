import SwiftUI

final class WindowSnapUtility: Utility {
    let id = "snap"
    let name = "Window Snap"
    let summary = "Snap windows to edges, corners and keys, like Windows"
    let icon = "utility-snap"
    let permissions: [Permission] = [.accessibility]
    var power: UtilitySwitch { WindowSnapSettings.shared.power }

    private let snapper = WindowSnapper()

    func start() { snapper.start() }
    func stop() { snapper.stop() }
    func reset() { snapper.reset() }
    func settingsView() -> AnyView { AnyView(WindowSnapView()) }
}
