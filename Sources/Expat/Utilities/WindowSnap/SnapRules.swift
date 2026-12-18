import Foundation

/// The decisions behind Window Snap, kept free of AppKit and Accessibility so they can be tested.
/// All coordinates are CG: top-left origin, y grows downwards.
enum SnapRules {
    enum Change: Equatable { case none, moved, resized }

    /// A window being dragged by its title bar changes position only. Text selection and file drags change
    /// nothing, and dragging an edge changes the size.
    static func change(from start: CGRect, to now: CGRect) -> Change {
        if abs(now.width - start.width) > 1 || abs(now.height - start.height) > 1 { return .resized }
        if abs(now.minX - start.minX) > 1 || abs(now.minY - start.minY) > 1 { return .moved }
        return .none
    }

    /// The strip along the top of a window that moves it when dragged.
    static let titleBarHeight: CGFloat = 40
    /// How far the pointer has to go before a drag of a window that cannot move is taken as a drag.
    static let pinnedDragDistance: CGFloat = 8

    /// Whether a window sits against the top of the display it is on, where macOS will not let it go any higher.
    static func isPinnedToTop(_ frame: CGRect, displays: [Display], tolerance: CGFloat = 3) -> Bool {
        guard let display = displays.first(where: { $0.frame.intersects(frame) && $0.frame.contains(CGPoint(x: frame.midX, y: frame.minY + 1)) })
            ?? displays.first(where: { $0.frame.intersects(frame) }) else { return false }
        return abs(frame.minY - display.visible.minY) <= tolerance
    }

    /// How far sideways or down the pointer may go while a pinned window stays put. macOS holds a window at a
    /// screen edge until the pointer has gone about 40 pt, so this is well past that.
    static let pinnedSlack: CGFloat = 64

    enum PinnedDrag: Equatable { case notYet, drag, notOurs }

    /// What a drag means when the window under it has not moved. A pinned window cannot go up, so a push
    /// upwards is taken as a drag of it. Once the pointer is far enough sideways or down that the window
    /// would have followed, it is something inside the window, such as a browser tab being pulled out.
    static func pinnedDrag(start: CGRect, grab: CGPoint, pointer: CGPoint, displays: [Display]) -> PinnedDrag {
        guard grab.y < titleBarHeight, isPinnedToTop(start, displays: displays) else { return .notOurs }
        let dx = pointer.x - (start.minX + grab.x)
        let dy = pointer.y - (start.minY + grab.y)
        if hypot(dx, dy) <= pinnedDragDistance { return .notYet }
        if abs(dx) > pinnedSlack || dy > pinnedSlack { return .notOurs }
        return dy < 0 ? .drag : .notYet
    }

    static let zoneHeight: CGFloat = 6
    /// Taller where another display sits above, because the pointer does not stop at that edge.
    static let stackedZoneHeight: CGFloat = 30

    /// The display whose top zone holds the pointer.
    static func snapDisplay(at point: CGPoint, displays: [Display]) -> Display? {
        displays.first { display in
            let frame = display.frame
            guard point.x >= frame.minX, point.x < frame.maxX else { return false }
            let stacked = displays.contains {
                abs($0.frame.maxY - frame.minY) < 1 && point.x >= $0.frame.minX && point.x < $0.frame.maxX
            }
            // The pointer can rest exactly on, or a fraction above, the top edge.
            return point.y >= frame.minY - 1 && point.y < frame.minY + (stacked ? stackedZoneHeight : zoneHeight)
        }
    }

    static func matches(_ a: CGRect, _ b: CGRect, tolerance: CGFloat = 4) -> Bool {
        abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
            && abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }

    /// Where a window dragged away from the top goes: its old size, with the pointer at the same
    /// fraction of the width, so the title bar stays under it.
    static func restored(size: CGSize, dragged: CGRect, pointer: CGPoint, grab: CGPoint) -> CGRect {
        let fraction = dragged.width > 0 ? min(max(grab.x / dragged.width, 0), 1) : 0.5
        return CGRect(x: pointer.x - size.width * fraction, y: pointer.y - grab.y, width: size.width, height: size.height)
    }
}
