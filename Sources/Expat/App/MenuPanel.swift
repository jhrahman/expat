import SwiftUI

/// The panel under the menu bar icon. Its views only exist while it is open.
///
/// It never makes Expat the active app. macOS sends mouse movement to the active app alone, so an app
/// with a panel like this in front would leave hover focus deaf until the next click.
final class MenuPanel: NSObject {
    private let statusItem: NSStatusItem
    private var window: Window?
    private weak var anchor: NSView?
    /// Where the top of the panel hangs, kept as its height changes.
    private var top = NSPoint.zero
    private var localMonitor: Any?
    private var spaceObserver: NSObjectProtocol?
    private var screenObserver: NSObjectProtocol?
    /// The height the content wants.
    private var wanted: CGFloat = 0
    /// Where on the panel the pointer was (from its top left), where that was on screen, and when.
    private var held: (offset: CGSize, pointer: CGPoint, time: TimeInterval)?

    init(statusItem: NSStatusItem) {
        self.statusItem = statusItem
    }

    /// Under the app's icon, or under another menu bar item. A second click on the same one closes it.
    func toggle(tab: String? = nil, under other: NSView? = nil) {
        let target = other ?? statusItem.button
        if window != nil && target === anchor { return close() }
        show(tab: tab, under: target)
    }

    private func show(tab: String?, under button: NSView?) {
        close()
        guard let button, let bar = button.window, button !== statusItem.button || statusItem.isVisible else {
            return SettingsRouter.shared.open(tab)
        }
        anchor = button
        let width = PanelView.width
        place(under: button, in: bar)

        let window = Window(contentRect: NSRect(x: top.x, y: top.y - 200, width: width, height: 200),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = true
        window.title = "Expat panel"

        let glass = NSVisualEffectView()
        glass.material = .popover
        glass.state = .active
        glass.maskImage = Self.corners
        let root = PanelView(selection: tab ?? PanelView.controls) { [weak self] height in
            self?.resize(height)
        }
        let host = Host(rootView: root)
        host.frame = glass.bounds
        host.autoresizingMask = [.width, .height]
        glass.addSubview(host)
        window.contentView = glass
        self.window = window
        // Unseen until it knows its height, so it never appears at one size and jumps to another.
        window.alphaValue = 0
        window.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak window] in window?.alphaValue = 1 }

        EventHub.shared.subscribe("panel", to: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.close() }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // The menu bar moves a moment after the screen does.
            for delay in [0.1, 0.6, 1.5] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self?.follow() } }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            guard let self, let window = self.window else { return event }
            if event.type == .keyDown {
                guard event.keyCode == 53 else { return event } // Escape
                self.close()
                return nil
            }
            // A click in another of our windows. Menus and pop-ups from the panel are above it.
            if let other = event.window, other !== window, other !== self.anchor?.window,
               other.level.rawValue < window.level.rawValue { self.close() }
            return event
        }
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.close() }
    }

    func holdPointer() {
        let mouse = NSEvent.mouseLocation
        guard let window, window.frame.contains(mouse), let pointer = CGEvent(source: nil)?.location else { return }
        held = (CGSize(width: mouse.x - window.frame.minX, height: window.frame.maxY - mouse.y), pointer,
                ProcessInfo.processInfo.systemUptime)
    }

    /// Where the panel hangs: under its button, kept on that screen.
    private func place(under button: NSView, in bar: NSWindow) {
        let under = bar.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = (bar.screen ?? NSScreen.main)?.visibleFrame ?? under
        let width = PanelView.width
        top = NSPoint(x: min(max(under.midX - width / 2, screen.minX + 8), screen.maxX - width - 8), y: under.minY - 6)
    }

    /// The tallest it can be on its screen; anything more scrolls.
    private var limit: CGFloat {
        let screen = (anchor?.window?.screen ?? NSScreen.main)?.visibleFrame
        return screen.map { top.y - $0.minY - 8 } ?? .infinity
    }

    /// After the screen changes size, as when a resolution is picked here, the panel goes back under the
    /// menu bar icon and the pointer stays on the control it was using.
    private func follow() {
        guard let window, let button = anchor, let bar = button.window else { return }
        place(under: button, in: bar)
        let height = min(wanted > 0 ? wanted : window.frame.height, limit)
        let next = NSRect(x: top.x, y: top.y - height, width: window.frame.width, height: height)
        if next != window.frame {
            window.setFrame(next, display: true)
            window.invalidateShadow()
        }
        // The pointer goes with the panel (macOS may have moved it already), unless it has been moved since.
        guard let held, ProcessInfo.processInfo.systemUptime - held.time < 10, let primary = NSScreen.screens.first,
              let now = CGEvent(source: nil)?.location, hypot(now.x - held.pointer.x, now.y - held.pointer.y) < 3 else { return }
        let target = CGPoint(x: next.minX + held.offset.width, y: primary.frame.height - next.maxY + held.offset.height)
        guard hypot(now.x - target.x, now.y - target.y) > 1 else { return }
        CGWarpMouseCursorPosition(target)
        self.held?.pointer = target
    }

    private func resize(_ height: CGFloat) {
        guard let window, height > 0 else { return }
        wanted = height
        let height = min(height, limit)
        if abs(window.frame.height - height) > 0.5 {
            window.setFrame(NSRect(x: top.x, y: top.y - height, width: window.frame.width, height: height), display: true)
            window.invalidateShadow()
        }
        window.alphaValue = 1
    }

    func close() {
        guard let window else { return }
        self.window = nil
        window.orderOut(nil)
        window.contentView = nil
        EventHub.shared.unsubscribe("panel")
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        localMonitor = nil
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        spaceObserver = nil
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        (wanted, held) = (0, nil)
        Memory.trim()
    }

    private static let corners: NSImage = {
        let radius: CGFloat = 14
        let image = NSImage(size: NSSize(width: radius * 2 + 1, height: radius * 2 + 1), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }()

    /// Takes the keyboard for Escape without bringing Expat to the front.
    private final class Window: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    /// The first click works, though Expat is not the active app.
    private final class Host: NSHostingView<PanelView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}
