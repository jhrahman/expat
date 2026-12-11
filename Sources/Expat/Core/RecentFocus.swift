import Foundation

/// Focus can move on while the pointer is still on its way to something to click (focus-follows-mouse tools
/// do this). These rules say whether what was left behind should still count as focused. `ID` is an app or a window.
struct RecentFocus<ID: Hashable> {
    /// What has focus and since when, and what the user last really left.
    private(set) var current: (id: ID, since: TimeInterval)?
    private(set) var left: (id: ID, at: TimeInterval)?

    mutating func focused(_ id: ID, at time: TimeInterval, lastClick: TimeInterval) {
        guard id != current?.id else { return }
        if let current, RecentFocusRules.wasInUse(frontFor: time - current.since, clickedSince: lastClick >= current.since - 0.5) {
            left = (current.id, time)
        }
        current = (id, time)
    }

    mutating func forget() { left = nil }
}

enum RecentFocusRules {
    static let grace: TimeInterval = 2.5

    /// Something only passed through does not replace what the user was really using.
    static func wasInUse(frontFor: TimeInterval, clickedSince: Bool) -> Bool {
        frontFor >= grace || clickedSince
    }

    /// Only if the user did nothing to move away: no click elsewhere, no key press (such as Command-Tab),
    /// and the window is still uncovered.
    static func stillActive(leftAgo: TimeInterval, lastKeyAgo: TimeInterval, clickedElsewhere: Bool, uncovered: Bool) -> Bool {
        leftAgo < grace && lastKeyAgo > leftAgo + 0.3 && !clickedElsewhere && uncovered
    }
}
