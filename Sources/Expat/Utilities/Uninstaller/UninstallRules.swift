import Foundation

/// What belongs to an app, and which apps may not be removed. Pure, so it can be tested.
enum UninstallRules {
    enum Match: Equatable {
        /// Carries the app's bundle ID.
        case identifier
        /// Only has the app's name: offered, but not ticked.
        case name
    }

    /// Part of macOS, from Apple, or Expat itself.
    static func isProtected(bundleID: String, path: String) -> Bool {
        bundleID.hasPrefix("com.apple.") || bundleID.hasPrefix("com.hoverfocus.app") || path.hasPrefix("/System/")
    }

    /// An ID too short or without parts would match half the Library.
    static func isUsable(_ bundleID: String) -> Bool {
        bundleID.count >= 5 && bundleID.split(separator: ".").count >= 2
    }

    /// `others` are the IDs of the other installed apps: what belongs to one of them is left alone,
    /// so removing "com.x.app" keeps the files of "com.x.app.beta".
    static func match(_ file: String, bundleID: String, appName: String, others: [String],
                      shared: Bool = false, byName: Bool = false) -> Match? {
        let item = file.lowercased(), id = bundleID.lowercased()
        // Group containers put a team ID or "group." in front.
        func belongs(to id: String) -> Bool {
            item == id || item.hasPrefix(id + ".") || (shared && (item.hasSuffix("." + id) || item.contains("." + id + ".")))
        }
        if isUsable(bundleID) && belongs(to: id) {
            let closer = others.map { $0.lowercased() }.contains { $0.count > id.count && belongs(to: $0) }
            return closer ? nil : .identifier
        }
        if byName && !appName.isEmpty && item == appName.lowercased() { return .name }
        return nil
    }
}
