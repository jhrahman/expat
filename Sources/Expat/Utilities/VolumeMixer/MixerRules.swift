import Foundation

enum MixerRules {
    static let boostLimit = 2.0

    /// At full volume and not muted, an app is left completely alone.
    static func needsTap(volume: Double, muted: Bool) -> Bool { muted || abs(volume - 1) > 0.005 }

    /// The gain to apply.
    static func gain(volume: Double, muted: Bool, boost: Bool) -> Float {
        muted ? 0 : Float(min(max(volume, 0), boost ? boostLimit : 1))
    }

    /// Louder than full is folded back smoothly near the top instead of being clipped off.
    static func limited(_ sample: Float) -> Float {
        let knee: Float = 0.8
        let size = abs(sample)
        guard size > knee else { return sample }
        let folded = knee + (1 - knee) * tanhf((size - knee) / (1 - knee))
        return sample < 0 ? -folded : folded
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
