import Cocoa

/// One display in CG/Accessibility coordinates (top-left origin of the primary display, y grows downwards).
struct Display: Equatable {
    let frame: CGRect
    /// The frame without the menu bar and Dock.
    let visible: CGRect
}

enum ScreenGeometry {
    /// Converts between AppKit (bottom-left origin) and CG coordinates. The same operation works both ways.
    static func flipped(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    /// Main thread only. `visible` also leaves out anything in `ReservedSpace`, unless asked not to.
    static func displays(includingReserved: Bool = false) -> [Display] {
        let height = primaryHeight
        return NSScreen.screens.map {
            let visible = flipped($0.visibleFrame, primaryHeight: height)
            return Display(frame: flipped($0.frame, primaryHeight: height),
                           visible: includingReserved ? visible : ReservedSpace.usable(visible))
        }
    }

    /// The display holding most of `rect`, or the nearest one.
    static func index(of rect: CGRect, in displays: [Display]) -> Int? {
        let area = { (d: Display) -> CGFloat in
            let overlap = d.frame.intersection(rect)
            return overlap.isNull ? 0 : overlap.width * overlap.height
        }
        let distance = { (d: Display) -> CGFloat in hypot(d.frame.midX - rect.midX, d.frame.midY - rect.midY) }
        if let best = displays.indices.max(by: { area(displays[$0]) < area(displays[$1]) }), area(displays[best]) > 0 { return best }
        return displays.indices.min { distance(displays[$0]) < distance(displays[$1]) }
    }
}
