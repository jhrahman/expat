import Cocoa

/// Alt+Tab for windows. A key tap hears the shortcut and, while the switcher is open, the keys that steer it;
/// everything else it lets through at once. The session itself runs on the main thread.
final class WindowSwitcher {
    /// What the tap thread and the main thread both need to know. Behind a lock.
    private final class Gate {
        private let lock = NSLock()
        private var _active = false
        private var _trigger = CGEventFlags.maskAlternate

        var active: Bool {
            get { lock.lock(); defer { lock.unlock() }; return _active }
            set { lock.lock(); _active = newValue; lock.unlock() }
        }
        var trigger: CGEventFlags {
            get { lock.lock(); defer { lock.unlock() }; return _trigger }
            set { lock.lock(); _trigger = newValue; lock.unlock() }
        }
    }

    private let settings = SwitcherSettings.shared
    private let gate = Gate()
    private let panel = SwitcherPanel()
    private let switchQueue = DispatchQueue(label: "expat.switcher", qos: .userInitiated)
    private lazy var tap = EventTap(types: [.keyDown, .keyUp, .flagsChanged]) { [weak self] type, event in
        guard let self else { return event }
        return self.handle(type, event)
    }
    private var running = false
    private var observer: Any?
    // Main thread.
    private var snapshot = WindowSnapshot()
    private var recent: [CGWindowID] = []
    private var session = SwitcherRules.Session()
    private var items: [SwitcherRules.Entry] = []
    private var showTimer: DispatchWorkItem?
    private var releaseTimer: DispatchWorkItem?
    /// Pictures taken this session and the ones from the last, so a tile is not empty while a new one is taken.
    private var pictures: [CGWindowID: NSImage] = [:]
    /// Tells a late picture from an earlier session apart from the current one.
    private var sessionNumber = 0

    private static let tabKey = 48, escapeKey = 53, leftKey = 123, rightKey = 124, downKey = 125, upKey = 126

