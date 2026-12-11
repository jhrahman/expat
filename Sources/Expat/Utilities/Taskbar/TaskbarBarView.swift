import Cocoa

/// What one button shows.
struct BarItem: Equatable {
    let id: CGWindowID
    let appName: String
    let title: String
    let icon: NSImage?
    let focused: Bool
    let minimized: Bool
    let hidden: Bool

    var label: String { title.isEmpty ? appName : title }
}

/// An app icon as the Dock draws it. Icon files can hold different artwork for small sizes (Postman's is a
/// grey head on black), and macOS picks that for a small image, so draw from the large artwork instead.
enum DockIcon {
    static let side: CGFloat = 28
    /// Under the pointer, with magnification.
    static let largest: CGFloat = 42

    static func make(from icon: NSImage) -> NSImage {
        let artwork = icon.representations.filter { $0.pixelsWide >= 128 }.min { $0.pixelsWide < $1.pixelsWide }
        // Rendered once at twice the display size and kept: small, and never re-picked.
        let pixels = Int(largest * 2)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return icon }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        let square = NSRect(x: 0, y: 0, width: pixels, height: pixels)
        if let artwork { artwork.draw(in: square) } else { icon.draw(in: square) }
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: NSSize(width: side, height: side))
        bitmap.size = image.size
        image.addRepresentation(bitmap)
        return image
    }
}

/// Runs a short animation, calling `step` with progress from 0 to 1. The timer exists only while it runs.
final class Tween {
    private var timer: Timer?

