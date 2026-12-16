import Cocoa

/// A short message on the screen that never takes focus or the pointer, for things done with the keyboard
/// ("Hold ⌘Q to quit Safari"). With `hold` it carries a bar that fills over that long. The panel is made when
/// first needed and freed when it has been idle for a while. Main thread only.
final class KeyHint {
    static let shared = KeyHint()

    private var panel: NSPanel?
    private var label: NSTextField?
    private var bar: NSView?
    private var fadeOut: DispatchWorkItem?
    private var freeing: DispatchWorkItem?

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// `hold`: the bar fills over this many seconds. `seconds`: how long the message stays, or for a hold,
    /// how long past its end.
    func show(_ text: String, hold: TimeInterval? = nil, for seconds: TimeInterval = 1.6) {
        freeing?.cancel()
        fadeOut?.cancel()
        let panel = self.panel ?? makePanel()
        self.panel = panel
        label?.stringValue = text
        label?.sizeToFit()
        let width = max(220, (label?.frame.width ?? 0) + 44)
        let height: CGFloat = hold == nil ? 44 : 54
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? .zero
        panel.setFrame(NSRect(x: area.midX - width / 2, y: area.midY + area.height * 0.18, width: width, height: height), display: false)
        label?.frame = NSRect(x: 0, y: hold == nil ? (height - 18) / 2 : 22, width: width, height: 18)
        label?.alignment = .center
        layoutBar(width: width, filling: hold)
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduceMotion ? 0 : 0.08
            panel.animator().alphaValue = 1
        }
        let stay = (hold ?? 0) + seconds
        let item = DispatchWorkItem { [weak self] in self?.hide() }
        fadeOut = item
        DispatchQueue.main.asyncAfter(deadline: .now() + stay, execute: item)
    }

    func hide() {
        fadeOut?.cancel()
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = reduceMotion ? 0 : 0.15
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.panel?.alphaValue == 0 else { return }
            self.panel?.orderOut(nil)
            self.bar?.layer?.removeAllAnimations()
            self.scheduleFree()
        })
    }

    private func scheduleFree() {
        let item = DispatchWorkItem { [weak self] in
            self?.panel?.contentView = nil
            self?.panel = nil
            self?.label = nil
            self?.bar = nil
        }
        freeing = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: item)
    }

    /// The bar under the text: empty, then filling over `hold` seconds with no timer of ours, only an animation.
    private func layoutBar(width: CGFloat, filling hold: TimeInterval?) {
        guard let bar, let track = bar.superview else { return }
        track.isHidden = hold == nil
        bar.layer?.removeAllAnimations()
        track.frame = NSRect(x: 18, y: 12, width: width - 36, height: 5)
        let full = NSRect(x: 0, y: 0, width: track.frame.width, height: 5)
        bar.frame = NSRect(x: 0, y: 0, width: 0, height: 5)
        guard let hold else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduceMotion ? 0 : hold
            context.timingFunction = CAMediaTimingFunction(name: .linear)
            bar.animator().frame = full
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 13
        background.layer?.masksToBounds = true
        let text = NSTextField(labelWithString: "")
        text.font = .systemFont(ofSize: 13, weight: .medium)
        text.textColor = .labelColor
        text.lineBreakMode = .byTruncatingTail
        let track = NSView()
        track.wantsLayer = true
        track.layer?.cornerRadius = 2.5
        track.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.18).cgColor
        let fill = NSView()
        fill.wantsLayer = true
        fill.layer?.cornerRadius = 2.5
        fill.layer?.backgroundColor = NSColor(srgbRed: 0x2F / 255, green: 0x7F / 255, blue: 0xEE / 255, alpha: 1).cgColor
        track.addSubview(fill)
        background.addSubview(text)
        background.addSubview(track)
        panel.contentView = background
        label = text
        bar = fill
        return panel
    }
}
