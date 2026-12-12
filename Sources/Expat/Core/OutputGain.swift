import Foundation

/// A level for everything played, for outputs macOS cannot turn down itself. Whoever replays sound
/// multiplies by it. Main thread.
enum OutputGain {
    static let changed = Notification.Name("expat.audio.gain")
    static var value: Float = 1 {
        didSet { if value != oldValue { NotificationCenter.default.post(name: changed, object: nil) } }
    }
}
