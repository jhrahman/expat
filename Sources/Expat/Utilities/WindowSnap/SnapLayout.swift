import Foundation

/// Where a snapped window goes, and the rules that choose it: edge and corner zones across any arrangement
/// of displays, and the Windows-style arrow shortcuts. Pure, so every arrangement can be tested.
/// Coordinates are CG: top-left origin, y grows downwards.
enum SnapLayout: Equatable, CaseIterable {
    case fill, left, right, topLeft, topRight, bottomLeft, bottomRight

    var label: String {
        switch self {
        case .fill: return "Fill the display"
        case .left: return "Left half"
        case .right: return "Right half"
        case .topLeft: return "Top left quarter"
        case .topRight: return "Top right quarter"
        case .bottomLeft: return "Bottom left quarter"
        case .bottomRight: return "Bottom right quarter"
        }
    }

    /// The frame inside `visible`, in whole points. Halves of an odd size meet without a gap.
    func frame(in visible: CGRect) -> CGRect {
        let minX = visible.minX.rounded(), minY = visible.minY.rounded()
        let maxX = visible.maxX.rounded(), maxY = visible.maxY.rounded()
        let midX = (minX + (maxX - minX) / 2).rounded(.down), midY = (minY + (maxY - minY) / 2).rounded(.down)
        func box(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> CGRect {
            CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        }
        switch self {
        case .fill: return box(minX, minY, maxX, maxY)
        case .left: return box(minX, minY, midX, maxY)
        case .right: return box(midX, minY, maxX, maxY)
        case .topLeft: return box(minX, minY, midX, midY)
        case .topRight: return box(midX, minY, maxX, midY)
        case .bottomLeft: return box(minX, midY, midX, maxY)
        case .bottomRight: return box(midX, midY, maxX, maxY)
        }
    }

    /// The layout `frame` already is on a display, if any. Apps that limit their size are allowed a few points.
    static func current(_ frame: CGRect, in visible: CGRect, tolerance: CGFloat = 6) -> SnapLayout? {
        allCases.first { SnapRules.matches(frame, $0.frame(in: visible), tolerance: tolerance) }
    }

    // MARK: - Zones while dragging

    /// Depth of a zone along an edge where the pointer stops, and along one it passes through to another display.
    static let outerDepth: CGFloat = 6
    static let sharedDepth: CGFloat = 48
    /// How far along the top edge a corner reaches. Small, so the rest of the top edge still fills.
    static let topCorner: CGFloat = 36

    /// How far along a side edge a corner reaches.
    static func sideCorner(height: CGFloat) -> CGFloat { max(60, height * 0.12) }

    /// What the pointer asks for at `point`: the display it is on and the layout of the zone it is in.
    static func zone(at point: CGPoint, displays: [Display]) -> (display: Display, layout: SnapLayout)? {
        for display in displays {
            let f = display.frame
            guard point.x >= f.minX - 1, point.x < f.maxX, point.y >= f.minY - 1, point.y < f.maxY else { continue }
            let topDepth = sharedAbove(display, at: point.x, in: displays) ? sharedDepth : outerDepth
            let leftDepth = sharedBeside(display, left: true, at: point.y, in: displays) ? sharedDepth : outerDepth
            let rightDepth = sharedBeside(display, left: false, at: point.y, in: displays) ? sharedDepth : outerDepth

            let inTop = point.y < f.minY + topDepth
            let inLeft = point.x < f.minX + leftDepth
            let inRight = point.x >= f.maxX - rightDepth
            let band = sideCorner(height: f.height)
            let nearTop = point.y < f.minY + band, nearBottom = point.y >= f.maxY - band

            if inTop {
                if point.x < f.minX + topCorner { return (display, .topLeft) }
                if point.x >= f.maxX - topCorner { return (display, .topRight) }
                return (display, .fill)
            }
            if inLeft { return (display, nearTop ? .topLeft : nearBottom ? .bottomLeft : .left) }
            if inRight { return (display, nearTop ? .topRight : nearBottom ? .bottomRight : .right) }
            return nil
        }
        return nil
    }

    /// Another display sits directly above this one at that x, so the pointer does not stop at the top edge.
    private static func sharedAbove(_ display: Display, at x: CGFloat, in displays: [Display]) -> Bool {
        displays.contains {
            abs($0.frame.maxY - display.frame.minY) < 1 && x >= $0.frame.minX && x < $0.frame.maxX
        }
    }

    /// Another display touches this one's left or right edge at that y.
    private static func sharedBeside(_ display: Display, left: Bool, at y: CGFloat, in displays: [Display]) -> Bool {
        displays.contains {
            let touches = left ? abs($0.frame.maxX - display.frame.minX) < 1 : abs($0.frame.minX - display.frame.maxX) < 1
            return touches && y >= $0.frame.minY && y < $0.frame.maxY
        }
    }

    // MARK: - Arrow shortcuts

    enum Arrow: Equatable { case left, right, up, down }

    enum Step: Equatable {
        /// Put the window in this layout on the display it is on.
        case apply(SnapLayout)
        /// Put it in this layout on the next display in that direction.
        case neighbour(Arrow, SnapLayout)
        /// Give back the size it had before it was snapped.
        case restore
        case minimize
        case stay
    }

    /// The Windows Win+Arrow table. `hasNeighbour` says whether another display lies that way.
    static func next(from current: SnapLayout?, _ arrow: Arrow, hasNeighbour: (Arrow) -> Bool) -> Step {
        switch (arrow, current) {
        case (.left, nil), (.left, .fill): return .apply(.left)
        case (.left, .left): return hasNeighbour(.left) ? .neighbour(.left, .right) : .stay
        case (.left, .right): return .restore
        case (.left, .topLeft): return hasNeighbour(.left) ? .neighbour(.left, .topRight) : .stay
        case (.left, .bottomLeft): return hasNeighbour(.left) ? .neighbour(.left, .bottomRight) : .stay
        case (.left, .topRight): return .apply(.topLeft)
        case (.left, .bottomRight): return .apply(.bottomLeft)

        case (.right, nil), (.right, .fill): return .apply(.right)
        case (.right, .right): return hasNeighbour(.right) ? .neighbour(.right, .left) : .stay
        case (.right, .left): return .restore
        case (.right, .topRight): return hasNeighbour(.right) ? .neighbour(.right, .topLeft) : .stay
        case (.right, .bottomRight): return hasNeighbour(.right) ? .neighbour(.right, .bottomLeft) : .stay
        case (.right, .topLeft): return .apply(.topRight)
        case (.right, .bottomLeft): return .apply(.bottomRight)

        case (.up, nil): return .apply(.fill)
        case (.up, .fill): return .stay
        case (.up, .left): return .apply(.topLeft)
        case (.up, .right): return .apply(.topRight)
        case (.up, .topLeft), (.up, .topRight): return .apply(.fill)
        case (.up, .bottomLeft): return .apply(.left)
        case (.up, .bottomRight): return .apply(.right)

        case (.down, .fill): return .restore
        case (.down, .left): return .apply(.bottomLeft)
        case (.down, .right): return .apply(.bottomRight)
        case (.down, .topLeft): return .apply(.left)
        case (.down, .topRight): return .apply(.right)
        case (.down, nil), (.down, .bottomLeft), (.down, .bottomRight): return .minimize
        }
    }

    // MARK: - Several displays

    /// The display next to `index` in a direction: the one touching it with the most shared edge, else the
    /// nearest one lying that way.
    static func neighbour(of index: Int, toward arrow: Arrow, in displays: [Display]) -> Int? {
        guard displays.indices.contains(index) else { return nil }
        let me = displays[index].frame
        func overlap(_ other: CGRect) -> CGFloat {
            switch arrow {
            case .left, .right: return min(me.maxY, other.maxY) - max(me.minY, other.minY)
            case .up, .down: return min(me.maxX, other.maxX) - max(me.minX, other.minX)
            }
        }
        func lies(_ other: CGRect) -> Bool {
            switch arrow {
            case .left: return other.midX < me.minX + 1 && other.maxX <= me.minX + 1
            case .right: return other.midX > me.maxX - 1 && other.minX >= me.maxX - 1
            case .up: return other.midY < me.minY + 1 && other.maxY <= me.minY + 1
            case .down: return other.midY > me.maxY - 1 && other.minY >= me.maxY - 1
            }
        }
        let candidates = displays.indices.filter { $0 != index && lies(displays[$0].frame) }
        let distance = { (i: Int) in hypot(displays[i].frame.midX - me.midX, displays[i].frame.midY - me.midY) }
        let touching = candidates.filter { overlap(displays[$0].frame) > 0 }
        return (touching.isEmpty ? candidates : touching).min {
            let (a, b) = (overlap(displays[$0].frame), overlap(displays[$1].frame))
            return a != b && !touching.isEmpty ? a > b : distance($0) < distance($1)
        }
    }

    /// A window with no layout, carried to another display: same share of the room, never bigger than it.
    static func relocated(_ frame: CGRect, from: CGRect, to: CGRect) -> CGRect {
        let size = CGSize(width: min(frame.width, to.width), height: min(frame.height, to.height))
        let cx = from.width > 0 ? (frame.midX - from.minX) / from.width : 0.5
        let cy = from.height > 0 ? (frame.midY - from.minY) / from.height : 0.5
        let x = min(max(to.minX + cx * to.width - size.width / 2, to.minX), to.maxX - size.width)
        let y = min(max(to.minY + cy * to.height - size.height / 2, to.minY), to.maxY - size.height)
        return CGRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
    }
}
