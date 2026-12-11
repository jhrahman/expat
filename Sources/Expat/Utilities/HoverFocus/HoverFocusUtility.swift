import SwiftUI

final class HoverFocusUtility: Utility {
    let id = "hover"
    let name = "Hover Focus"
    let summary = "Rest the pointer on a window to focus it"
    let icon = "utility-hover"
    let permissions: [Permission] = [.accessibility]
    var power: UtilitySwitch { HoverFocusSettings.shared.power }

    private let monitor = HoverMonitor()

    func start() { monitor.start() }
    func stop() { monitor.stop() }
    func reset() { monitor.reset() }
    func settingsView() -> AnyView { AnyView(HoverFocusView()) }
}