    func start() {
        guard !running else { return }
        running = true
        Log.debug("switcher starting, trusted=\(AXIsProcessTrusted())")
        applyTrigger()
        observer = settings.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            DispatchQueue.main.async { self?.applyTrigger() }
        }
        WindowTracker.shared.subscribe("switcher") { [weak self] snapshot in self?.tracked(snapshot) }
        if !tap.start() { Log.debug("switcher: the key tap was refused (Accessibility?)") }
    }

    func stop() {
        guard running else { return }
        running = false
        observer = nil
        gate.active = false
        tap.stop()
        WindowTracker.shared.unsubscribe("switcher")
        session = SwitcherRules.Session()
        finish()
        panel.release()
        pictures = [:]
        recent = []
        snapshot = WindowSnapshot()
    }

    func reset() {
        gate.active = false
        DispatchQueue.main.async {
            self.session = SwitcherRules.Session()
            self.finish()
        }
    }

    private func applyTrigger() {
        gate.trigger = settings.trigger == .option ? .maskAlternate : .maskControl
    }

    // MARK: - Keys (tap thread)

    private func handle(_ type: CGEventType, _ event: CGEvent) -> CGEvent? {
        let key = Int(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags
        switch type {
        case .flagsChanged:
            if gate.active, !flags.contains(gate.trigger) {
                gate.active = false
                send(.release)
            }
            return event
        case .keyUp:
            return gate.active ? nil : event
        case .keyDown:
            if gate.active {
                // A lost release would leave the keyboard swallowed, so the modifier is checked on every key.
                guard CGEventSource.flagsState(.combinedSessionState).contains(gate.trigger) else {
                    gate.active = false
                    send(.release)
                    return event
                }
                switch key {
                case Self.tabKey: send(flags.contains(.maskShift) ? .previous : .next)
                case Self.leftKey, Self.upKey: send(.previous)
                case Self.rightKey, Self.downKey: send(.next)
                case Self.escapeKey:
                    gate.active = false
                    send(.escape)
                default: break
                }
                return nil
            }
            let held = flags.intersection([.maskAlternate, .maskControl, .maskCommand, .maskShift])
            guard key == Self.tabKey, held.subtracting(.maskShift) == gate.trigger else { return event }
            gate.active = true
            let backwards = held.contains(.maskShift)
            DispatchQueue.main.async { self.begin(backwards: backwards) }
            return nil
        default:
            return event
        }
    }

    private func send(_ input: SwitcherRules.Session.Input) {
        DispatchQueue.main.async { self.apply(input) }
    }

    // MARK: - Session (main thread)

    private func tracked(_ new: WindowSnapshot) {
        snapshot = new
        recent = SwitcherRules.touched(recent, focused: new.focused, alive: Set(new.windows.map(\.id)))
    }

    private func begin(backwards: Bool) {
        guard running else { return }
        finish()
        let displays = ScreenGeometry.displays()
        var area: CGRect?
        if settings.scope == .pointer, let point = CGEvent(source: nil)?.location {
            area = displays.first { $0.frame.contains(point) }?.frame
        }
        let entries = snapshot.windows.map {
            SwitcherRules.Entry(id: $0.id, pid: $0.pid, bundleID: $0.bundleID, appName: $0.appName, title: $0.title,
                                frame: $0.frame, minimized: $0.isMinimized, appHidden: $0.isAppHidden)
        }
        let front = WindowDetector.orderedWindows().map(\.id)
        items = Array(SwitcherRules.offered(SwitcherRules.ordered(entries, recent: recent, front: front),
                                            includeMinimized: settings.includeMinimized, excluded: Set(settings.excluded),
                                            display: area).prefix(40))
        guard !items.isEmpty else {
            gate.active = false
            return
        }
        sessionNumber += 1
        session = SwitcherRules.Session()
        _ = session.handle(.start(count: items.count, backwards: backwards))
        releaseTimer?.cancel()
        // The panel only appears if the key is held a moment, so a quick tap switches with nothing shown.
        let timer = DispatchWorkItem { [weak self] in self?.apply(.timer) }
        showTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: timer)
    }

    private func apply(_ input: SwitcherRules.Session.Input) {
        switch session.handle(input) {
        case .none: break
        case .show(let index):
            showTimer?.cancel()
            panel.onHover = { [weak self] in self?.apply(.hover($0)) }
            panel.onClick = { [weak self] in self?.apply(.click($0)) }
            let badges = SwitcherRules.displayBadges(items.map(\.frame), displays: ScreenGeometry.displays().map(\.frame))
            let wantPreviews = settings.previews && SwitcherCapture.isAllowed
            panel.show(items.enumerated().map { tile($0.element, display: badges[$0.offset]) }, selection: index, on: screen(),
                       previews: wantPreviews)
            if wantPreviews && panel.showsPreviews { takePictures() }
        case .move(let index): panel.select(index)
        case .commit(let index): commit(index)
        case .cancel:
            gate.active = false
            finish()
        }
    }

    /// Pictures of the windows that can give one, handed to the tiles as they arrive.
    private func takePictures() {
        let number = sessionNumber
        let size = SwitcherPanel.previewSize
        let wanted = items.enumerated().filter { !$0.element.minimized && !$0.element.appHidden }.map { (index: $0.offset, id: $0.element.id) }
        SwitcherCapture.capture(wanted, width: size.width, height: size.height, scale: screen().backingScaleFactor) { [weak self] index, image in
            guard let self, number == self.sessionNumber, self.items.indices.contains(index), self.panel.isVisible else { return }
            self.pictures[self.items[index].id] = image
            self.panel.setPreview(image, at: index)
        }
    }

    private func commit(_ index: Int) {
        let chosen = items.indices.contains(index) ? items[index] : nil
        gate.active = false
        finish()
        guard let chosen else { return }
        let current = snapshot.focused
        // The tracker holds the window's Accessibility element; the switch itself waits on the other app.
        WindowTracker.shared.window(chosen.id) { [switchQueue] window in
            switchQueue.async { WindowFocus.bringForward(window, pid: chosen.pid, current: current) }
        }
    }

    /// Closes the panel and its timers. It leaves the gate alone: whoever ends a session closes it, and a new
    /// one has just opened it. The panel's views are freed half a minute after the last use.
    private func finish() {
        showTimer?.cancel()
        panel.hide()
        guard running else { return }
        releaseTimer?.cancel()
        let release = DispatchWorkItem { [weak self] in
            guard let self, !self.gate.active else { return }
            self.panel.release()
            self.pictures = [:]
        }
        releaseTimer = release
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: release)
    }

    private func screen() -> NSScreen {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func tile(_ entry: SwitcherRules.Entry, display: Int?) -> SwitcherTile {
        let icon = NSRunningApplication(processIdentifier: entry.pid)?.icon ?? NSImage()
        return SwitcherTile(title: entry.title, appName: entry.appName, icon: icon, display: display, preview: pictures[entry.id])
    }
}
