import Foundation

/// What goes into a settings file, and how a file is read back. Free of any window so it can be tested.
enum SettingsTransferRules {
    static let format = 1

    /// The app's own choices, and Hover Focus's, which keep the names they had in 0.1.0.
    static let appKeys: Set<String> = ["startHidden", "showMenuIcon", "showDockIcon", "appearance", "updates.automatic",
                                       "enabled", "delayMs", "raiseOnFocus"]
    /// Memory of what happened on this Mac, not choices: a new Mac starts without it.
    static let state: Set<String> = ["updates.lastCheck", "updates.lastNotice", "updates.skipped", "cleaner.lastRun", "cleaner.lastResult", "keepAwake.until",
                                     "displays.seen", "displays.dimmed", "colorPicker.history", "network.usage"]

    /// `utilityIDs` are the ids of every utility: each owns the keys that start with its id and a dot.
    static func isExportable(_ key: String, utilityIDs: [String]) -> Bool {
        if state.contains(key) { return false }
        if appKeys.contains(key) { return true }
        return utilityIDs.contains { key.hasPrefix($0 + ".") }
    }

    static func exported(_ all: [String: Any], utilityIDs: [String]) -> [String: Any] {
        all.filter { isExportable($0.key, utilityIDs: utilityIDs) }
    }

    static func document(settings: [String: Any], app version: String, date: Date = Date()) throws -> Data {
        let file: [String: Any] = ["format": format, "app": version, "exported": date, "settings": settings]
        return try PropertyListSerialization.data(fromPropertyList: file, format: .xml, options: 0)
    }

    enum ReadError: Error, Equatable {
        case notASettingsFile
        case newerFormat
    }

    struct Contents {
        let settings: [String: Any]
        let app: String
        let date: Date?
    }

    /// Reads a file and keeps only what a settings file may hold, so a file cannot set anything else.
    static func read(_ data: Data, utilityIDs: [String]) throws -> Contents {
        guard let file = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
              let format = file["format"] as? Int, let settings = file["settings"] as? [String: Any] else {
            throw ReadError.notASettingsFile
        }
        guard format <= Self.format else { throw ReadError.newerFormat }
        return Contents(settings: exported(settings, utilityIDs: utilityIDs), app: file["app"] as? String ?? "",
                        date: file["exported"] as? Date)
    }

    /// Choices this Mac has that the file does not: they go back to their defaults.
    static func staleKeys(current: [String: Any], incoming: [String: Any], utilityIDs: [String]) -> [String] {
        current.keys.filter { isExportable($0, utilityIDs: utilityIDs) && incoming[$0] == nil }.sorted()
    }
}
