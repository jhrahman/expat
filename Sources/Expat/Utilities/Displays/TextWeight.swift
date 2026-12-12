import Foundation

/// How heavy macOS draws text, a hidden system preference that many people with low resolution monitors
/// set. Apps pick it up when they next open. What was there before is kept, and can be put back.
enum TextWeight {
    enum Level: Int, CaseIterable, Identifiable {
        case system = -1, off = 0, light = 1, medium = 2, strong = 3
        var id: Int { rawValue }
        var label: String {
            switch self {
            case .system: return "As macOS has it"
            case .off: return "Thinnest"
            case .light: return "Light"
            case .medium: return "Medium"
            case .strong: return "Heavy"
            }
        }
    }

    private static let key = "AppleFontSmoothing" as CFString

    static var current: Level {
        let value = CFPreferencesCopyValue(key, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser,
                                           kCFPreferencesCurrentHost) as? Int
        return value.flatMap(Level.init) ?? .system
    }

    static func set(_ level: Level) {
        CFPreferencesSetValue(key, level == .system ? nil : level.rawValue as CFNumber, kCFPreferencesAnyApplication,
                              kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }
}
