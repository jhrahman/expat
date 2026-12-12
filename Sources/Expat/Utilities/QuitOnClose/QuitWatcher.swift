import Cocoa

/// Quits a chosen app once its last window has gone. Event driven: it looks at an app when one of its
/// windows disappears, when its window buttons are clicked, and when it stops being the active app.
final class QuitWatcher {
    private let settings: QuitSettings
    private let queue = DispatchQueue(label: "expat.quit")
    /// An app that just launched may close a splash window before it opens its real one.
    private let launchGrace: TimeInterval
    #if DEV
    private let probesOnly = true
    #else
    private let probesOnly = false
    #endif

    // Main thread.
    private var running = false
    private var windows: [pid_t: [CGRect]] = [:]
    /// Apps seen with a window. Anything else is none of our business.
    private var hadWindow: Set<pid_t> = []
    private var pending: [pid_t: DispatchWorkItem] = [:]
    private var observers: [NSObjectProtocol] = []

    init(settings: QuitSettings = .shared, launchGrace: TimeInterval = 8) {
        self.settings = settings
        self.launchGrace = launchGrace
    }

    func start() {
        guard !running else { return }
        running = true
        WindowTracker.shared.subscribe("quitOnClose") { [weak self] in self?.update($0) }
        EventHub.shared.subscribe("quitOnClose", to: .leftMouseUp) { [weak self] _ in self?.clicked() }
        let center = NSWorkspace.shared.notificationCenter
        for (name, gone) in [(NSWorkspace.didDeactivateApplicationNotification, false),
                             (NSWorkspace.didTerminateApplicationNotification, true)] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                let pid = app.processIdentifier
                if gone { self.forget(pid) } else if self.hadWindow.contains(pid), self.windows[pid] == nil { self.schedule(pid) }
            })
        }
    }

    func stop() {
        guard running else { return }
        running = false
        WindowTracker.shared.unsubscribe("quitOnClose")
        EventHub.shared.unsubscribe("quitOnClose")
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers = []
        reset()
        hadWindow = []
        windows = [:]
    }

    /// After sleep or a display change, windows come and go on their own: nothing waiting is acted on.
    /// What was seen is kept, since the tracker only reports again when something changes.
    func reset() {
        pending.values.forEach { $0.cancel() }
        pending = [:]
        if running { WindowTracker.shared.refresh() }
    }

    private func forget(_ pid: pid_t) {
        hadWindow.remove(pid)
        windows[pid] = nil
        pending.removeValue(forKey: pid)?.cancel()
    }

    private func update(_ snapshot: WindowSnapshot) {
        let now = Dictionary(grouping: snapshot.windows, by: \.pid).mapValues { $0.map(\.frame) }
        let emptied = windows.keys.filter { now[$0] == nil }
        windows = now
        hadWindow.formUnion(now.keys)
        for pid in now.keys { pending.removeValue(forKey: pid)?.cancel() }
        emptied.forEach { schedule($0) }
    }

    private func clicked() {
        guard let app = NSWorkspace.shared.frontmostApplication, let frames = windows[app.processIdentifier] else { return }
        let mouse = NSEvent.mouseLocation
        let point = CGPoint(x: mouse.x, y: ScreenGeometry.primaryHeight - mouse.y)
        if frames.contains(where: { QuitRules.isWindowButtons(point, window: $0) }) { schedule(app.processIdentifier) }
    }

    private func isTarget(_ app: NSRunningApplication) -> Bool {
        QuitRules.isTarget(app.bundleIdentifier, mode: settings.config.mode, apps: settings.config.apps, probesOnly: probesOnly)
    }

    private func schedule(_ pid: pid_t, attempt: Int = 0) {
        guard running, hadWindow.contains(pid), let app = NSRunningApplication(processIdentifier: pid), isTarget(app) else { return }
        pending.removeValue(forKey: pid)?.cancel()
        let age = -(app.launchDate?.timeIntervalSinceNow ?? -.infinity)
        let wait = max(settings.config.delay, launchGrace - age)
        let item = DispatchWorkItem { [weak self] in self?.check(app, attempt: attempt) }
        pending[pid] = item
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: item)
    }

    private func check(_ app: NSRunningApplication, attempt: Int) {
        let pid = app.processIdentifier
        pending[pid] = nil
        // Hidden with Command H: the windows are still there for the user.
        guard running, !app.isTerminated, !app.isHidden, isTarget(app) else { return }
        queue.async { [weak self] in
            // Everything the app lists counts, dialogs and minimized windows included.
            guard let listed = AXWindow.listed(pid: pid) else {
                DispatchQueue.main.async { if attempt < 4 { self?.schedule(pid, attempt: attempt + 1) } }
                return
            }
            guard listed.isEmpty, !Self.hasOtherWindow(pid: pid) else { return }
            DispatchQueue.main.async {
                guard let self, self.running, !app.isTerminated, !app.isHidden, self.windows[pid] == nil else { return }
                Log.debug("quit on close: \(app.bundleIdentifier ?? "?")")
                self.hadWindow.remove(pid)
                // A normal quit, so the app can still ask about unsaved work.
                app.terminate()
            }
        }
    }

    private static func hasOtherWindow(pid: pid_t) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let mine: [QuitRules.ListedWindow] = list.compactMap { info in
            guard (info[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = info[kCGWindowBounds as String],
                  let frame = CGRect(dictionaryRepresentation: bounds as! CFDictionary) else { return nil }
            return QuitRules.ListedWindow(layer: info[kCGWindowLayer as String] as? Int ?? 0,
                                          alpha: info[kCGWindowAlpha as String] as? Double ?? 1,
                                          size: frame.size, onScreen: info[kCGWindowIsOnscreen as String] as? Bool ?? false,
                                          spaces: SkyLight.spaces(of: id))
        }
        return QuitRules.hasOtherWindow(mine, visible: SkyLight.visibleSpaces())
    }
}
