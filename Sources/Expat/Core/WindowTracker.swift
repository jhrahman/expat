import Cocoa
import ApplicationServices

struct TrackedWindow: Equatable {
    let id: CGWindowID
    let pid: pid_t
    let appName: String
    let bundleID: String?
    var title: String
    /// CG coordinates. A minimized window keeps the place it had.
    var frame: CGRect
    var isMinimized: Bool
    var isAppHidden: Bool
    /// Order of first appearance, so lists do not shuffle.
    let order: Int
}

struct WindowSnapshot: Equatable {
    var windows: [TrackedWindow] = []
    var focused: CGWindowID?
}

/// The windows of every app with a Dock icon, kept current by Accessibility and workspace notifications.
/// Nothing is polled: when no window changes, nothing runs. It only runs while someone is subscribed.
final class WindowTracker {
    static let shared = WindowTracker()

    private let queue = DispatchQueue(label: "hoverfocus.windows", qos: .userInitiated)
    // Main thread.
    private var subscribers: [String: (WindowSnapshot) -> Void] = [:]
    private var workspace: [NSObjectProtocol] = []
    // `queue`.
    private var apps: [pid_t: App] = [:]
    private var pending: [pid_t: DispatchWorkItem] = [:]
    private var focused: CGWindowID?
    private var published = WindowSnapshot()
    private var nextOrder = 0
    private var running = false

    private struct App {
        let name: String
        let bundleID: String?
        var hidden: Bool
        var observer: AXObserver?
        var windows: [CGWindowID: (window: AXWindow, info: TrackedWindow)] = [:]
    }

    private static let notifications = [
        kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification, kAXUIElementDestroyedNotification,
        kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification, kAXTitleChangedNotification,
        kAXWindowMovedNotification, kAXWindowResizedNotification,
    ]

    // MARK: - Main thread

    func subscribe(_ id: String, handler: @escaping (WindowSnapshot) -> Void) {
        subscribers[id] = handler
        if workspace.isEmpty {
            start()
        } else {
            queue.async {
                let snapshot = self.published
                DispatchQueue.main.async { self.subscribers[id]?(snapshot) }
            }
        }
    }

    func unsubscribe(_ id: String) {
        subscribers[id] = nil
        guard subscribers.isEmpty else { return }
        workspace.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspace = []
        queue.async {
            self.running = false
            self.apps.keys.forEach { self.forget($0) }
            self.pending.values.forEach { $0.cancel() }
            self.pending = [:]
            self.published = WindowSnapshot()
        }
    }

    /// Ask again for everything, after sleep or a display change.
    func refresh() {
        guard !subscribers.isEmpty else { return }
        let running = NSWorkspace.shared.runningApplications
        queue.async {
            running.forEach { self.watch($0) }
            self.apps.keys.forEach { self.schedule($0, after: 0) }
        }
    }

    /// The live window behind a tracked one, to act on.
    func window(_ id: CGWindowID, then body: @escaping (AXWindow) -> Void) {
        queue.async {
            if let found = self.apps.values.lazy.compactMap({ $0.windows[id]?.window }).first { body(found) }
        }
    }

