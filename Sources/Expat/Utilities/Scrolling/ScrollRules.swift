import CoreGraphics
import Foundation

/// The decisions behind Scrolling, kept free of event taps so they can be tested.
/// Distances are in points; x is horizontal and y vertical, with the sign macOS puts in the event.
enum ScrollRules {
    enum Device: Equatable {
        /// A wheel that moves in notches. This is what gets smoothed.
        case wheel
        /// A wheel whose driver already sends fine-grained deltas. Reversed, but not smoothed twice.
        case smoothWheel
        /// A trackpad or Magic Mouse.
        case trackpad
    }

    /// By what the event says, not by brand. Touch surfaces report a gesture or momentum phase; wheels never do.
    static func device(isContinuous: Bool, scrollPhase: Int64, momentumPhase: Int64) -> Device {
        if scrollPhase != 0 || momentumPhase != 0 { return .trackpad }
        return isContinuous ? .smoothWheel : .wheel
    }

    /// A modifier held while scrolling. Read from the scroll event, so the keyboard is never watched.
    enum Key: String, CaseIterable, Identifiable {
        case none, option, shift, command, control
        var id: String { rawValue }

        var flag: CGEventFlags {
            switch self {
            case .none: return []
            case .option: return .maskAlternate
            case .shift: return .maskShift
            case .command: return .maskCommand
            case .control: return .maskControl
            }
        }

        func isHeld(_ flags: CGEventFlags) -> Bool { self != .none && flags.contains(flag) }
    }

    /// The sideways key turns vertical scrolling horizontal. macOS already does this itself for Shift on some
    /// mice, in which case there is nothing left to turn.
    static func turned(_ delta: CGVector, horizontal: Bool) -> CGVector {
        horizontal && delta.dx == 0 ? CGVector(dx: delta.dy, dy: 0) : delta
    }

    static func reversed(_ delta: CGVector, horizontal: Bool, vertical: Bool) -> CGVector {
        CGVector(dx: horizontal ? -delta.dx : delta.dx, dy: vertical ? -delta.dy : delta.dy)
    }

    static let fastFactor = 4.0

    /// How far one wheel notch travels: at least `step`, times `speed`.
    static func distance(_ delta: Double, step: Double, speed: Double, fast: Bool) -> Double {
        guard delta != 0 else { return 0 }
        return max(abs(delta), step) * speed * (fast ? fastFactor : 1) * (delta < 0 ? -1 : 1)
    }

    /// The glide's time constant in seconds. 95% of the distance is covered after three of these.
    static func timeConstant(duration: Double) -> Double { duration * 0.045 }

    /// How far the pointer may drift from where the last notch arrived before the rest of the glide is dropped.
    static let driftLimit: CGFloat = 12

    /// A glide belongs to the spot where the wheel was turned. Once the pointer has left it, the rest would
    /// scroll whatever is under the pointer now (the sidebar of the same window, say), so it ends. The next
    /// notch starts a new glide where the pointer is.
    static func shouldCancel(origin: CGPoint, pointer: CGPoint) -> Bool {
        hypot(pointer.x - origin.x, pointer.y - origin.y) > driftLimit
    }

    /// The distance still to travel, handed out a frame at a time in whole points.
    struct Glide {
        private(set) var remaining = CGVector.zero
        private var carry = CGVector.zero

        var isFinished: Bool { remaining == .zero }

        mutating func add(_ distance: CGVector) {
            // Turning round takes effect at once instead of first using up the old direction.
            if distance.dx * remaining.dx < 0 { remaining.dx = 0; carry.dx = 0 }
            if distance.dy * remaining.dy < 0 { remaining.dy = 0; carry.dy = 0 }
            remaining.dx += distance.dx
            remaining.dy += distance.dy
        }

        mutating func frame(elapsed: Double, timeConstant: Double) -> (x: Int, y: Int) {
            let share = 1 - exp(-elapsed / max(timeConstant, 0.001))
            return (Self.advance(&remaining.dx, &carry.dx, share), Self.advance(&remaining.dy, &carry.dy, share))
        }

        private static func advance(_ left: inout CGFloat, _ carry: inout CGFloat, _ share: Double) -> Int {
            var move = left * share
            // Never less than a point a frame: the tail of an exponential would otherwise crawl, with frames
            // that round to nothing and a stop that stutters.
            if abs(move) < 1 { move = max(min(left, 1), -1) }
            if abs(left - move) < 0.5 { move = left }
            left -= move
            move += carry
            let whole = left == 0 ? move.rounded() : move.rounded(.towardZero)
            carry = left == 0 ? 0 : move - whole
            return Int(whole)
        }

        mutating func cancel() { self = Glide() }
    }
}
