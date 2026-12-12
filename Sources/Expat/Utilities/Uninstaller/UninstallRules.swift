import Foundation

/// What belongs to an app, and which apps may not be removed. Pure, so it can be tested.
enum UninstallRules {
    /// How sure Expat is that a file is the app's. Only certain ones are ticked.
    enum Confidence: Int, Comparable {
        case certain, likely, possible
        static func < (a: Confidence, b: Confidence) -> Bool { a.rawValue < b.rawValue }
        var label: String { self == .certain ? "Certain" : self == .likely ? "Likely" : "Possible" }
    }

    struct Match: Equatable {
        let confidence: Confidence
        /// Shown beside the file, so the user can judge.
        let reason: String
    }

    /// What is known about the app being removed.
    struct App {
        var bundleID: String
        var name: String
        /// Helpers, extensions and login items inside the bundle.
        var parts: [String] = []
        /// Containers shared between the app and its parts, from its signature.
        var groups: [String] = []
        /// Its developer's team, from the signature.
        var team: String?
    }

    /// Another installed app, whose files are to be left alone.
    struct Other {
        var bundleID: String
        var groups: [String] = []
    }

    /// Part of macOS, from Apple, or Expat itself.
    static func isProtected(bundleID: String, path: String) -> Bool {
        bundleID.hasPrefix("com.apple.") || bundleID.hasPrefix("com.hoverfocus.app") || path.hasPrefix("/System/")
    }

    /// An ID too short or without parts would match half the Library.
    static func isUsable(_ bundleID: String) -> Bool {
        bundleID.count >= 5 && bundleID.split(separator: ".").count >= 2
    }

    private static func belongs(_ item: String, to id: String, shared: Bool) -> Bool {
        // Group containers put a team ID or "group." in front.
        item == id || item.hasPrefix(id + ".") || (shared && (item.hasSuffix("." + id) || item.contains("." + id + ".")))
    }

    /// The same maker: the first two parts of a bundle ID.
    static func maker(_ id: String) -> String { id.lowercased().split(separator: ".").prefix(2).joined(separator: ".") }

    /// - shared: the item is in Group Containers.
    /// - byName: a folder here with just the app's name is worth offering.
    static func match(_ file: String, app: App, others: [Other], shared: Bool = false, byName: Bool = false) -> Match? {
        let item = file.lowercased(), id = app.bundleID.lowercased()
        let otherIDs = others.map { $0.bundleID.lowercased() }
        /// Something of another installed app with a longer, closer ID stays with it.
        func closer(than id: String) -> Bool { otherIDs.contains { $0.count > id.count && belongs(item, to: $0, shared: shared) } }

        if shared, app.groups.contains(where: { $0.lowercased() == item }) {
            let wanted = others.contains { $0.groups.contains { $0.lowercased() == item } }
            return wanted ? nil : Match(confidence: .certain, reason: "A container the app's signature names")
        }
        if isUsable(app.bundleID) {
            let exact = [id, id + ".plist", id + ".savedstate", id + ".binarycookies"]
            if exact.contains(item) && !closer(than: id) { return Match(confidence: .certain, reason: "Named with the app's identifier") }
            if let part = app.parts.map({ $0.lowercased() }).first(where: { isUsable($0) && belongs(item, to: $0, shared: shared) }),
               !closer(than: part) {
                return Match(confidence: .certain, reason: "Belongs to a helper inside the app")
            }
            if belongs(item, to: id, shared: shared) && !closer(than: id) {
                // A longer name may be a sister product that was removed, or never a separate app.
                return Match(confidence: shared ? .certain : .likely, reason: "Starts with the app's identifier")
            }
        }
        if byName && !app.name.isEmpty && item == app.name.lowercased() {
            // Makers name shared folders after their products; with a sister app installed, leave it.
            let sister = otherIDs.contains { maker($0) == maker(id) }
            return sister ? nil : Match(confidence: .possible, reason: "Only the name matches: check it")
        }
        return nil
    }
}
