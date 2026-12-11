import SwiftUI

final class ScrollingUtility: Utility {
    let id = "scroll"
    let name = "Scrolling"
    let summary = "Smooth wheel scrolling, in the direction you like"
    let icon = "utility-scroll"
    let permissions: [Permission] = [.accessibility]
    var power: UtilitySwitch { ScrollSettings.shared.power }

    private let scroller = Scroller()

    init() {
        let settings = ScrollSettings.shared
        scroller.update(settings.config)
        settings.onChange = { [scroller] in scroller.update($0) }
    }

    func start() { scroller.start() }
    func stop() { scroller.stop() }
    func reset() { scroller.reset() }
    func settingsView() -> AnyView { AnyView(ScrollingView()) }
}
