import Cocoa

/// The window holding one display's bar. It never takes focus and stays out of full screen Spaces.
final class TaskbarPanel: NSPanel {
    let bar = TaskbarBarView()
    private let glass = NSVisualEffectView()
    /// Called when the pointer leaves, for hiding again.
    var onLeave: (() -> Void)?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        setAccessibilityLabel("Expat Taskbar")
        setAccessibilitySubrole(.floatingWindow)

        let content = NSView()
        content.wantsLayer = true
        content.autoresizesSubviews = true
        glass.material = .hudWindow
        glass.state = .active
        glass.autoresizingMask = [.width, .height]
        bar.autoresizingMask = [.width, .height]
        content.addSubview(glass)
        content.addSubview(bar)
        contentView = content
        content.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                               owner: self))
    }

    /// Glass, nothing, or a solid color; rounded when floating.
    func style(_ config: TaskbarConfig) {
        guard let content = contentView, let layer = content.layer else { return }
        let radius: CGFloat = config.shape == .floating ? 18 : 0
        let tint = TaskbarRules.components(hex: config.color)
        glass.isHidden = config.background != .glass
        layer.cornerRadius = radius
        layer.masksToBounds = radius > 0
        layer.backgroundColor = config.background == .color
            ? tint.map { CGColor(srgbRed: $0.red, green: $0.green, blue: $0.blue, alpha: $0.alpha) } : nil
        // A hairline edge gives a floating bar some depth.
        layer.borderWidth = radius > 0 && config.background != .clear ? 1 : 0
        layer.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        glass.maskImage = radius > 0 ? Self.rounded(radius) : nil
        hasShadow = radius > 0 && config.background != .clear
        // Text has to contrast with a chosen color; glass and clear follow the system.
        if config.background == .color, let tint {
            appearance = NSAppearance(named: TaskbarRules.isLight(red: tint.red, green: tint.green, blue: tint.blue) ? .aqua : .darkAqua)
        } else {
            appearance = nil
        }
        invalidateShadow()
        bar.subviews.forEach { $0.needsDisplay = true }
    }

    private static func rounded(_ radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    override var canBecomeKey: Bool { false }

    override func mouseExited(with event: NSEvent) {
        if event.trackingArea?.owner === self { onLeave?() }
    }

    private let motion = Tween()
    /// Bumped whenever the bar is told to appear or leave, so an overtaken hide does nothing.
    private var generation = 0
    /// Where the bar is, or is heading.
    private(set) var destination = NSRect.zero
    private(set) var isLeaving = false

    /// `frame` is in CG coordinates. A bar already showing grows, shrinks and moves smoothly, like the Dock.
    func place(_ frame: CGRect) {
        let target = ScreenGeometry.flipped(frame, primaryHeight: ScreenGeometry.primaryHeight)
        guard target != destination else { return }
        destination = target
        move(to: target, animated: isVisible && !isLeaving)
    }

    /// Slides up from below the edge.
    func appear() {
        guard !isVisible || isLeaving else { return }
        generation += 1
        isLeaving = false
        if !isVisible {
            setFrame(destination.offsetBy(dx: 0, dy: -destination.height), display: false)
            alphaValue = 0
            orderFrontRegardless()
        }
        move(to: destination, animated: true)
    }

    func leave() {
        guard isVisible, !isLeaving else { return }
        generation += 1
        isLeaving = true
        let current = generation
        move(to: destination.offsetBy(dx: 0, dy: -destination.height), animated: true) { [weak self] in
            guard let self, self.generation == current else { return }
            self.orderOut(nil)
            self.isLeaving = false
        }
    }

    private func move(to target: NSRect, animated: Bool, then: (() -> Void)? = nil) {
        // Every move also finishes the fade: one that interrupts another must not leave the bar see-through.
        let from = frame, fromAlpha = alphaValue, alpha: CGFloat = isLeaving ? 0 : 1
        motion.run(animated ? 0.2 : 0) { [weak self] progress in
            guard let self else { return }
            let eased = 1 - pow(1 - progress, 3)
            let step = { (a: CGFloat, b: CGFloat) in (a + (b - a) * eased).rounded() }
            self.setFrame(NSRect(x: step(from.minX, target.minX), y: step(from.minY, target.minY),
                                 width: step(from.width, target.width), height: step(from.height, target.height)), display: true)
            self.alphaValue = fromAlpha + (alpha - fromAlpha) * eased
            if progress >= 1 {
                self.invalidateShadow()
                then?()
            }
        }
    }
}
