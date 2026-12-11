import Cocoa

/// The translucent outline of where the window will land. It never takes focus or mouse events.
final class SnapPreview {
    private lazy var panel: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        let box = NSBox()
        box.boxType = .custom
        box.cornerRadius = 10
        box.borderWidth = 2
        let teal = NSColor(srgbRed: 0x1D / 255, green: 0x87 / 255, blue: 0xA9 / 255, alpha: 1)
        box.borderColor = teal
        box.fillColor = teal.withAlphaComponent(0.2)
        panel.contentView = box
        return panel
    }()

    /// Main thread. `frame` is in CG coordinates.
    func show(_ frame: CGRect) {
        let appKit = ScreenGeometry.flipped(frame, primaryHeight: ScreenGeometry.primaryHeight)
        panel.setFrame(appKit.insetBy(dx: 6, dy: 6), display: true)
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }
}
