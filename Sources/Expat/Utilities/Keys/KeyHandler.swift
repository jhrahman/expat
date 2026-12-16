import Carbon
import Cocoa

/// Windows-style keys. One key tap hears every key press and lets nearly all of them through at once: only
/// ⌘Q (Quit Guard) and, while Finder is in front, ⌘X, ⌘V, Return, F2 and Delete (Finder keys) are looked at.
/// A key the tap acts on is swallowed, and its release with it; the keys it sends in its place carry a mark so
/// the tap lets them pass.
final class KeyHandler {
    private struct Config {
        var finder = KeysRules.FinderOptions()
        var quitGuard = false
        var mode = KeysRules.QuitMode.hold
        var hold = 0.8
        var excluded = Set<String>()
    }

    private static let marker: Int64 = 0x4578_5061
    private static let finderID = "com.apple.finder"
    private static let qKey = 12

    private let settings = KeysSettings.shared
    private let lock = NSLock()
    // Everything below is behind `lock`, except `swallowedUp`.
    private var config = Config()
    private var front: (pid: pid_t, bundleID: String?) = (0, nil)
    private var quit = KeysRules.QuitGuard()
    private var cutMark: Int?
    /// Tap thread only: keys whose press was swallowed, so their release is too.
    private var swallowedUp = Set<Int>()

    private let queue = DispatchQueue(label: "expat.keys", qos: .userInteractive)
    private lazy var tap = EventTap(types: [.keyDown, .keyUp, .flagsChanged]) { [weak self] type, event in
        guard let self else { return event }
        return self.handle(type, event)
    }
    private var running = false
    private var observer: Any?
    private var workspace: NSObjectProtocol?
    private var holdTimer: DispatchWorkItem?

