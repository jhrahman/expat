import Cocoa

/// What one tile of the switcher shows.
struct SwitcherTile {
    let title: String
    let appName: String
    let icon: NSImage
    /// The display the window is on, shown as a small badge when windows are on more than one.
    var display: Int?
}

/// The switcher's panel: a row of tiles, wrapping when there are many. It never takes focus, so the window that
/// has it keeps it until the choice is made. Created when first needed and freed a while after its last use.
/// Main thread only.
final class SwitcherPanel {
    var onHover: (Int) -> Void = { _ in }
    var onClick: (Int) -> Void = { _ in }

    private var panel: NSPanel?
    private var tiles: TilesView?

    var isVisible: Bool { panel?.isVisible == true }

    func show(_ items: [SwitcherTile], selection: Int, on screen: NSScreen) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let view = tiles ?? TilesView()
        tiles = view
        view.onHover = onHover
        view.onClick = onClick
        let size = view.configure(items, selection: selection, maxWidth: screen.visibleFrame.width * 0.86)
        let area = screen.visibleFrame
        panel.setFrame(NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height),
                       display: true)
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.09
                panel.animator().alphaValue = 1
            }
        }
    }

    func select(_ index: Int) { tiles?.select(index) }

    /// The panel's contents drawn to a bitmap, for the offscreen render tests. Nothing is shown.
    static func render(_ items: [SwitcherTile], selection: Int, maxWidth: CGFloat) -> NSBitmapImageRep? {
        let view = TilesView()
        // The real panel sits on dark vibrancy; the same backdrop and appearance are used here.
        view.appearance = NSAppearance(named: .darkAqua)
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor(white: 0.16, alpha: 1).cgColor
        let size = view.configure(items, selection: selection, maxWidth: maxWidth)
        view.frame = NSRect(origin: .zero, size: size)
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    func hide() { panel?.orderOut(nil) }

    /// Lets go of the panel and its views.
    func release() {
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        tiles = nil
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 18
        background.layer?.masksToBounds = true
        let tiles = tiles ?? TilesView()
        tiles.autoresizingMask = [.width, .height]
        background.addSubview(tiles)
        panel.contentView = background
        self.tiles = tiles
        return panel
    }
}

private final class TilesView: NSView {
    static let tile = NSSize(width: 148, height: 118)
    static let gap: CGFloat = 8
    static let pad: CGFloat = 14

    var onHover: (Int) -> Void = { _ in }
    var onClick: (Int) -> Void = { _ in }

    fileprivate var items: [SwitcherTile] = []
    fileprivate var columns = 1
    private var selected = 0
    private let highlight = NSView()
    private let content = TileContent()
    private var anchor: NSPoint?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        highlight.wantsLayer = true
        highlight.layer?.cornerRadius = 12
        highlight.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.28).cgColor
        highlight.layer?.borderColor = NSColor(srgbRed: 0x2F / 255, green: 0x7F / 255, blue: 0xEE / 255, alpha: 1).cgColor
        highlight.layer?.borderWidth = 1.5
        addSubview(highlight)
        // The tiles are drawn above the highlight, so it sits behind their icons and names.
        content.owner = self
        content.autoresizingMask = [.width, .height]
        addSubview(content)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Returns the size the panel has to be.
    func configure(_ items: [SwitcherTile], selection: Int, maxWidth: CGFloat) -> NSSize {
        self.items = items
        let unit = Self.tile.width + Self.gap
        columns = max(1, min(items.count, Int((maxWidth - Self.pad * 2 + Self.gap) / unit)))
        let rows = (items.count + columns - 1) / columns
        let size = NSSize(width: CGFloat(columns) * unit - Self.gap + Self.pad * 2,
                          height: CGFloat(rows) * (Self.tile.height + Self.gap) - Self.gap + Self.pad * 2)
        setFrameSize(size)
        selected = min(max(selection, 0), max(items.count - 1, 0))
        highlight.frame = frame(of: selected)
        content.frame = NSRect(origin: .zero, size: size)
        anchor = nil
        content.needsDisplay = true
        return size
    }

    func select(_ index: Int) {
        guard index >= 0, index < items.count, index != selected else { return }
        selected = index
        let target = frame(of: index)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            highlight.frame = target
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.11
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                highlight.animator().frame = target
            }
        }
    }

    fileprivate func frame(of index: Int) -> NSRect {
        let column = index % columns, row = index / columns
        return NSRect(x: Self.pad + CGFloat(column) * (Self.tile.width + Self.gap),
                      y: Self.pad + CGFloat(row) * (Self.tile.height + Self.gap),
                      width: Self.tile.width, height: Self.tile.height)
    }

    private func index(at point: NSPoint) -> Int? {
        let x = point.x - Self.pad, y = point.y - Self.pad
        guard x >= 0, y >= 0 else { return nil }
        let column = Int(x / (Self.tile.width + Self.gap)), row = Int(y / (Self.tile.height + Self.gap))
        guard column < columns, x - CGFloat(column) * (Self.tile.width + Self.gap) <= Self.tile.width,
              y - CGFloat(row) * (Self.tile.height + Self.gap) <= Self.tile.height else { return nil }
        let index = row * columns + column
        return index < items.count ? index : nil
    }

    // The pointer only counts once it has really moved, so a panel that opens under a resting pointer is not
    // answered by a tile being picked.
    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let start = anchor else { anchor = point; return }
        guard hypot(point.x - start.x, point.y - start.y) > 6 else { return }
        if let index = index(at: point) { onHover(index) }
    }

    override func mouseDown(with event: NSEvent) {
        if let index = index(at: convert(event.locationInWindow, from: nil)) { onClick(index) }
    }
}

/// The icons and names of the tiles. Transparent, and never the target of the mouse.
private final class TileContent: NSView {
    weak var owner: TilesView?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func drawBadge(_ number: Int, in box: NSRect) {
        let pill = NSRect(x: box.maxX - 30, y: box.minY + 8, width: 22, height: 16)
        NSColor.white.withAlphaComponent(0.16).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 8, yRadius: 8).fill()
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        (String(number) as NSString).draw(in: pill.offsetBy(dx: 0, dy: 1), withAttributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold), .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: style])
    }

    override func draw(_ dirtyRect: NSRect) {
        let title = NSMutableParagraphStyle()
        title.alignment = .center
        title.lineBreakMode = .byTruncatingTail
        let titleAttributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .medium),
                                                              .foregroundColor: NSColor.labelColor, .paragraphStyle: title]
        let nameAttributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10.5),
                                                             .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: title]
        for (index, item) in (owner?.items ?? []).enumerated() {
            let box = owner?.frame(of: index) ?? .zero
            guard box.intersects(dirtyRect) else { continue }
            item.icon.draw(in: NSRect(x: box.midX - 28, y: box.minY + 12, width: 56, height: 56))
            let name = item.title.isEmpty ? item.appName : item.title
            (name as NSString).draw(in: NSRect(x: box.minX + 8, y: box.minY + 74, width: box.width - 16, height: 16), withAttributes: titleAttributes)
            if let number = item.display { drawBadge(number, in: box) }
            if !item.title.isEmpty && item.title != item.appName {
                (item.appName as NSString).draw(in: NSRect(x: box.minX + 8, y: box.minY + 92, width: box.width - 16, height: 14), withAttributes: nameAttributes)
            }
        }
    }

}
