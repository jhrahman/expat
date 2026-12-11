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

    /// Main thread only.
    static func displays() -> [Display] {
        let height = primaryHeight
        return NSScreen.screens.map {
            Display(frame: flipped($0.frame, primaryHeight: height), visible: flipped($0.visibleFrame, primaryHeight: height))
        }
    }
}
