import SwiftUI

final class QuitOnCloseUtility: Utility {
    let id = "quitOnClose"
    let name = "Quit on Close"
    let summary = "Closing an app's last window quits it, like Windows"
    let icon = "utility-quit"
    let permissions: [Permission] = [.accessibility]
    var power: UtilitySwitch { QuitSettings.shared.power }

    private let watcher = QuitWatcher()

    func start() { watcher.start() }
    func stop() { watcher.stop() }
    func reset() { watcher.reset() }
    func settingsView() -> AnyView { AnyView(QuitOnCloseView()) }
}
