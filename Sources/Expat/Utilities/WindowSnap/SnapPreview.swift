import Cocoa

/// The translucent outline of where the window will land. It grows out of the dragged window and fades away.
/// It never takes focus or mouse events. Main thread only.
final class SnapPreview {
    private var panel: NSPanel?
    private var target = CGRect.zero
    /// Bumped by every show and hide, so a fade that has been overtaken does nothing.
    private var generation = 0

    private var duration: TimeInterval { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18 }

    /// Both frames are in CG coordinates.
    func show(_ frame: CGRect, from window: CGRect) {
        let height = ScreenGeometry.primaryHeight
        let end = ScreenGeometry.flipped(frame, primaryHeight: height).insetBy(dx: 6, dy: 6)
        let panel = self.panel ?? makePanel()
        self.panel = panel
        // Drag events keep asking for the same outline; only start the animation once.
        guard target != end || !panel.isVisible else { return }
        target = end
        generation += 1
        if !panel.isVisible {
            panel.setFrame(ScreenGeometry.flipped(window, primaryHeight: height), display: true)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(end, display: true)
            panel.animator().alphaValue = 1
        }
    }

    /// Shows the outline at `frame` for a moment, to point out where a shortcut has just put a window.
    func flash(_ frame: CGRect, from window: CGRect) {
        show(frame, from: window)
        let current = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak self] in
            if self?.generation == current { self?.hide() }
        }
    }

    func hide() {
        // Called on every click, so it must not create the panel.
        guard let panel, panel.isVisible else { return }
        target = .zero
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
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        let box = NSBox()
        box.boxType = .custom
        box.cornerRadius = 12
        box.borderWidth = 2
        let blue = NSColor(srgbRed: 0x2F / 255, green: 0x7F / 255, blue: 0xEE / 255, alpha: 1)
        box.borderColor = blue
        box.fillColor = blue.withAlphaComponent(0.2)
        panel.contentView = box
        return panel
    }
}
