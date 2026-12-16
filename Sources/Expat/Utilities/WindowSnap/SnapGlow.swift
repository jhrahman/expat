import Cocoa

/// A soft blue glow along the edge or into the corner the pointer has reached while a window is dragged, so
/// the snap to come is visible before the preview. One panel, moved between displays. Main thread only.
final class SnapGlow {
    private var panel: NSPanel?
    private var shown: (display: Display, layout: SnapLayout)?
    private var generation = 0

    private var duration: TimeInterval { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.14 }

    private static let edge: CGFloat = 26
    private static let corner: CGFloat = 150

    /// The glow's frame in CG coordinates.
    static func region(for layout: SnapLayout, on display: Display) -> CGRect {
        let f = display.frame
        switch layout {
        case .fill: return CGRect(x: f.minX, y: f.minY, width: f.width, height: edge)
        case .left: return CGRect(x: f.minX, y: f.minY, width: edge, height: f.height)
        case .right: return CGRect(x: f.maxX - edge, y: f.minY, width: edge, height: f.height)
        case .topLeft: return CGRect(x: f.minX, y: f.minY, width: corner, height: corner)
        case .topRight: return CGRect(x: f.maxX - corner, y: f.minY, width: corner, height: corner)
        case .bottomLeft: return CGRect(x: f.minX, y: f.maxY - corner, width: corner, height: corner)
        case .bottomRight: return CGRect(x: f.maxX - corner, y: f.maxY - corner, width: corner, height: corner)
        }
    }

    func show(_ layout: SnapLayout, on display: Display) {
        if let shown, shown.display == display, shown.layout == layout, panel?.isVisible == true { return }
        shown = (display, layout)
        generation += 1
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let frame = ScreenGeometry.flipped(Self.region(for: layout, on: display), primaryHeight: ScreenGeometry.primaryHeight)
        (panel.contentView as? GlowView)?.layout = layout
        panel.setFrame(frame, display: true)
        panel.contentView?.needsDisplay = true
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            panel.animator().alphaValue = 1
        }
    }

    func hide() {
        // Called on every click, so it must not create the panel.
        guard let panel, panel.isVisible else { return }
        shown = nil
        generation += 1
        let current = generation
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            if self?.generation == current { panel.orderOut(nil) }
        })
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        // One above the outline, so anything looking for the outline by its level finds only that.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        panel.contentView = GlowView()
        return panel
    }
}

private final class GlowView: NSView {
    var layout = SnapLayout.fill
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let blue = NSColor(srgbRed: 0x2F / 255, green: 0x7F / 255, blue: 0xEE / 255, alpha: 1)
        guard let gradient = NSGradient(colors: [blue.withAlphaComponent(0.6), blue.withAlphaComponent(0)]) else { return }
        let w = bounds.width, h = bounds.height
        switch layout {
        case .fill: gradient.draw(from: NSPoint(x: w / 2, y: 0), to: NSPoint(x: w / 2, y: h), options: [])
        case .left: gradient.draw(from: NSPoint(x: 0, y: h / 2), to: NSPoint(x: w, y: h / 2), options: [])
        case .right: gradient.draw(from: NSPoint(x: w, y: h / 2), to: NSPoint(x: 0, y: h / 2), options: [])
        case .topLeft: corner(gradient, at: NSPoint(x: 0, y: 0))
        case .topRight: corner(gradient, at: NSPoint(x: w, y: 0))
        case .bottomLeft: corner(gradient, at: NSPoint(x: 0, y: h))
        case .bottomRight: corner(gradient, at: NSPoint(x: w, y: h))
        }
    }

    private func corner(_ gradient: NSGradient, at point: NSPoint) {
        gradient.draw(fromCenter: point, radius: 0, toCenter: point, radius: bounds.width, options: [])
    }
}
