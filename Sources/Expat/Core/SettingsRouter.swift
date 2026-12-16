import Cocoa

/// Which settings tab is shown, so anything can open a particular one without knowing about the window.
final class SettingsRouter: ObservableObject {
    static let shared = SettingsRouter()
    static let general = "general"

    static let updatesAnchor = "updates-card"

    @Published var selection = SettingsRouter.general
    /// An anchor the open page should scroll to, taken by the settings view once it has.
    @Published var scrollTo: String?
    /// Set by the app: opens the settings window, on the given tab if there is one.
    var open: (String?) -> Void = { _ in }
    /// Set by the app: closes the menu bar panel, before something that needs the screen.
    var closePanel: () -> Void = {}
    /// Set by the app: something in the panel is about to change the screen under it, so the panel should
    /// keep the pointer where it is on itself.
    var holdPointer: () -> Void = {}
    /// Set by the app: opens the menu bar panel on a utility's tab, under the given menu bar button.
    var showPanel: (String, NSView?) -> Void = { _, _ in }

    /// Opens General, scrolled to the updates card.
    func openUpdates() {
        scrollTo = Self.updatesAnchor
        open(Self.general)
    }
}
