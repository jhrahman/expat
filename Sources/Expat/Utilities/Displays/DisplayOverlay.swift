import SwiftUI

extension NSScreen {
    /// The screen showing a display.
    static func showing(_ id: CGDirectDisplayID) -> NSScreen? {
        screens.first { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID == id }
    }
}

/// A window of Expat's own over everything, which never takes the keyboard from the app in use.
private func overlay(_ view: some View, on screen: NSScreen, center: CGPoint, clickable: Bool) -> NSPanel {
    let host = NSHostingView(rootView: view)
    host.frame.size = host.fittingSize
    let panel = NSPanel(contentRect: NSRect(x: center.x - host.frame.width / 2, y: center.y - host.frame.height / 2,
                                            width: host.frame.width, height: host.frame.height),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.level = .screenSaver
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.ignoresMouseEvents = !clickable
    panel.contentView = host
    panel.orderFrontRegardless()
    return panel
}

/// The level shown after a brightness or volume key.
final class DisplayOSD {
    private var panel: NSPanel?
    private var hiding: DispatchWorkItem?

    func show(_ level: Double, key: DisplayRules.Key, on display: CGDirectDisplayID) {
        guard let screen = NSScreen.showing(display) ?? NSScreen.main else { return }
        let symbol: String
        switch key {
        case .brightnessUp, .brightnessDown: symbol = "sun.max.fill"
        case .mute where level == 0: symbol = "speaker.slash.fill"
        default: symbol = "speaker.wave.2.fill"
        }
        panel?.orderOut(nil)
        panel = overlay(HStack(spacing: 10) {
            Image(systemName: symbol).frame(width: 22)
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.25))
                    Capsule().fill(Color.white).frame(width: space.size.width * level)
                }
            }
            .frame(width: 150, height: 6)
            Text("\(Int((level * 100).rounded()))%").monospacedDigit().frame(width: 40, alignment: .trailing)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Color.black.opacity(0.75), in: Capsule()),
                        on: screen, center: CGPoint(x: screen.frame.midX, y: screen.frame.minY + 120), clickable: false)
        hiding?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.panel?.orderOut(nil)
            self?.panel = nil
        }
        hiding = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: item)
    }
}

/// "Keep this change?", on the display that changed and on the main one, with a countdown.
final class DisplayQuestion {
    private var panels: [NSPanel] = []

    func show(_ change: PendingChange?, model: DisplayModel) {
        hide()
        guard let change else { return }
        // The screens have just changed; give AppKit a moment to catch up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, model.pending == change else { return }
            var screens = [NSScreen.showing(change.display), NSScreen.screens.first].compactMap { $0 }
            if screens.count == 2 && screens[0] == screens[1] { screens.removeLast() }
            self.panels = screens.map { screen in
                overlay(QuestionView(change: change, model: model), on: screen,
                        center: CGPoint(x: screen.frame.midX, y: screen.frame.midY), clickable: true)
            }
        }
    }

    func hide() {
        panels.forEach { $0.orderOut(nil) }
        panels = []
    }
}

private struct QuestionView: View {
    let change: PendingChange
    let model: DisplayModel

    var body: some View {
        VStack(spacing: 10) {
            Text("Keep this change?").font(.headline)
            Text(change.title).font(.callout).foregroundStyle(.secondary)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text("Going back in \(max(0, Int(change.deadline.timeIntervalSince(context.date).rounded()))) s")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            HStack {
                Button("Go back") { model.revert() }
                Button("Keep") { model.confirm() }.buttonStyle(.borderedProminent).tint(Theme.accent)
            }
        }
        .padding(18)
        .frame(width: 300)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
        .environment(\.controlActiveState, .key)
    }
}
