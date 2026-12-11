import Foundation

/// Hover focus preferences. The key names date from HoverFocus 0.1.0 and must not change.
final class HoverFocusSettings: ObservableObject {
    static let shared = HoverFocusSettings()

    enum Delay: Int, CaseIterable, Identifiable {
        case instant = 0, ms100 = 100, ms250 = 250, ms500 = 500, ms1000 = 1000
        var id: Int { rawValue }
        var label: String { self == .instant ? "Instant" : "\(rawValue) ms" }
        var seconds: TimeInterval { TimeInterval(rawValue) / 1000 }
    }

    private let defaults: UserDefaults
    let power: UtilitySwitch

    @Published var delay: Delay { didSet { defaults.set(delay.rawValue, forKey: "delayMs") } }
    @Published var raiseOnFocus: Bool { didSet { defaults.set(raiseOnFocus, forKey: "raiseOnFocus") } }

    /// Off: the delay counts from entering a window. On: it starts over while the pointer is still moving.
    @Published var waitForRest: Bool { didSet { defaults.set(waitForRest, forKey: "hover.waitForRest") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        power = UtilitySwitch(key: "enabled", default: true, defaults: defaults)
        defaults.register(defaults: ["delayMs": 250, "raiseOnFocus": false, "hover.waitForRest": false])
        delay = Delay(rawValue: defaults.integer(forKey: "delayMs")) ?? .ms250
        raiseOnFocus = defaults.bool(forKey: "raiseOnFocus")
        waitForRest = defaults.bool(forKey: "hover.waitForRest")
    }
}