    private func start() {
        let center = NSWorkspace.shared.notificationCenter
        func observe(_ name: NSNotification.Name, _ body: @escaping (NSRunningApplication) -> Void) {
            workspace.append(center.addObserver(forName: name, object: nil, queue: .main) { note in
                if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { body(app) }
            })
        }
        observe(NSWorkspace.didLaunchApplicationNotification) { app in self.queue.async { self.watch(app) } }
        observe(NSWorkspace.didTerminateApplicationNotification) { app in
            self.queue.async {
                self.forget(app.processIdentifier)
                self.publish()
            }
        }
        observe(NSWorkspace.didActivateApplicationNotification) { app in
            // Our own settings window is not listed, and asking about it from here could stall.
            guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            self.queue.async {
                self.watch(app)
                self.focused = AXWindow.focusedID(pid: app.processIdentifier)
                self.schedule(app.processIdentifier, after: 0.05)
            }
        }
        for name in [NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            observe(name) { app in
                let hidden = app.isHidden
                self.queue.async {
                    self.apps[app.processIdentifier]?.hidden = hidden
                    self.schedule(app.processIdentifier, after: 0.05)
                }
            }
        }
        workspace.append(center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
            self.refresh()
        })
        let running = NSWorkspace.shared.runningApplications
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        queue.async {
            self.running = true
            running.forEach { self.watch($0) }
            self.focused = front.flatMap { AXWindow.focusedID(pid: $0) }
        }
    }

    // MARK: - Queue

    private func watch(_ app: NSRunningApplication, attempt: Int = 0) {
        let pid = app.processIdentifier
        guard running, !app.isTerminated, app.activationPolicy == .regular, pid != ProcessInfo.processInfo.processIdentifier,
              apps[pid]?.observer == nil else { return }
        var entry = apps[pid] ?? App(name: app.localizedName ?? "", bundleID: app.bundleIdentifier, hidden: app.isHidden)

        var observer: AXObserver?
        let callback: AXObserverCallback = { _, element, name, refcon in
            let tracker = Unmanaged<WindowTracker>.fromOpaque(refcon!).takeUnretainedValue()
            var pid: pid_t = 0
            AXUIElementGetPid(element, &pid)
            let focusChange = name as String == kAXFocusedWindowChangedNotification
            // Moves and resizes arrive in streams; wait for them to stop.
            let settle = [kAXWindowMovedNotification, kAXWindowResizedNotification].contains(name as String) ? 0.25 : 0.08
            tracker.queue.async {
                if focusChange { tracker.focused = AXWindow.focusedID(pid: pid) }
                tracker.schedule(pid, after: settle)
            }
        }
        var complete = AXObserverCreate(pid, callback, &observer) == .success
        if complete, let observer {
            let element = AXUIElementCreateApplication(pid)
            let refcon = Unmanaged.passUnretained(self).toOpaque()
            for name in Self.notifications {
                let result = AXObserverAddNotification(observer, element, name as CFString, refcon)
                if result == .cannotComplete { complete = false }
            }
        }
        if complete, let observer {
            entry.observer = observer
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        } else if attempt < 4 {
            // A freshly launched app may not be ready to answer yet.
            queue.asyncAfter(deadline: .now() + Double(attempt + 1)) { self.watch(app, attempt: attempt + 1) }
        }
        apps[pid] = entry
        schedule(pid, after: 0.1)
    }

    private func forget(_ pid: pid_t) {
        if let observer = apps[pid]?.observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        apps[pid] = nil
        pending[pid]?.cancel()
        pending[pid] = nil
    }

    private func schedule(_ pid: pid_t, after: TimeInterval, retries: Int = 6) {
        guard running, apps[pid] != nil else { return }
        pending[pid]?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.read(pid, retries: retries) }
        pending[pid] = item
        queue.asyncAfter(deadline: .now() + after, execute: item)
    }

    private func read(_ pid: pid_t, retries: Int) {
        pending[pid] = nil
        guard var app = apps[pid] else { return }
        guard let listed = AXWindow.listed(pid: pid) else {
            // Busy, usually animating: keep what we had and ask again shortly.
            if retries > 0 { schedule(pid, after: 0.35, retries: retries - 1) }
            return
        }
        var windows: [CGWindowID: (window: AXWindow, info: TrackedWindow)] = [:]
        var unsettled = false
        for window in listed {
            let known = app.windows[window.id]?.info
            let minimized = window.isMinimized
            // Halfway through minimizing, a window says it is neither standard nor minimized.
            guard window.isStandard || minimized || known != nil else { continue }
            if !window.isStandard && !minimized { unsettled = true }
            let frame = minimized ? (known?.frame ?? window.frame ?? .zero) : (window.frame ?? known?.frame ?? .zero)
            let order = known?.order ?? nextOrder
            if known == nil {
                nextOrder += 1
                if let observer = app.observer {
                    AXObserverAddNotification(observer, window.element, kAXUIElementDestroyedNotification as CFString,
                                              Unmanaged.passUnretained(self).toOpaque())
                }
            }
            windows[window.id] = (window, TrackedWindow(id: window.id, pid: pid, appName: app.name, bundleID: app.bundleID,
                                                        title: window.title, frame: frame, isMinimized: minimized,
                                                        isAppHidden: app.hidden, order: order))
        }
        app.windows = windows
        apps[pid] = app
        // Ask again which window has focus, now that the app is answering: at the time of the notification
        // it may have been animating, or (Electron) not yet caught up.
        if AXWindow.isActive(pid: pid) {
            if let current = AXWindow.focusedID(pid: pid) {
                focused = current
            } else if windows.values.contains(where: { !$0.info.isMinimized }) {
                unsettled = true
            }
        }
        if unsettled && retries > 0 { schedule(pid, after: 0.35, retries: retries - 1) }
        publish()
    }

    private func publish() {
        let all = apps.values.flatMap { $0.windows.values.map(\.info) }.sorted { $0.order < $1.order }
        let snapshot = WindowSnapshot(windows: all, focused: focused.flatMap { id in all.contains { $0.id == id } ? id : nil })
        guard snapshot != published else { return }
        published = snapshot
        DispatchQueue.main.async { self.subscribers.values.forEach { $0(snapshot) } }
    }
}