    func run(_ duration: TimeInterval, _ step: @escaping (CGFloat) -> Void) {
        timer?.invalidate()
        guard duration > 0, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            step(1)
            return
        }
        let start = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { timer in
            let progress = min((ProcessInfo.processInfo.systemUptime - start) / duration, 1)
            step(CGFloat(progress))
            if progress >= 1 { timer.invalidate() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    deinit { timer?.invalidate() }
}

/// The row of window buttons. Plain AppKit, so a bar costs very little.
final class TaskbarBarView: NSView {
    var onClick: ((CGWindowID) -> Void)?
    var onClose: ((CGWindowID) -> Void)?
    var menuFor: ((CGWindowID) -> NSMenu?)?
    private(set) var items: [BarItem] = []
    private(set) var style = TaskbarRules.Style.both
    private var position = TaskbarRules.Position.left
    private var overClear = false
    /// Icons grow under the pointer, as in the Dock.
    var magnify = true
    private var pointer: CGFloat?
    /// 0 at rest, 1 fully magnified, so it eases in and out.
    private var strength: CGFloat = 0
    private let easing = Tween()

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self))
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) { point(at: convert(event.locationInWindow, from: nil).x) }
    override func mouseMoved(with event: NSEvent) { point(at: convert(event.locationInWindow, from: nil).x) }
    override func mouseExited(with event: NSEvent) { point(at: nil) }

    /// Where the pointer is along the bar, or nil once it has left.
    func point(at x: CGFloat?, animated: Bool = true) {
        let wasOver = pointer != nil
        if let x { pointer = x }
        if (x != nil) != wasOver {
            if x == nil { pointer = nil }
            let from = strength, to: CGFloat = x == nil ? 0 : 1
            // Keep the last position while shrinking back.
            let held = x ?? lastPointer
            easing.run(animated ? 0.16 : 0) { [weak self] progress in
                self?.strength = from + (to - from) * progress
                self?.applyMagnification(at: self?.pointer ?? held)
            }
        }
        if let x { lastPointer = x }
        applyMagnification(at: pointer ?? lastPointer)
    }

    private var lastPointer: CGFloat = 0

    private func applyMagnification(at x: CGFloat) {
        for case let button as TaskbarButton in subviews {
            button.magnification = magnify ? TaskbarRules.influence(distance: button.frame.midX - x) * strength : 0
        }
    }

    /// `position` is where the buttons sit when the bar is wider than they need. `overClear` is for a bar with
    /// no background, where each button has to be legible over whatever is behind it.
    func update(_ items: [BarItem], style: TaskbarRules.Style, position: TaskbarRules.Position = .left, overClear: Bool = false) {
        guard items != self.items || style != self.style || position != self.position || overClear != self.overClear else { return }
        self.items = items
        self.style = style
        self.position = position
        self.overClear = overClear
        rebuild()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        if changed { rebuild() }
    }

    private func rebuild() {
        let layout = TaskbarRules.layout(width: bounds.width, count: items.count, style: style)
        var buttons = subviews.compactMap { $0 as? TaskbarButton }
        // Reuse the views, so a title change does not flicker or lose the pointer highlight.
        while buttons.count < layout.buttons.count {
            let button = TaskbarButton()
            button.bar = self
            addSubview(button)
            buttons.append(button)
        }
        buttons.dropFirst(layout.buttons.count).forEach { $0.removeFromSuperview() }
        let height = bounds.height - 4
        let used = TaskbarRules.contentWidth(available: bounds.width, count: items.count, style: style)
        let offset = (max(bounds.width - used, 0) * position.share).rounded()
        for (index, place) in layout.buttons.enumerated() {
            buttons[index].frame = NSRect(x: offset + place.x, y: 2, width: place.width, height: height)
            buttons[index].overClear = overClear
            buttons[index].show(items[index], style: style)
        }
        subviews.filter { $0 is NSButton }.forEach { $0.removeFromSuperview() }
        if let x = layout.overflow {
            let more = NSButton(title: "+\(items.count - layout.buttons.count)", target: self, action: #selector(showOverflow(_:)))
            more.isBordered = false
            more.frame = NSRect(x: offset + x, y: 2, width: TaskbarRules.overflowWidth, height: height)
            more.setAccessibilityLabel("\(items.count - layout.buttons.count) more windows")
            addSubview(more)
        }
    }

    @objc private func showOverflow(_ sender: NSButton) {
        let menu = NSMenu()
        for item in items.dropFirst(subviews.filter { $0 is TaskbarButton }.count) {
            let entry = NSMenuItem(title: String(item.label.prefix(60)), action: #selector(pickOverflow(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = item.id
            entry.image = item.icon.map { icon in
                let small = icon.copy() as! NSImage
                small.size = NSSize(width: 16, height: 16)
                return small
            }
            entry.state = item.focused ? .on : .off
            menu.addItem(entry)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func pickOverflow(_ entry: NSMenuItem) {
        if let id = entry.representedObject as? CGWindowID { onClick?(id) }
    }
}

/// One window. A click acts on it, a middle click closes it, a right click offers both.
final class TaskbarButton: NSView {
    weak var bar: TaskbarBarView?
    private var item: BarItem?
    private var style = TaskbarRules.Style.both
    private var hovering = false
    var overClear = false
    var magnification: CGFloat = 0 {
        didSet { if magnification != oldValue { needsDisplay = true } }
    }
    private var lift: CGFloat = 0
    private let hop = Tween()

    /// The Dock's little jump, as a sign the click was heard.
    func bounce() {
        hop.run(0.36) { [weak self] progress in
            self?.lift = sin(progress * .pi) * 5
            self?.needsDisplay = true
        }
    }

    func show(_ item: BarItem, style: TaskbarRules.Style) {
        self.item = item
        self.style = style
        toolTip = item.title.isEmpty ? item.appName : "\(item.appName): \(item.title)"
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        let state = item.hidden ? ", hidden" : item.minimized ? ", minimized" : item.focused ? ", active" : ""
        setAccessibilityLabel("\(item.appName): \(item.label)\(state)")
        needsDisplay = true
    }

    override func accessibilityPerformPress() -> Bool {
        guard let item else { return false }
        bar?.onClick?(item.id)
        return true
    }

    // The bar never takes focus, so the first click has to count.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }
    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        // Dragging off the button cancels, as with any button.
        guard let item, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        bounce()
        bar?.onClick?(item.id)
    }

    override func otherMouseUp(with event: NSEvent) {
        guard let item, event.buttonNumber == 2, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        bar?.onClose?(item.id)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        item.flatMap { bar?.menuFor?($0.id) }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let item else { return }
        let shape = NSBezierPath(roundedRect: bounds, xRadius: 9, yRadius: 9)
        if overClear {
            NSColor.windowBackgroundColor.withAlphaComponent(0.82).setFill()
            shape.fill()
        }
        if item.focused && style != .icon {
            NSColor(srgbRed: 0x2F / 255, green: 0x7F / 255, blue: 0xEE / 255, alpha: 0.30).setFill()
            shape.fill()
        } else if style != .icon || hovering {
            // A faint fill shows where each button ends, even without focus.
            NSColor.labelColor.withAlphaComponent(hovering ? 0.14 : 0.06).setFill()
            shape.fill()
        }
        let faded = item.minimized || item.hidden
        // Icon-only buttons magnify fully, as the Dock does; beside a name the icon only grows a little.
        let growth = (DockIcon.largest - DockIcon.side) * magnification * (style == .icon ? 1 : 0.35)
        let side = DockIcon.side + growth
        let rest = (bounds.height - DockIcon.side) / 2
        var textX: CGFloat = 10
        if style != .label {
            let x = style == .icon ? (bounds.width - side) / 2 : 8
            // Grows mostly upwards, from just above the dot.
            item.icon?.draw(in: NSRect(x: x, y: max(rest - growth * 0.35, 3) + lift, width: side, height: side),
                            // Full color even when minimized, as in the Dock; only a hidden app's is faded.
                            from: .zero, operation: .sourceOver, fraction: item.hidden ? 0.5 : 1)
            textX = x + side + 7
        }
        if style != .icon {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            let text = NSAttributedString(string: item.label, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: item.focused ? .semibold : .regular),
                .foregroundColor: faded ? NSColor.secondaryLabelColor : NSColor.labelColor,
                .paragraphStyle: paragraph,
            ])
            let height = text.size().height
            text.draw(with: NSRect(x: textX, y: (bounds.height - height) / 2, width: max(bounds.width - textX - 8, 0), height: height),
                      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
        // The Dock's dot under every open window, stretched under the focused one.
        if !item.minimized {
            let width: CGFloat = item.focused ? 14 : 4
            (item.focused ? NSColor.controlAccentColor : NSColor.secondaryLabelColor).setFill()
            NSBezierPath(roundedRect: NSRect(x: (bounds.width - width) / 2, y: 1, width: width, height: 4), xRadius: 2, yRadius: 2).fill()
        }
    }
}
