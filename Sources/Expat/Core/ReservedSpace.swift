import Foundation

/// Strips of a display that a utility has put something of its own in, so that others (and window filling)
/// stay clear of them. macOS only lets its own Dock and menu bar do this, hence our own list.
/// Rectangles are in CG coordinates.
enum ReservedSpace {
    private static let lock = NSLock()
    private static var strips: [String: [CGRect]] = [:]

    static func set(_ owner: String, _ rects: [CGRect]) {
        lock.lock(); defer { lock.unlock() }
        strips[owner] = rects.isEmpty ? nil : rects
    }

    static func usable(_ visible: CGRect) -> CGRect {
        lock.lock(); let all = strips.values.flatMap { $0 }; lock.unlock()
        return usable(visible, without: all)
    }

    /// `visible` shortened to end above any strip along its bottom.
    static func usable(_ visible: CGRect, without strips: [CGRect]) -> CGRect {
        strips.reduce(visible) { area, strip in
            guard strip.intersects(area), strip.minY > area.minY, strip.maxY >= area.maxY - 1 else { return area }
            return CGRect(x: area.minX, y: area.minY, width: area.width, height: strip.minY - area.minY)
        }
    }
}
