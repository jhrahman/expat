import Foundation

/// Everything the scroll handler needs, copied out so it can be read on the tap's thread.
struct ScrollConfig: Equatable {
    var smooth = true
    var reverseVertical = false
    var reverseHorizontal = false
    var reverseTrackpad = false
    var step = 20.0
    var speed = 2.4
    var duration = 3.4
    var fastKey = ScrollRules.Key.option
    var horizontalKey = ScrollRules.Key.shift
    var rawKey = ScrollRules.Key.command
    /// Bundle IDs.
    var excluded: [String] = []
}

final class ScrollSettings: ObservableObject {
    static let shared = ScrollSettings()

    static let stepRange = 1.0...100.0
    static let speedRange = 0.1...10.0
    static let durationRange = 1.0...5.0

    private let defaults: UserDefaults
    let power: UtilitySwitch
    /// Called after any change, so it applies at once.
    var onChange: ((ScrollConfig) -> Void)?

    @Published var config: ScrollConfig {
        didSet {
            guard config != oldValue else { return }
            save()
            onChange?(config)
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        power = UtilitySwitch(key: "scroll.enabled", default: false, defaults: defaults)
        let fresh = ScrollConfig()
        defaults.register(defaults: [
            "scroll.smooth": fresh.smooth, "scroll.reverseVertical": fresh.reverseVertical,
            "scroll.reverseHorizontal": fresh.reverseHorizontal, "scroll.reverseTrackpad": fresh.reverseTrackpad,
            "scroll.step": fresh.step, "scroll.speed": fresh.speed, "scroll.duration": fresh.duration,
            "scroll.fastKey": fresh.fastKey.rawValue, "scroll.horizontalKey": fresh.horizontalKey.rawValue,
            "scroll.rawKey": fresh.rawKey.rawValue, "scroll.excluded": fresh.excluded,
        ])
        func number(_ key: String, _ range: ClosedRange<Double>) -> Double {
            min(max(defaults.double(forKey: key), range.lowerBound), range.upperBound)
        }
        func key(_ name: String) -> ScrollRules.Key { ScrollRules.Key(rawValue: defaults.string(forKey: name) ?? "") ?? .none }
        config = ScrollConfig(
            smooth: defaults.bool(forKey: "scroll.smooth"),
            reverseVertical: defaults.bool(forKey: "scroll.reverseVertical"),
            reverseHorizontal: defaults.bool(forKey: "scroll.reverseHorizontal"),
            reverseTrackpad: defaults.bool(forKey: "scroll.reverseTrackpad"),
            step: number("scroll.step", Self.stepRange), speed: number("scroll.speed", Self.speedRange),
            duration: number("scroll.duration", Self.durationRange),
            fastKey: key("scroll.fastKey"), horizontalKey: key("scroll.horizontalKey"), rawKey: key("scroll.rawKey"),
            excluded: defaults.stringArray(forKey: "scroll.excluded") ?? [])
    }

    /// Step, Speed and Duration only.
    func resetFeel() {
        let fresh = ScrollConfig()
        var new = config
        (new.step, new.speed, new.duration) = (fresh.step, fresh.speed, fresh.duration)
        config = new
    }

    private func save() {
        defaults.set(config.smooth, forKey: "scroll.smooth")
        defaults.set(config.reverseVertical, forKey: "scroll.reverseVertical")
        defaults.set(config.reverseHorizontal, forKey: "scroll.reverseHorizontal")
        defaults.set(config.reverseTrackpad, forKey: "scroll.reverseTrackpad")
        defaults.set(config.step, forKey: "scroll.step")
        defaults.set(config.speed, forKey: "scroll.speed")
        defaults.set(config.duration, forKey: "scroll.duration")
        defaults.set(config.fastKey.rawValue, forKey: "scroll.fastKey")
        defaults.set(config.horizontalKey.rawValue, forKey: "scroll.horizontalKey")
        defaults.set(config.rawKey.rawValue, forKey: "scroll.rawKey")
        defaults.set(config.excluded, forKey: "scroll.excluded")
    }
}
