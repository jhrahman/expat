import Foundation

enum MixerRules {
    /// 400%, +12 dB.
    static let boostLimit = 4.0
    /// Where 100% sits on a slider that also boosts.
    static let unity = 0.667
    /// Moving within this of 100% lands on it.
    static let detent = 0.02

    /// At full volume and not muted, an app is left completely alone.
    static func needsTap(volume: Double, muted: Bool, loudness: Bool) -> Bool { muted || loudness || abs(volume - 1) > 0.005 }

    /// The gain to apply.
    static func gain(volume: Double, muted: Bool, boost: Bool) -> Float {
        muted ? 0 : Float(min(max(volume, 0), boost ? boostLimit : 1))
    }

    /// A slider position (0 to 1) as a volume, the way ears hear it: below 100% on a cubic curve, above
    /// it in even steps of decibels up to +12 dB.
    static func volume(at position: Double, boost: Bool) -> Double {
        let full = boost ? unity : 1
        let p = min(max(position, 0), 1)
        if abs(p - full) < detent { return 1 }
        if p < full { return pow(p / full, 3) }
        return pow(10, (p - full) / (1 - full) * 12.041 / 20)
    }

    static func position(of volume: Double, boost: Bool) -> Double {
        let full = boost ? unity : 1
        let v = min(max(volume, 0), boost ? boostLimit : 1)
        if v <= 1 { return pow(v, 1.0 / 3) * full }
        return full + log10(v) * 20 / 12.041 * (1 - full)
    }

    struct Listed: Equatable {
        let id: String
        let name: String
        let playing: Bool
    }

    /// Favorites first in their own order, then what is playing, then the rest by name.
    static func ordered(_ apps: [Listed], pinned: [String]) -> [Listed] {
        apps.sorted { a, b in
            let x = pinned.firstIndex(of: a.id), y = pinned.firstIndex(of: b.id)
            if let x, let y { return x < y }
            if (x == nil) != (y == nil) { return x != nil }
            if a.playing != b.playing { return a.playing }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }
}
