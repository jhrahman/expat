import CoreGraphics
import Foundation

/// The decisions behind the window switcher, kept free of AppKit so they can be tested: which windows are
/// offered and in what order, and what each key does while the switcher is open.
enum SwitcherRules {
    struct Entry: Equatable {
        let id: CGWindowID
        let pid: pid_t
        let bundleID: String?
        let appName: String
        var title: String
        /// CG coordinates.
        let frame: CGRect
        let minimized: Bool
        let appHidden: Bool
    }

    /// Most recently used first, like Alt+Tab. Windows never focused since the switcher started follow in the
    /// order they are stacked on screen, then the rest. Minimized windows and windows of hidden apps come last.
    static func ordered(_ entries: [Entry], recent: [CGWindowID], front: [CGWindowID]) -> [Entry] {
        let recentRank = Dictionary(recent.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let frontRank = Dictionary(front.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        func rank(_ index: Int, _ entry: Entry) -> Int {
            if let r = recentRank[entry.id] { return r }
            if let f = frontRank[entry.id] { return 1_000 + f }
            return 100_000 + index
        }
        return entries.enumerated()
            .map { (away: $1.minimized || $1.appHidden ? 1 : 0, rank: rank($0, $1), entry: $1) }
            .sorted { ($0.away, $0.rank) < ($1.away, $1.rank) }
            .map(\.entry)
    }

    /// What the switcher offers: no minimized windows if they are not wanted, none of the left-out apps, and,
    /// if a display is given, only the windows that are mostly on it.
    static func offered(_ entries: [Entry], includeMinimized: Bool, excluded: Set<String>, display: CGRect?) -> [Entry] {
        entries.filter { entry in
            if entry.minimized && !includeMinimized { return false }
            if let bundle = entry.bundleID, excluded.contains(bundle) { return false }
            if let display {
                let overlap = display.intersection(entry.frame)
                return !overlap.isNull && overlap.width * overlap.height >= entry.frame.width * entry.frame.height / 2
            }
            return true
        }
    }

    /// Which display (1, 2, ...) each window is mostly on, but only when the windows are spread over more than
    /// one: with a single display a badge would say nothing.
    static func displayBadges(_ frames: [CGRect], displays: [CGRect]) -> [Int?] {
        let numbers = frames.map { frame -> Int? in
            var best: (index: Int, area: CGFloat)?
            for (index, display) in displays.enumerated() {
                let overlap = display.intersection(frame)
                let area = overlap.isNull ? 0 : overlap.width * overlap.height
                if area > (best?.area ?? 0) { best = (index, area) }
            }
            return best.map { $0.index + 1 }
        }
        return Set(numbers.compactMap { $0 }).count > 1 ? numbers : frames.map { _ in nil }
    }

    /// The recently used list after `focused` took the focus: it goes first, closed windows are dropped.
    static func touched(_ recent: [CGWindowID], focused: CGWindowID?, alive: Set<CGWindowID>, limit: Int = 60) -> [CGWindowID] {
        var list = recent.filter { alive.contains($0) && $0 != focused }
        if let focused, alive.contains(focused) { list.insert(focused, at: 0) }
        return Array(list.prefix(limit))
    }

    /// One session of the switcher, from the key press to the release.
    struct Session: Equatable {
        enum Phase: Equatable { case idle, waiting, shown }
        enum Input: Equatable {
            case start(count: Int, backwards: Bool)
            case next, previous
            /// The modifier was let go.
            case release
            case escape
            /// The short wait before the panel appears is over.
            case timer
            case hover(Int)
            case click(Int)
        }
        enum Output: Equatable {
            case none
            case show(Int)
            case move(Int)
            case commit(Int)
            case cancel
        }

        private(set) var phase = Phase.idle
        private(set) var selection = 0
        private var count = 0

        /// A quick tap and release switches to the previous window with nothing shown; the panel only appears
        /// if the key is held (`timer`) or Tab is pressed again.
        mutating func handle(_ input: Input) -> Output {
            switch (phase, input) {
            case (.idle, .start(let n, let backwards)):
                guard n > 0 else { return .none }
                count = n
                selection = backwards ? n - 1 : min(1, n - 1)
                phase = .waiting
                return .none
            case (.waiting, .timer):
                phase = .shown
                return .show(selection)
            case (.waiting, .next), (.waiting, .previous):
                selection = step(input == .next ? 1 : -1)
                phase = .shown
                return .show(selection)
            case (.shown, .next), (.shown, .previous):
                selection = step(input == .next ? 1 : -1)
                return .move(selection)
            case (.waiting, .release), (.shown, .release):
                phase = .idle
                return .commit(selection)
            case (.waiting, .escape), (.shown, .escape):
                phase = .idle
                return .cancel
            case (.shown, .hover(let index)):
                guard index >= 0, index < count, index != selection else { return .none }
                selection = index
                return .move(index)
            case (.shown, .click(let index)):
                guard index >= 0, index < count else { return .none }
                phase = .idle
                return .commit(index)
            default:
                return .none
            }
        }

        private func step(_ by: Int) -> Int { ((selection + by) % count + count) % count }
    }
}