    func start() {
        guard !running else { return }
        running = true
        Log.debug("keys starting, trusted=\(AXIsProcessTrusted())")
        let current = NSWorkspace.shared.frontmostApplication
        lock.lock(); front = (current?.processIdentifier ?? 0, current?.bundleIdentifier); lock.unlock()
        workspace = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                                      object: nil, queue: .main) { [weak self] note in
            guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self.lock.lock()
            self.front = (app.processIdentifier, app.bundleIdentifier)
            self.quit.reset()
            self.lock.unlock()
            self.cancelHold()
        }
        observer = settings.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        refresh()
    }

    func stop() {
        guard running else { return }
        running = false
        observer = nil
        if let workspace { NSWorkspace.shared.notificationCenter.removeObserver(workspace) }
        workspace = nil
        tap.stop()
        cancelHold()
        lock.lock(); quit.reset(); cutMark = nil; lock.unlock()
    }

    func reset() {
        lock.lock(); quit.reset(); lock.unlock()
        DispatchQueue.main.async { self.cancelHold() }
    }

    /// Takes the settings in, and keeps the tap running only while something needs it. Main thread.
    private func refresh() {
        guard running else { return }
        var next = Config()
        next.finder = settings.finderOptions
        next.quitGuard = settings.quitGuard
        next.mode = settings.quitMode
        next.hold = settings.quitHold.rawValue
        next.excluded = Set(settings.quitExcluded)
        lock.lock(); config = next; lock.unlock()
        if next.finder.any || next.quitGuard {
            if !tap.isRunning, !tap.start() { Log.debug("keys: the key tap was refused (Accessibility?)") }
        } else {
            tap.stop()
        }
    }

    // MARK: - The tap

    private func handle(_ type: CGEventType, _ event: CGEvent) -> CGEvent? {
        if event.getIntegerValueField(.eventSourceUserData) == Self.marker { return event }
        let key = Int(event.getIntegerValueField(.keyboardEventKeycode))
        switch type {
        case .keyUp:
            guard swallowedUp.remove(key) != nil else { return event }
            if key == Self.qKey { quitReleased() }
            return nil
        case .flagsChanged:
            if !event.flags.contains(.maskCommand) { quitReleased() }
            return event
        case .keyDown:
            return keyDown(key, event)
        default:
            return event
        }
    }

    private func keyDown(_ key: Int, _ event: CGEvent) -> CGEvent? {
        lock.lock()
        let config = self.config, front = self.front
        lock.unlock()
        let mods = Self.mods(event.flags)
        // Nothing here concerns a key without ⌘, other than Finder's plain keys.
        guard mods.contains(.command) || front.bundleID == Self.finderID else { return event }
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let character = Self.character(of: event, key: key)

        if config.quitGuard, KeysRules.isQuit(character: character, mods: mods), front.pid != 0,
           front.pid != ProcessInfo.processInfo.processIdentifier,
           let bundle = front.bundleID, bundle != Self.finderID, !config.excluded.contains(bundle) {
            return quitPress(key, event, pid: front.pid, config: config, isRepeat: isRepeat)
        }
        guard front.bundleID == Self.finderID, config.finder.any,
              let action = KeysRules.finderAction(keyCode: key, character: character, mods: mods, options: config.finder)
        else { return event }
        if isRepeat { return swallow(key) }
        return finderKey(action, key, event, pid: front.pid)
    }

    private func swallow(_ key: Int) -> CGEvent? {
        swallowedUp.insert(key)
        return nil
    }

    // MARK: - Quit Guard

    private func quitPress(_ key: Int, _ event: CGEvent, pid: pid_t, config: Config, isRepeat: Bool) -> CGEvent? {
        lock.lock()
        let output = quit.press(pid: pid, now: ProcessInfo.processInfo.systemUptime, mode: config.mode, isRepeat: isRepeat)
        lock.unlock()
        switch output {
        case .pass, .cancelHold, .quit:
            return event
        case .swallow:
            return swallow(key)
        case .startHold:
            DispatchQueue.main.async { self.beginHold(pid: pid, seconds: config.hold) }
            return swallow(key)
        case .askAgain:
            DispatchQueue.main.async { KeyHint.shared.show("Press ⌘Q again to quit \(Self.name(of: pid))", for: 1.0) }
            return swallow(key)
        }
    }

    /// Q or ⌘ was let go: a hold that has not finished is dropped.
    private func quitReleased() {
        lock.lock()
        let output = quit.release()
        lock.unlock()
        if output == .cancelHold { DispatchQueue.main.async { self.cancelHold() } }
    }

    private func beginHold(pid: pid_t, seconds: TimeInterval) {
        holdTimer?.cancel()
        KeyHint.shared.show("Hold ⌘Q to quit \(Self.name(of: pid))", hold: seconds, for: 0.25)
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let output = self.quit.holdElapsed()
            self.lock.unlock()
            guard output == .quit else { return }
            KeyHint.shared.hide()
            // The app's own Quit, so it still asks about unsaved work.
            NSRunningApplication(processIdentifier: pid)?.terminate()
        }
        holdTimer = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func cancelHold() {
        holdTimer?.cancel()
        holdTimer = nil
        KeyHint.shared.hide()
    }

    // MARK: - Finder keys

    private func finderKey(_ action: KeysRules.Finder, _ key: Int, _ event: CGEvent, pid: pid_t) -> CGEvent? {
        if action == .paste {
            lock.lock(); let mark = cutMark; lock.unlock()
            // Nothing was cut, or something was copied since: an ordinary paste.
            guard KeysRules.cutIsPending(mark: mark, pasteboardCount: NSPasteboard.general.changeCount) else { return event }
        }
        // Typing into a name or a search is left alone. Asked now, as a remembered focus goes stale; if Finder
        // does not answer, so is the key.
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.08)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused) == .success, let element = focused else { return event }
        func attribute(_ name: String) -> String? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(element as! AXUIElement, name as CFString, &value) == .success ? value as? String : nil
        }
        if KeysRules.isTextRole(role: attribute(kAXRoleAttribute), subrole: attribute(kAXSubroleAttribute)) { return event }

        switch action {
        case .cut:
            Self.send(kVK_ANSI_C, [.maskCommand])
            queue.asyncAfter(deadline: .now() + 0.12) { self.markCut() }
        case .paste:
            Self.send(kVK_ANSI_V, [.maskCommand, .maskAlternate])
            lock.lock(); cutMark = nil; lock.unlock()
        case .open: Self.send(kVK_ANSI_O, [.maskCommand])
        case .rename: Self.send(kVK_Return, [])
        case .trash: Self.send(kVK_Delete, [.maskCommand])
        }
        return swallow(key)
    }

    /// Once Finder has copied, the pasteboard's change count marks the cut. Copying anything else changes it,
    /// which ends the cut with no timer to watch it.
    private func markCut() {
        let board = NSPasteboard.general
        let files = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.count ?? 0
        lock.lock(); cutMark = files > 0 ? board.changeCount : nil; lock.unlock()
        guard files > 0 else { return }
        DispatchQueue.main.async {
            KeyHint.shared.show("\(files) item\(files == 1 ? "" : "s") cut. Press ⌘V in a folder to move \(files == 1 ? "it" : "them")", for: 2.4)
        }
    }

    // MARK: - Helpers

    /// Sends a key press (down and up) that the tap lets through.
    private static func send(_ key: Int, _ flags: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(key), keyDown: down) else { continue }
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: marker)
            event.post(tap: .cgSessionEventTap)
        }
    }

    private static func mods(_ flags: CGEventFlags) -> KeysRules.Mods {
        var mods = KeysRules.Mods()
        if flags.contains(.maskCommand) { mods.insert(.command) }
        if flags.contains(.maskShift) { mods.insert(.shift) }
        if flags.contains(.maskAlternate) { mods.insert(.option) }
        if flags.contains(.maskControl) { mods.insert(.control) }
        return mods
    }

    /// The key's letter without modifiers. On a layout without Latin letters, the letter it has on a US keyboard.
    private static func character(of event: CGEvent, key: Int) -> String {
        var length = 0
        var buffer = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &buffer)
        let typed = String(utf16CodeUnits: buffer, count: length).lowercased()
        // ⌘ changes what the string holds on some layouts, so the unmodified key is taken from the key code.
        if typed.count == 1, let scalar = typed.unicodeScalars.first, scalar.isASCII, scalar.properties.isAlphabetic { return typed }
        switch key {
        case kVK_ANSI_X: return "x"
        case kVK_ANSI_V: return "v"
        case kVK_ANSI_Q: return "q"
        default: return typed
        }
    }

    private static func name(of pid: pid_t) -> String { NSRunningApplication(processIdentifier: pid)?.localizedName ?? "this app" }
}
