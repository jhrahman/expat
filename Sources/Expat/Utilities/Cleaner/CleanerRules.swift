import Foundation

/// What may be cleaned. Cautious on purpose: anything doubtful is left, or listed unticked.
enum CleanerRules {
    enum Category: String, CaseIterable, Identifiable {
        case caches, logs, developer, leftovers
        var id: String { rawValue }
        var label: String {
            switch self {
            case .caches: return "App caches"
            case .logs: return "Logs and crash reports"
            case .developer: return "Developer caches"
            case .leftovers: return "Left behind by removed apps"
            }
        }
        var detail: String {
            switch self {
            case .caches: return "Apps build these again when they need them"
            case .logs: return "Old diagnostic text"
            case .developer: return "Xcode build folders and npm downloads"
            case .leftovers: return "Check each one: ticked only by you, never cleaned on a schedule"
            }
        }
        /// Safe to clear without being looked at.
        var isRoutine: Bool { self != .leftovers }
    }

    enum Schedule: String, CaseIterable, Identifiable {
        case off, daily, weekly, monthly
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        var interval: TimeInterval? {
            switch self {
            case .off: return nil
            case .daily: return 86_400
            case .weekly: return 7 * 86_400
            case .monthly: return 30 * 86_400
            }
        }
    }

    /// Caches of macOS itself and of Expat are left alone.
    static func mayClearCache(_ name: String) -> Bool {
        let lower = name.lowercased()
        return !lower.hasPrefix("com.apple.") && !lower.hasPrefix("com.hoverfocus") && !lower.hasPrefix(".")
            && !["cloudkit", "familycircle", "passkit", "geoservices", "animoji"].contains(lower)
    }

    /// Untouched for at least `days`; 0 means any age.
    static func isOld(_ modified: Date, days: Int, now: Date) -> Bool {
        now.timeIntervalSince(modified) >= Double(days) * 86_400
    }

    /// The bundle ID a Library item is named after, if it looks like one at all.
    static func bundleID(of file: String) -> String? {
        var name = file
        for suffix in [".plist", ".savedState", ".binarycookies"] where name.hasSuffix(suffix) {
            name = String(name.dropLast(suffix.count))
        }
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        let domains: Set<Substring> = ["com", "org", "io", "net", "dev", "app", "co", "me", "ai", "de", "uk", "fr", "jp", "cn", "in"]
        guard parts.count >= 3, domains.contains(parts[0]), parts.allSatisfy({ !$0.isEmpty }),
              !name.contains(" ") else { return nil }
        return name
    }

    /// Whether nothing installed or running could own it. Anything from the same maker as an installed app
    /// counts as owned, since apps share files with their helpers and sister apps.
    static func isOrphan(_ id: String, installed: Set<String>) -> Bool {
        let id = id.lowercased()
        // Apple's, Expat's, and the Swift toolchain's, which has no app to be found by.
        if ["com.apple.", "com.hoverfocus", "org.swift."].contains(where: id.hasPrefix) { return false }
        let maker = { (value: String) in value.split(separator: ".").prefix(2).joined(separator: ".") }
        return !installed.contains { other in
            let other = other.lowercased()
            return maker(other) == maker(id) || id.hasPrefix(other + ".") || other.hasPrefix(id + ".") || other == id
        }
    }

    static func isDue(last: Date?, schedule: Schedule, now: Date) -> Bool {
        guard let interval = schedule.interval else { return false }
        return last.map { now.timeIntervalSince($0) >= interval } ?? true
    }
}
