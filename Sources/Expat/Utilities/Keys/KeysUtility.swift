import SwiftUI

final class KeysUtility: Utility {
    let id = "keys"
    let name = "Keyboard"
    let summary = "Cut and paste files in Finder, and a guard for ⌘Q"
    let icon = "utility-keys"
    let permissions: [Permission] = [.accessibility]
    var power: UtilitySwitch { KeysSettings.shared.power }

    private let handler = KeyHandler()

    func start() { handler.start() }
    func stop() { handler.stop() }
    func reset() { handler.reset() }
    func settingsView() -> AnyView { AnyView(KeysView()) }
}
