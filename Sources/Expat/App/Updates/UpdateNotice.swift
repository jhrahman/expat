import SwiftUI

/// The small notice that hangs under the menu bar icon when a scheduled check finds a newer version. It never takes
/// focus, goes away by itself, and shows the progress if the user presses Update. Main thread only.
final class UpdateNotice {
    static let shared = UpdateNotice()
    /// Set by the app: the menu bar icon's frame on screen, if it is showing.
    var anchor: () -> NSRect? = { nil }

    private var window: NSPanel?
    private var timer: DispatchWorkItem?

    func show(_ release: Release) {
        hide()
        let view = NoticeView(release: release, current: Updater.shared.version,
                              update: { [weak self] in self?.update() },
                              later: { [weak self] in self?.hide() },
                              hover: { [weak self] inside in inside ? self?.cancelTimer() : self?.schedule(after: 4) })
        let host = FirstClickHost(rootView: view)
        let size = host.fittingSize
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: NSSize(width: 320, height: max(size.height, 80))),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.title = "Expat update"
        host.frame = NSRect(origin: .zero, size: panel.frame.size)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        place(panel)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18
            panel.animator().alphaValue = 1
        }
        window = panel
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: "Expat \(release.version) is available"])
        schedule(after: 12)
    }

    func hide() {
        cancelTimer()
        guard let window else { return }
        self.window = nil
        window.orderOut(nil)
        window.contentView = nil
    }

    private func update() {
        cancelTimer()
        if Updater.canReplaceItself { Updater.shared.installAndRelaunch() } else { hide(); SettingsRouter.shared.openUpdates() }
    }

    private func cancelTimer() { timer?.cancel(); timer = nil }

    /// Never while an update is running: the notice is where its progress shows.
    private func schedule(after seconds: Double) {
        cancelTimer()
        let item = DispatchWorkItem { [weak self] in
            if Updater.shared.isBusy { self?.schedule(after: 4) } else { self?.hide() }
        }
        timer = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func place(_ panel: NSPanel) {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
        let button = anchor()
        let right = min(button?.maxX ?? screen.maxX - 12, screen.maxX - 12)
        let top = (button?.minY ?? screen.maxY) - 6
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: max(screen.minX + 8, right - size.width), y: top - size.height))
    }

    private final class FirstClickHost: NSHostingView<NoticeView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

private struct NoticeView: View {
    let release: Release
    let current: String
    let update: () -> Void
    let later: () -> Void
    let hover: (Bool) -> Void
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(nsImage: Theme.image("expat-icon")).resizable().frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Expat \(release.version) is available").font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button(action: later) { Image(systemName: "xmark").font(.caption.weight(.semibold)) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Close")
            }
            if updater.isBusy {
                UpdateProgress(state: updater.state) { updater.cancelDownload(); later() }
            } else {
                HStack(spacing: 8) {
                    Spacer()
                    Button("Later", action: later)
                    Button(Updater.canReplaceItself ? "Update" : "Details", action: update)
                        .buttonStyle(.borderedProminent).tint(Theme.accent)
                }
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 320)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.hairline, lineWidth: 1))
        .onHover(perform: hover)
        .environment(\.controlActiveState, .key)
    }

    private var subtitle: String {
        if case .failed(let message, _) = updater.state { return message }
        return "You have \(current). Expat restarts after updating."
    }
}
