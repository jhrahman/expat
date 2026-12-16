import Foundation

/// The decisions behind the Keyboard utility, kept free of AppKit and Accessibility so they can be tested.
enum KeysRules {
    struct Mods: OptionSet {
        let rawValue: Int
        static let command = Mods(rawValue: 1), shift = Mods(rawValue: 2), option = Mods(rawValue: 4), control = Mods(rawValue: 8)
    }

    // MARK: - Finder

    enum Finder: Equatable {
        /// ⌘X: copy now, and move at the next ⌘V.
        case cut
        /// ⌘V after a cut: Finder's own Move Item Here.
        case paste
        /// Return: open, as Enter does in Explorer (⌘O).
        case open
        /// F2: rename (Return in Finder).
        case rename
        /// Delete: move to the Trash (⌘⌫).
        case trash
    }

    struct FinderOptions: Equatable {
        var cut = true
        var returnOpens = false
        var f2Renames = false
        var deleteTrashes = false

        var any: Bool { cut || returnOpens || f2Renames || deleteTrashes }
    }

    static let returnKey = 36, enterKey = 76, deleteKey = 51, f2Key = 120

    /// What a key in Finder asks for, if anything. Keys are matched by the character they type, so other
    /// keyboard layouts work. `character` is the key without modifiers, lowercase.
    static func finderAction(keyCode: Int, character: String, mods: Mods, options: FinderOptions) -> Finder? {
        if mods == [.command] {
            if options.cut, character == "x" { return .cut }
            if options.cut, character == "v" { return .paste }
            return nil
        }
        guard mods.isEmpty else { return nil }
        if options.returnOpens, keyCode == returnKey || keyCode == enterKey { return .open }
        if options.f2Renames, keyCode == f2Key { return .rename }
        if options.deleteTrashes, keyCode == deleteKey { return .trash }
        return nil
    }

    /// Roles where a key means text, not files: renaming, searching, the path bar.
    static func isTextRole(role: String?, subrole: String?) -> Bool {
        if subrole == "AXSearchField" { return true }
        return ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role ?? "")
    }

    /// A cut is still waiting if nothing has been copied since: the pasteboard's change count is the one
    /// recorded just after the copy the cut made.
    static func cutIsPending(mark: Int?, pasteboardCount: Int) -> Bool { mark == pasteboardCount }

    // MARK: - Quit Guard

    enum QuitMode: String, CaseIterable, Identifiable {
        case hold, twice
        var id: String { rawValue }
        var label: String { self == .hold ? "Hold" : "Press twice" }
    }

    /// Whether a key press is ⌘Q on its own.
    static func isQuit(character: String, mods: Mods) -> Bool { mods == [.command] && character == "q" }

    struct QuitGuard: Equatable {
        enum Output: Equatable {
            /// Not ours: let the key through.
            case pass
            /// Swallow it, nothing else.
            case swallow
            /// Swallow it, and start counting the hold.
            case startHold
            /// Swallow it and say it has to be pressed again.
            case askAgain
            /// The key was let go too soon.
            case cancelHold
            /// Go ahead and quit.
            case quit
        }

        static let window: TimeInterval = 1.0
        private(set) var holding = false
        private var last: (pid: Int32, at: TimeInterval)?

        static func == (a: QuitGuard, b: QuitGuard) -> Bool { a.holding == b.holding && a.last?.pid == b.last?.pid && a.last?.at == b.last?.at }

        mutating func press(pid: Int32, now: TimeInterval, mode: QuitMode, isRepeat: Bool) -> Output {
            if isRepeat { return .swallow }
            switch mode {
            case .hold:
                guard !holding else { return .swallow }
                holding = true
                return .startHold
            case .twice:
                if let last, last.pid == pid, now - last.at <= Self.window {
                    self.last = nil
                    return .pass
                }
                last = (pid, now)
                return .askAgain
            }
        }

        /// Q or ⌘ was let go.
        mutating func release() -> Output {
            guard holding else { return .pass }
            holding = false
            return .cancelHold
        }

        /// The hold time is up.
        mutating func holdElapsed() -> Output {
            guard holding else { return .pass }
            holding = false
            return .quit
        }

        /// The app in front changed, so a half-made choice is dropped.
        mutating func reset() {
            holding = false
            last = nil
        }
    }
}
