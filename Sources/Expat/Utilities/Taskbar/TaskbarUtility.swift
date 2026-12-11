import SwiftUI

final class TaskbarUtility: Utility {
    let id = "taskbar"
    let name = "Taskbar"
    let summary = "A bar of open windows on each screen, like Windows"
    let icon = "utility-taskbar"
    let permissions: [Permission] = [.accessibility]
    var power: UtilitySwitch { TaskbarSettings.shared.power }

    private let controller = TaskbarController()

    init() {
        TaskbarSettings.shared.onChange = { [controller] in controller.update($0) }
    }

    func start() { controller.start() }
    func stop() { controller.stop() }
    func reset() { controller.reset() }
    func settingsView() -> AnyView { AnyView(TaskbarView()) }
}
