import Foundation

/// Which apps Quit on Close may quit, and when. Pure, so it can be tested.
enum QuitRules {
    enum Mode: String, CaseIterable, Identifiable {
        case chosen, allExcept
        var id: String { rawValue }
        var label: String { self == .chosen ? "Chosen apps" : "All but chosen" }
    }

    /// Part of macOS or of Expat: quitting these would break something.
    static let protected: Set<String> = [
        "com.apple.finder", "com.apple.dock", "com.apple.systemuiserver", "com.apple.loginwindow",
        "com.hoverfocus.app", "com.hoverfocus.app.dev",
    ]

    static func isTarget(_ bundleID: String?, mode: Mode, apps: [String], probesOnly: Bool) -> Bool {
        guard let bundleID, !protected.contains(bundleID) else { return false }
        // Test builds act on their own probe apps only, so a test run never quits one of the user's. And an
        // installed Expat leaves them to the test.
        let probe = bundleID.hasPrefix("com.hoverfocus.probe.")
        if probesOnly != probe { return false }
        return mode == .chosen ? apps.contains(bundleID) : !apps.contains(bundleID)
    }

    /// A window the window list still knows about, for the question of whether it is on another desktop.
    struct ListedWindow {
        let layer: Int
        let alpha: Double
        let size: CGSize
        let onScreen: Bool
        /// nil when macOS cannot say.
        let spaces: [UInt64]?
    }

    /// Whether the window list shows a window that Accessibility did not: one still on screen, or one on
    /// another desktop (or full screen), which Accessibility leaves out. When in doubt the app stays.
    static func hasOtherWindow(_ windows: [ListedWindow], visible: Set<UInt64>?) -> Bool {
        windows.contains { window in
            guard window.layer == 0, window.alpha > 0, window.size.width >= 100, window.size.height >= 80 else { return false }
            if window.onScreen { return true }
            guard let spaces = window.spaces, let visible else { return true }
            return !spaces.isEmpty && visible.isDisjoint(with: spaces)
        }
    }

    /// Where the close, minimize and zoom buttons are. A click here is worth a look afterwards, for apps
    /// which hide their window without saying so.
    static func isWindowButtons(_ point: CGPoint, window: CGRect) -> Bool {
        CGRect(x: window.minX, y: window.minY, width: 80, height: 52).contains(point)
    }
}
