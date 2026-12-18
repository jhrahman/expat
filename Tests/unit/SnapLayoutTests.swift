import Cocoa

func snapLayoutTests() {
    // The owner's desk: a 1920x1080 main display with the MacBook to its left, lower down.
    let main = Display(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), visible: CGRect(x: 0, y: 25, width: 1920, height: 1055))
    let book = Display(frame: CGRect(x: -1512, y: 120, width: 1512, height: 982), visible: CGRect(x: -1512, y: 145, width: 1512, height: 957))
    let desk = [main, book]

    func zone(_ x: CGFloat, _ y: CGFloat, _ displays: [Display]) -> (Display, SnapLayout)? {
        SnapLayout.zone(at: CGPoint(x: x, y: y), displays: displays).map { ($0.display, $0.layout) }
    }

    // Frames
    let odd = CGRect(x: 0, y: 25, width: 1511, height: 957)
    check(SnapLayout.left.frame(in: odd).maxX == SnapLayout.right.frame(in: odd).minX, "halves of an odd width meet without a gap")
    check(SnapLayout.left.frame(in: odd).width + SnapLayout.right.frame(in: odd).width == 1511, "halves cover an odd width exactly")
    check(SnapLayout.topLeft.frame(in: odd).maxY == SnapLayout.bottomLeft.frame(in: odd).minY, "quarters meet without a gap")
    check(SnapLayout.fill.frame(in: main.visible) == main.visible, "fill is the visible frame")
    check(SnapLayout.current(SnapLayout.right.frame(in: odd).insetBy(dx: 2, dy: 2), in: odd) == .right, "a window a few points off still counts as the half")
    check(SnapLayout.current(CGRect(x: 40, y: 80, width: 600, height: 400), in: odd) == nil, "a free window is no layout")

    // Zones, one display
    check(zone(960, 2, desk)?.1 == .fill && zone(960, 2, desk)?.0 == main, "top edge of the main display fills it")
    check(zone(960, 500, desk) == nil, "the middle of a display asks for nothing")
    check(zone(1916, 500, desk)?.1 == .right && zone(1916, 500, desk)?.0 == main, "the outer right edge of the main display is a right half")
    check(zone(3, 40, desk)?.1 == .topLeft, "the top corner is a quarter")
    check(zone(60, 2, desk)?.1 == .fill, "a little way along the top edge still fills")
    check(zone(1917, 1075, desk)?.1 == .bottomRight, "the bottom corner is a quarter")
    check(zone(1900, 500, desk) == nil, "outside the thin outer zone nothing happens")

    // Zones, two displays: the shared edge is wider, because the pointer passes through it
    check(zone(20, 600, desk)?.1 == .left && zone(20, 600, desk)?.0 == main, "main's left edge beside the MacBook is wider")
    check(zone(-20, 600, desk)?.1 == .right && zone(-20, 600, desk)?.0 == book, "the MacBook's right edge is a right half")
    check(zone(20, 60, desk) == nil, "where nothing lies beside main (above the MacBook) its left edge stays thin")
    check(zone(-1508, 600, desk)?.1 == .left && zone(-1508, 600, desk)?.0 == book, "the MacBook's own outer left edge is a left half")
    check(zone(-700, 121, desk)?.1 == .fill && zone(-700, 121, desk)?.0 == book, "the MacBook's top edge fills the MacBook")
    check(zone(-700, 118, desk) == nil, "above the MacBook's top edge is nowhere")

    // Stacked: another display above, so the top zone is deeper
    let above = Display(frame: CGRect(x: 0, y: -1080, width: 1920, height: 1080), visible: CGRect(x: 0, y: -1055, width: 1920, height: 1055))
    check(zone(960, 20, [main, above])?.1 == .fill && zone(960, 20, [main, above])?.0 == main, "a display above makes the top zone deeper")
    check(zone(960, 20, [main]) == nil, "alone, the same point is outside the zone")

    // Different heights side by side: shared only over the range both cover
    let tall = Display(frame: CGRect(x: 1920, y: -200, width: 1920, height: 1600), visible: CGRect(x: 1920, y: -175, width: 1920, height: 1575))
    check(zone(1900, 500, [main, tall])?.1 == .right, "the shared edge counts where the displays meet")
    check(zone(1912, 1060, [main, tall]) == nil || zone(1912, 1060, [main, tall])?.1 == .bottomRight, "below the neighbour's reach the edge is thin")

    // The old top-only rule still holds
    check(SnapRules.snapDisplay(at: CGPoint(x: 960, y: 2), displays: desk) == main, "the original top zone is unchanged")

    // A window against the top of its display cannot be dragged any higher, but a drag of it is still a drag
    check(SnapRules.isPinnedToTop(CGRect(x: 0, y: 25, width: 960, height: 498), displays: [main, book]), "a window against the menu bar is pinned")
    check(!SnapRules.isPinnedToTop(CGRect(x: 300, y: 300, width: 600, height: 400), displays: [main, book]), "a window in the middle is not")
    check(SnapRules.isPinnedToTop(CGRect(x: -1512, y: 145, width: 700, height: 500), displays: [main, book]), "pinned is judged on the display the window is on")

    // A pinned window that has not moved is being dragged only while the pointer stays near where it pushed up
    let full = CGRect(x: 0, y: 25, width: 1920, height: 1055)
    func pinned(_ x: CGFloat, _ y: CGFloat, grab: CGPoint = CGPoint(x: 300, y: 20), of frame: CGRect = full) -> SnapRules.PinnedDrag {
        SnapRules.pinnedDrag(start: frame, grab: grab, pointer: CGPoint(x: x, y: y), displays: [main, book])
    }
    check(pinned(300, 10) == .drag && pinned(304, 0) == .drag, "straight up is a drag of the window")
    check(pinned(340, 10) == .drag, "so is up and a little aside, where macOS still holds the window at the edge")
    check(pinned(320, 70) == .notYet, "a little way down is not decided yet")
    check(pinned(302, 40) == .notYet, "a few points are not a drag yet")
    check(pinned(500, 45) == .notOurs && pinned(100, 30) == .notOurs, "sideways is something inside the window")
    check(pinned(300, 300) == .notOurs, "downwards too, where the window could have followed")
    check(pinned(-700, 121) == .notOurs, "a tab taken to the top of the other display leaves its window")
    check(pinned(300, 10, grab: CGPoint(x: 300, y: 200)) == .notOurs, "a drag from below the title bar is not the window's")
    check(pinned(300, 10, of: CGRect(x: 0, y: 300, width: 600, height: 400)) == .notOurs, "a window that can move up is never taken on trust")

    // Win+Arrow
    func step(_ from: SnapLayout?, _ arrow: SnapLayout.Arrow, left: Bool = false, right: Bool = false) -> SnapLayout.Step {
        SnapLayout.next(from: from, arrow) { ($0 == .left && left) || ($0 == .right && right) }
    }
    check(step(nil, .left) == .apply(.left) && step(nil, .right) == .apply(.right), "left and right from a free window make halves")
    check(step(.left, .left, left: true) == .neighbour(.left, .right), "left again continues to the display on the left")
    check(step(.left, .left) == .stay, "with no display there, it stays")
    check(step(.right, .left) == .restore, "left from the right half gives back the old size")
    check(step(.right, .right, right: true) == .neighbour(.right, .left), "right again continues to the display on the right")
    check(step(nil, .up) == .apply(.fill) && step(.fill, .up) == .stay, "up fills, and a filled window stays")
    check(step(.left, .up) == .apply(.topLeft) && step(.right, .up) == .apply(.topRight), "up from a half is the top quarter")
    check(step(.topLeft, .up) == .apply(.fill) && step(.bottomRight, .up) == .apply(.right), "up from a quarter climbs")
    check(step(.fill, .down) == .restore, "down from fill restores")
    check(step(.left, .down) == .apply(.bottomLeft) && step(.topRight, .down) == .apply(.right), "down from a half or top quarter steps down")
    check(step(nil, .down) == .minimize && step(.bottomLeft, .down) == .minimize, "down at the bottom minimizes")
    check(step(.topLeft, .left, left: true) == .neighbour(.left, .topRight), "a top left quarter keeps its row going left")
    check(step(.topRight, .left) == .apply(.topLeft), "left from the top right quarter moves across")

    // Neighbours
    let both = [main, book]
    check(SnapLayout.neighbour(of: 0, toward: .left, in: both) == 1, "the MacBook is left of main")
    check(SnapLayout.neighbour(of: 1, toward: .right, in: both) == 0, "main is right of the MacBook")
    check(SnapLayout.neighbour(of: 0, toward: .right, in: both) == nil && SnapLayout.neighbour(of: 0, toward: .up, in: both) == nil, "nothing lies beyond")
    check(SnapLayout.neighbour(of: 0, toward: .up, in: [main, above]) == 1, "an upper display is found upwards")
    let diagonal = Display(frame: CGRect(x: 1920, y: 1200, width: 1000, height: 800), visible: CGRect(x: 1920, y: 1200, width: 1000, height: 800))
    check(SnapLayout.neighbour(of: 0, toward: .right, in: [main, diagonal]) == 1, "a display that only touches at a corner is still the one to the right")

    // Carrying a free window across
    let carried = SnapLayout.relocated(CGRect(x: 300, y: 300, width: 800, height: 500), from: main.visible, to: book.visible)
    check(book.visible.contains(carried), "a carried window stays on the other display")
    let huge = SnapLayout.relocated(CGRect(x: 0, y: 25, width: 1900, height: 1050), from: main.visible, to: book.visible)
    check(huge.width <= book.visible.width && huge.height <= book.visible.height && book.visible.contains(huge), "a window bigger than the other display is cut down to fit")
}
