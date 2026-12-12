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

    enum Safety: Equatable {
        /// Rebuilt by its owner with nothing lost: ticked.
        case safe
        /// Worth a look first: it may take long to rebuild, or hold something kept on purpose. Never ticked.
        case review
    }

    /// Never offered, whatever the settings: macOS and Expat themselves, secrets, mail and pictures,
    /// virtual machines, downloaded models, package stores that projects link into, and sample libraries.
    static let protected = [
        "com.apple.", "com.hoverfocus", "cloudkit", "familycircle", "passkit", "geoservices", "animoji",
        "1password", "com.agilebits", "bitwarden", "keepass", "lastpass", "dashlane", "enpass", "keychain",
        "docker", "com.utmapp", "parallels", "vmware", "orbstack", "virtualbox",
        "huggingface", "ollama", "lm-studio", "lmstudio", "torch", "whisper",
        "pnpm", "uv", "cargo", "gradle", "maven", "deno", "bun", "cocoapods", "org.swift",
        "ableton", "native-instruments", "com.image-line", "splice",
    ]

    /// Kept unless asked for: rebuilding these takes long, or they hold downloads someone wants offline.
    static let slowToRebuild = [
        "jetbrains", "com.spotify", "google", "mozilla", "com.google.chrome", "com.microsoft.edge", "com.brave",
        "com.adobe", "adobe", "steam", "com.valvesoftware", "com.blizzard", "final cut", "com.blackmagic",
        "homebrew", "yarn", "npm", "go-build", "ms-playwright", "cypress", "electron",
    ]

    private static func matches(_ name: String, _ list: [String]) -> Bool {
        let lower = name.lowercased()
        return list.contains { entry in
            // Short names must be the whole name, so that "uv" does not catch "louvre".
            entry.count < 5 ? lower == entry : lower.contains(entry)
        }
    }

    static func mayClearCache(_ name: String) -> Bool { !name.hasPrefix(".") && !matches(name, protected) }

    /// Unknown names are for the user to judge; a bundle ID says an app owns it and will rebuild it.
    static func safety(of name: String) -> Safety {
        if matches(name, slowToRebuild) { return .review }
        return bundleID(of: name) != nil || ["pip", "node-gyp", "typescript"].contains(name.lowercased()) ? .safe : .review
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
        if matches(id, protected) { return false }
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
