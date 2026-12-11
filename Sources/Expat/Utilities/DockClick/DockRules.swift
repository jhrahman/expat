import Cocoa

/// The decisions behind Dock Click, kept free of Accessibility so they can be tested.
enum DockRules {
    enum Action: Equatable { case nothing, minimize, restore }

    /// Decided from the state at mouse down, before the Dock has activated anything.
    static func action(isFrontmost: Bool, isExcluded: Bool, visibleWindows: Int, hasFullScreen: Bool,
                       minimizedByUs: Int) -> Action {
        guard !isExcluded, !hasFullScreen else { return .nothing }
        // Windows we put away come back, even if focus has since moved elsewhere.
        if visibleWindows == 0 { return minimizedByUs > 0 ? .restore : .nothing }
        // Switching to an app that is showing is the Dock's business.
        return isFrontmost ? .minimize : .nothing
    }

    /// The Dock only lives along the bottom or a side, so clicks elsewhere need not be looked into.
    /// Generous enough for the largest magnified icons.
    static let edgeBand: CGFloat = 200

    static func mayBeInDock(_ point: CGPoint, displays: [Display]) -> Bool {
        displays.contains {
            let f = $0.frame
            return f.insetBy(dx: -1, dy: -1).contains(point)
                && (point.y > f.maxY - edgeBand || point.x < f.minX + edgeBand || point.x > f.maxX - edgeBand)
        }
    }

    /// Whether a Dock item and a running app are the same one. macOS runs a downloaded app that was never
    /// moved from a hidden "translocated" copy, so there the paths differ but the app's folder name matches.
    static func isSameApp(dockItem: String, running: String) -> Bool {
        if dockItem == running { return true }
        return running.contains("/AppTranslocation/")
            && (dockItem as NSString).lastPathComponent == (running as NSString).lastPathComponent
    }

    static let longPress: TimeInterval = 0.4
    static let slop: CGFloat = 5

    /// Not a modified click, a long press (which opens the Dock menu) or a drag of the icon.
    static func isPlainClick(modifiers: NSEvent.ModifierFlags, duration: TimeInterval, from: CGPoint, to: CGPoint) -> Bool {
        modifiers.intersection([.command, .option, .control, .shift]).isEmpty
            && duration < longPress && hypot(to.x - from.x, to.y - from.y) <= slop
    }
}
