import Cocoa

/// One display as the panel and settings show it.
struct DisplayState: Identifiable, Equatable {
    var info: DisplayInfo
    var key: String
    var name: String
    /// Slider position; nil until read.
    var brightness = 1.0
    /// How brightness is changed.
    var apple = false
    var controls: [DisplayRules.Code: (current: UInt16, max: UInt16)] = [:]
    var modes: [DisplayRules.Mode] = []
    var mode: DisplayRules.Mode?
    var id: CGDirectDisplayID { info.id }
    /// How far the picture itself is darkened; 1 is not at all.
    var picture = 1.0
    /// Brightness through the cable rather than only by darkening the picture.
    var hasHardware: Bool { apple || controls[.brightness] != nil }

    func value(_ code: DisplayRules.Code) -> Double? {
        controls[code].map { $0.max > 0 ? Double($0.current) / Double($0.max) : 0 }
    }

    static func == (a: DisplayState, b: DisplayState) -> Bool {
        a.info == b.info && a.name == b.name && a.brightness == b.brightness && a.apple == b.apple && a.mode == b.mode
            && a.modes == b.modes && a.controls.mapValues { $0.current } == b.controls.mapValues { $0.current }
    }
}

/// Tools that manage the same screens; two at once work against each other.
enum DisplayRival {
    static func running() -> String? {
        let known = ["pro.betterdisplay.BetterDisplay": "BetterDisplay", "fyi.lunar.Lunar": "Lunar",
                     "me.guillaumeb.MonitorControl": "MonitorControl"]
        return NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier.flatMap { known[$0] } }.first
    }
}

/// A change to the screen that goes back by itself unless the user keeps it.
struct PendingChange: Equatable {
    let id = UUID()
    let title: String
    let display: CGDirectDisplayID
    let deadline: Date
    static func == (a: PendingChange, b: PendingChange) -> Bool { a.id == b.id }
}

/// Displays and what can be done with them. Nothing runs while idle: macOS reports when screens change.
/// Main thread; the slow monitor channel has a queue of its own.
final class DisplayModel: ObservableObject {
    static let shared = DisplayModel(hardware: SystemDisplays(), settings: .shared)
    static let confirmTime: TimeInterval = 15

    @Published private(set) var displays: [DisplayState] = []
    /// A change waiting for "keep"; the question goes the moment this does.
    @Published private(set) var pending: PendingChange? {
        didSet { if pending == nil && oldValue != nil { ask?(nil) } }
    }
    @Published private(set) var problem: String?
    /// What views show about the system, read when screens change and not on every redraw: asking macOS
    /// for these costs a disk scan or a framework load.
    @Published private(set) var profiles: [ColorProfile] = []
    @Published private(set) var activeProfile: [CGDirectDisplayID: URL] = [:]
    @Published private(set) var rotatable: Set<CGDirectDisplayID> = []
    /// A tool that manages the same screens, if one is running.
    @Published private(set) var rival: String?
    /// A profile is being applied to this display.
    @Published private(set) var applyingProfile: Set<CGDirectDisplayID> = []
    /// What the graphics chip holds for monitors, and whether it lets Expat change it.
    @Published private(set) var ditherOn = true
    @Published private(set) var ditherResult: DitherResult?

    let hardware: DisplayHardware
    let sound: MonitorSound
    private let settings: DisplaySettings
    private let bus = DispatchQueue(label: "expat.ddc", qos: .userInitiated)
    private let colorQueue = DispatchQueue(label: "expat.profile", qos: .userInitiated)
    /// Displays that HiDPI was already brought back on since they were connected.
    private var sharpTried: Set<CGDirectDisplayID> = []
    private var wakeObserver: NSObjectProtocol?
    /// Seconds of the fade around a profile change; zero in tests that look at the end state only.
    var fadeTime: TimeInterval = 0.32
    private var running = false
    private var watchers = 0
    private var undo: (() -> Void)?
    private var keep: (() -> Void)?
    private var expiry: DispatchWorkItem?
    /// The latest value waiting to be sent, so a dragged slider does not queue hundreds.
    private var waiting: [String: (CGDirectDisplayID, DisplayRules.Code, UInt16)] = [:]
    private var changed: DispatchWorkItem?
    private var observing = false
    /// Shows the keep-or-revert question, or with nil takes it away; the app's window, or nothing in tests.
    var ask: ((PendingChange?) -> Void)?

    init(hardware: DisplayHardware, settings: DisplaySettings, sound: MonitorSound = SoftwareSound.shared) {
        self.sound = sound
        self.hardware = hardware
        self.settings = settings
    }

    // MARK: - Life

    func start() {
        guard !running else { return }
        running = true
        observe()
        refresh()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // The chip starts dithering again after sleep.
            guard let self, self.running, self.settings.noDithering else { return }
            self.hardware.setDithering(false)
        }
    }

    /// Gives the screen back as it was.
    func stop() {
        guard running else { return }
        running = false
        revert()
        for state in displays where settings.dimmed[state.key] != nil || settings.contrast[state.key] != nil {
            hardware.tone(dim: 1, contrast: 1, of: state.id)
        }
        if settings.noDithering { hardware.setDithering(true); ditherOn = true }
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        sound.stop()
        observe()
    }

    func watch(_ on: Bool) {
        watchers = max(0, watchers + (on ? 1 : -1))
        observe()
        if on {
            profiles = hardware.profiles()
            refresh()
        }
    }

    private static let callback: CGDisplayReconfigurationCallBack = { _, flags, context in
        guard !flags.contains(.beginConfigurationFlag), let context else { return }
        let model = Unmanaged<DisplayModel>.fromOpaque(context).takeUnretainedValue()
        DispatchQueue.main.async { model.screensChanged() }
    }

    private func observe() {
        let wanted = running || watchers > 0
        guard wanted != observing else { return }
        observing = wanted
        let context = Unmanaged.passUnretained(self).toOpaque()
        if wanted { CGDisplayRegisterReconfigurationCallback(Self.callback, context) }
        else { CGDisplayRemoveReconfigurationCallback(Self.callback, context) }
    }

    /// Changes come in bursts: read once they are over.
    func screensChanged() {
        sharpTried = []
        rotatable = []
        changed?.cancel()
        let item = DispatchWorkItem { [weak self] in
            (self?.hardware as? SystemDisplays)?.rescan()
            self?.refresh()
        }
        changed = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: item)
    }

    // MARK: - Reading

    func refresh() {
        let all = hardware.displays()
        let identities = all.map(\.identity)
        if running { carrySettingsOver(all, identities) }
        var next: [DisplayState] = []
        for (index, info) in all.enumerated() {
            let key = DisplayRules.nameKey(info.identity, among: identities, index: index)
            var state = displays.first { $0.key == key && $0.id == info.id }
                ?? DisplayState(info: info, key: key, name: info.name)
            state.info = info
            let twins = all.filter { $0.name == info.name }
            let numbered = twins.count > 1 ? "\(info.name) \((twins.firstIndex { $0.id == info.id } ?? 0) + 1)" : info.name
            state.name = settings.names[key].flatMap { $0.isEmpty ? nil : $0 } ?? numbered
            state.modes = hardware.modes(of: info.id)
            state.mode = hardware.currentMode(of: info.id)
            if let value = hardware.brightness(of: info.id) {
                state.apple = true
                state.brightness = value
            } else if let level = settings.dimmed[key] {
                state.brightness = level
            }
            next.append(state)
        }
        if next != displays { displays = next }
        for state in next {
            if !state.apple && !state.info.builtIn { readControls(state.id) }
            if running {
                if let level = settings.dimmed[state.key], !state.apple {
                    let picture = DisplayRules.level(level, hardware: state.hasHardware, extra: settings.extraDimming).picture
                    update(state.id) { $0.picture = picture }
                }
                if settings.dimmed[state.key] != nil || settings.contrast[state.key] != nil { applyTone(state.id) }
            }
        }
        // A reconnected monitor starts dithering again.
        if running && settings.noDithering && hardware.dithering() == true { hardware.setDithering(false) }
        readSystem(next)
        bringBackSharpness(next)
    }

    /// A monitor that reports another identity than before keeps what was saved for it. Only a lookup in
    /// settings already in memory, and only for a monitor not recorded yet or without settings.
    private func carrySettingsOver(_ all: [DisplayInfo], _ identities: [DisplayRules.Identity]) {
        let keys = all.enumerated().map { DisplayRules.nameKey($0.element.identity, among: identities, index: $0.offset) }
        let externals = all.filter { !$0.builtIn }.count
        var seen = settings.seen
        let before = seen
        for (index, info) in all.enumerated() where !info.builtIn {
            let key = keys[index]
            let panel = "\(Int(min(info.native.width, info.native.height)))x\(Int(max(info.native.width, info.native.height)))"
            if seen[key] == nil || !settings.hasSettings(key),
               let old = DisplayRules.carryOver(key: key, panel: panel, connected: Set(keys), saved: settings.savedKeys,
                                                seen: seen, externals: externals) {
                Log.debug("displays: \(old) is now \(key), its settings follow")
                settings.move(from: old, to: key)
                seen[old] = nil
            }
            seen[key] = panel
        }
        if seen != before { settings.seen = seen }
    }

    /// The slow questions views would otherwise ask on every redraw. Only while something shows them.
    private func readSystem(_ all: [DisplayState]) {
        guard watchers > 0 else { return }
        let known = Dictionary(all.compactMap { state in hardware.profile(of: state.id).map { (state.id, $0) } },
                               uniquingKeysWith: { a, _ in a })
        if known != activeProfile { activeProfile = known }
        let turn = Set(all.filter { !$0.info.builtIn && hardware.canRotate($0.id) }.map(\.id))
        if turn != rotatable { rotatable = turn }
        let found = DisplayRival.running()
        if found != rival { rival = found }
        let on = hardware.dithering() ?? !settings.noDithering
        if on != ditherOn { ditherOn = on }
    }

    /// A monitor the user chose HiDPI for goes back to it after macOS dropped the mode, as on reconnecting.
    private func bringBackSharpness(_ all: [DisplayState]) {
        guard running, pending == nil else { return }
        for state in all where settings.sharp[state.key] == true && !state.info.builtIn && !sharpTried.contains(state.id)
            && state.mode?.isSharp == false && !state.modes.isEmpty {
            // Not tried for good until macOS lists a sharp mode: the next screen change looks again.
            guard canSharpen(state.id) else { continue }
            sharpTried.insert(state.id)
            Log.debug("displays: HiDPI back on for \(state.key)")
            setHiDPI(true, of: state.id)
        }
    }

    /// Reads a monitor's settings again, after a setting of ours that changes what is offered.
    func forgetControls() {
        asked = []
        for state in displays { update(state.id) { $0.controls = [:] } }
        refresh()
    }

    /// Asks a monitor what it can do, once for each time it is plugged in.
    private var asked: Set<CGDirectDisplayID> = []

    private func readControls(_ id: CGDirectDisplayID) {
        guard !asked.contains(id) else { return }
        asked.insert(id)
        let hardware = self.hardware
        bus.async {
            var read: [DisplayRules.Code: (current: UInt16, max: UInt16)] = [:]
            for code in DisplayRules.Code.allCases {
                if let value = hardware.control(code, of: id) { read[code] = value }
                // A monitor that does not answer for brightness answers for nothing.
                if code == .brightness && read.isEmpty { break }
            }
            DispatchQueue.main.async { [read] in
                var found = read
                if found.isEmpty {
                    self.asked.remove(id)
                    // A monitor that takes orders without answering, if the user says so. Nothing is sent
                    // until a slider is moved.
                    if let state = self.state(id), self.settings.blind.contains(state.key) {
                        found = [.brightness: (100, 100), .volume: (50, 100), .mute: (2, 2)]
                        self.asked.insert(id)
                    }
                }
                self.update(id) { state in
                    state.controls = found
                    if let brightness = found[.brightness], brightness.max > 0, self.settings.dimmed[state.key] == nil {
                        state.brightness = DisplayRules.position(hardware: Double(brightness.current) / Double(brightness.max),
                                                                 extra: self.settings.extraDimming)
                    }
                }
            }
        }
    }

    private func update(_ id: CGDirectDisplayID, _ body: (inout DisplayState) -> Void) {
        guard let i = displays.firstIndex(where: { $0.id == id }) else { return }
        body(&displays[i])
    }

    func state(_ id: CGDirectDisplayID) -> DisplayState? { displays.first { $0.id == id } }

    // MARK: - Brightness and sound

    func setBrightness(_ value: Double, of id: CGDirectDisplayID) {
        guard let state = state(id) else { return }
        let value = min(max(value, 0), 1)
        update(id) { $0.brightness = value }
        if state.apple {
            hardware.setBrightness(value, of: id)
            return
        }
        let level = DisplayRules.level(value, hardware: state.controls[.brightness] != nil, extra: settings.extraDimming)
        if let hardwareLevel = level.hardware, let range = state.controls[.brightness] {
            send(.brightness, UInt16((hardwareLevel * Double(range.max)).rounded()), to: id)
        }
        update(id) { $0.picture = level.picture }
        applyTone(id)
        // Remembered only while it has to be: a darkened picture does not survive a restart by itself.
        if level.picture < 1 || settings.dimmed[state.key] != nil {
            var dimmed = settings.dimmed
            dimmed[state.key] = level.picture < 1 ? value : nil
            settings.dimmed = dimmed
        }
    }

    /// Dimming and the midtone curve share the display's one color curve.
    private func applyTone(_ id: CGDirectDisplayID) {
        guard let state = state(id) else { return }
        hardware.tone(dim: state.picture, contrast: settings.contrast[state.key] ?? 1, of: id)
    }

    // MARK: - Text clarity

    func textContrast(_ id: CGDirectDisplayID) -> Double { state(id).flatMap { settings.contrast[$0.key] } ?? 1 }

    func setTextContrast(_ value: Double, of id: CGDirectDisplayID) {
        guard let state = state(id) else { return }
        var all = settings.contrast
        // Close to the middle is left untouched altogether.
        all[state.key] = abs(value - 1) < 0.02 ? nil
            : min(max(value, DisplayRules.contrastRange.lowerBound), DisplayRules.contrastRange.upperBound)
        settings.contrast = all
        applyTone(id)
        objectWillChange.send()
    }

    /// Whether the chip dithers on monitors, as it says; the stored choice before it has been asked.
    var dithering: Bool { ditherOn }

    /// False when the chip kept the old value, so the switch is shown as something this Mac does not allow.
    var ditherAllowed: Bool { ditherResult != .ignored }

    func setDithering(_ on: Bool) {
        let result = hardware.setDithering(on)
        ditherResult = result
        switch result {
        case .ignored:
            // Not remembered: it would be applied again and again to no effect.
            settings.noDithering = false
            ditherOn = hardware.dithering() ?? true
        case .noMonitor:
            // Kept for when a monitor is connected.
            settings.noDithering = !on
            ditherOn = on
        case .applied, .unverified:
            settings.noDithering = !on
            ditherOn = on
        }
    }

    /// The settings that most often help on a low resolution monitor, all of them instant.
    func improveText(of id: CGDirectDisplayID) {
        setTextContrast(DisplayRules.recommendedContrast, of: id)
        setDithering(false)
        if ditherResult == .ignored { problem = "This Mac does not let apps switch dithering off; the rest was applied." }
        if !isSharp(id) { setHiDPI(true, of: id) }
    }

    func resetText(of id: CGDirectDisplayID) {
        setTextContrast(1, of: id)
        setDithering(true)
    }

    /// Contrast, sharpness and speaker volume, as a share of what the monitor allows.
    func set(_ code: DisplayRules.Code, to value: Double, of id: CGDirectDisplayID) {
        guard let range = state(id)?.controls[code] else { return }
        let raw = UInt16((min(max(value, 0), 1) * Double(range.max)).rounded())
        update(id) { $0.controls[code]?.current = raw }
        send(code, raw, to: id)
    }

    /// 1 mutes and 2 gives the sound back, as the standard has it.
    func toggleMute(_ id: CGDirectDisplayID) {
        guard let mute = state(id)?.controls[.mute] else { return }
        let next: UInt16 = mute.current == 1 ? 2 : 1
        update(id) { $0.controls[.mute]?.current = next }
        send(.mute, next, to: id)
    }

    private func send(_ code: DisplayRules.Code, _ value: UInt16, to id: CGDirectDisplayID) {
        let slot = "\(id):\(code.rawValue)"
        let queued = waiting[slot] != nil
        waiting[slot] = (id, code, value)
        guard !queued else { return }
        let hardware = self.hardware
        bus.async {
            let latest = DispatchQueue.main.sync { self.waiting.removeValue(forKey: slot) }
            if let latest { hardware.setControl(latest.1, latest.2, of: latest.0) }
        }
    }

    /// Waits for everything queued for the monitors, for tests.
    func drain() {
        let done = DispatchSemaphore(value: 0)
        bus.async { done.signal() }
        while done.wait(timeout: .now() + 0.02) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }

    // MARK: - Keys

    /// Which displays a key press is meant for, and the new level. False leaves the key to macOS.
    func press(_ key: DisplayRules.Key, at pointer: CGPoint, soundToDisplay: Bool,
               show: (DisplayState, DisplayRules.Key, Double) -> Void) -> Bool {
        let under = displays.first { $0.info.frame.contains(pointer) } ?? displays.first { $0.info.isMain }
        switch key {
        case .brightnessUp, .brightnessDown:
            guard settings.keys, let under else { return false }
            // macOS already does whole steps on its own displays.
            if under.apple && settings.step == .whole && !settings.keysAllDisplays { return false }
            for state in settings.keysAllDisplays ? displays : [under] {
                let next = DisplayRules.stepped(state.brightness, up: key == .brightnessUp, settings.step)
                setBrightness(next, of: state.id)
                show(state, key, next)
            }
            return true
        case .volumeUp, .volumeDown, .mute:
            guard settings.volumeKeys, soundToDisplay else { return false }
            guard let state = ([under].compactMap { $0 } + displays).first(where: { $0.controls[.volume] != nil }),
                  let volume = state.value(.volume) else {
                // No volume of its own: pass the sound through at the level asked.
                guard sound.applies, let outer = displays.first(where: { !$0.info.builtIn }) else { return false }
                if key == .mute { sound.toggleMute() }
                else { sound.set(level: DisplayRules.stepped(sound.level, up: key == .volumeUp, .whole)) }
                show(outer, key, sound.muted ? 0 : sound.level)
                return true
            }
            if key == .mute {
                guard state.controls[.mute] != nil else { return false }
                toggleMute(state.id)
                show(state, key, self.state(state.id)?.controls[.mute]?.current == 1 ? 0 : volume)
            } else {
                let next = DisplayRules.stepped(volume, up: key == .volumeUp, .whole)
                set(.volume, to: next, of: state.id)
                show(state, key, next)
            }
            return true
        }
    }

    // MARK: - Changes that can be taken back

    private func offer(_ title: String, on display: CGDirectDisplayID, undo: @escaping () -> Void, keep: @escaping () -> Void) {
        let change = PendingChange(title: title, display: display, deadline: Date().addingTimeInterval(Self.confirmTime))
        self.undo = undo
        self.keep = keep
        pending = change
        expiry?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.revert() }
        expiry = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.confirmTime, execute: item)
        ask?(change)
    }

    func confirm() {
        guard pending != nil else { return }
        expiry?.cancel()
        let keep = self.keep
        (undo, self.keep, pending) = (nil, nil, nil)
        keep?()
        refresh()
    }

    func revert() {
        guard pending != nil else { return }
        expiry?.cancel()
        let undo = self.undo
        (self.undo, keep, pending) = (nil, nil, nil)
        undo?()
        refresh()
    }

    /// Applies screen changes for now, asking whether to keep them.
    private func change(_ title: String, on display: CGDirectDisplayID, _ changes: [DisplayChange]) {
        // One question at a time: the last one is answered "no" first.
        revert()
        guard hardware.apply(changes, permanently: false) else {
            problem = "macOS did not accept that change."
            return
        }
        problem = nil
        offer(title, on: display, undo: { [weak self] in self?.restoreScreens() },
              keep: { [hardware] in hardware.apply(changes, permanently: true) })
        refresh()
    }

    /// Back to what macOS has saved.
    private func restoreScreens() {
        hardware.restore()
        screensChanged()
    }

    func setMode(_ mode: DisplayRules.Mode, of id: CGDirectDisplayID) {
        guard let state = state(id), let old = state.mode, old != mode else { return }
        change("\(state.name): \(mode.label)", on: id, [.mode(id, mode)])
    }

    private var origins: [CGDirectDisplayID: CGPoint] {
        Dictionary(displays.map { ($0.id, $0.info.frame.origin) }, uniquingKeysWith: { a, _ in a })
    }

    private func moves(_ origins: [CGDirectDisplayID: CGPoint]) -> [DisplayChange] {
        origins.sorted { $0.key < $1.key }.map { .origin($0.key, $0.value) }
    }

    func makeMain(_ id: CGDirectDisplayID) {
        guard let state = state(id), !state.info.isMain else { return }
        change("\(state.name) as the main display", on: id,
               moves(DisplayRules.origins(origins, makingMain: id)))
    }

    func mirror(_ id: CGDirectDisplayID, onto master: CGDirectDisplayID?) {
        guard let state = state(id), state.info.mirrors != (master ?? 0) else { return }
        change(master == nil ? "\(state.name) on its own" : "\(state.name) mirrored", on: id, [.mirror(id, of: master)])
    }

    func place(_ id: CGDirectDisplayID, _ side: DisplayRules.Side) {
        guard let state = state(id), !state.info.isMain, let main = displays.first(where: \.info.isMain) else { return }
        let point = DisplayRules.origin(of: state.info.frame.size, beside: main.info.frame.size, side)
        change("\(state.name) \(side.rawValue) of \(main.name)", on: id, [.origin(id, point)])
    }

    func rotate(_ id: CGDirectDisplayID, to degrees: Int) {
        guard let state = state(id), state.info.rotation != degrees, hardware.canRotate(id) else { return }
        revert()
        let old = state.info.rotation
        hardware.rotate(id, to: degrees)
        offer("\(state.name) rotated to \(degrees)°", on: id, undo: { [hardware] in hardware.rotate(id, to: old) }, keep: {})
        refresh()
    }

    /// The profile is set on a queue of its own, as macOS takes a moment over it, and the screen fades through
    /// the change so that the swap does not show as a jump.
    func setProfile(_ url: URL?, of id: CGDirectDisplayID) {
        guard let state = state(id), !applyingProfile.contains(id), activeProfile[id] != url else { return }
        applyingProfile.insert(id)
        activeProfile[id] = url
        let base = state.picture
        let fade = fadeTime > 0 && pending == nil
        let hardware = self.hardware
        let contrast = settings.contrast[state.key] ?? 1
        let swap: () -> Void = { [weak self] in
            guard let self else { return }
            self.colorQueue.async {
                hardware.setProfile(url, of: id)
                // The window server has loaded the new profile's curve: the old one is let go, and the dim goes
                // straight back on, so the screen does not flash bright between the two.
                hardware.profileApplied(of: id)
                if fade { hardware.tone(dim: base * 0.7, contrast: contrast, of: id) }
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.applyingProfile.remove(id)
                    if fade { self.fadeTone(of: id, from: base * 0.7, to: base, duration: self.fadeTime * 0.62) }
                    else { self.applyTone(id) }
                    self.refresh()
                }
            }
        }
        guard fade else { return swap() }
        fadeTone(of: id, from: base, to: base * 0.7, duration: self.fadeTime * 0.38, then: swap)
    }

    /// Steps a display's dimming from one level to another on one-shot timers.
    private func fadeTone(of id: CGDirectDisplayID, from: Double, to: Double, duration: TimeInterval, then done: (() -> Void)? = nil) {
        let levels = DisplayRules.fade(from: from, to: to, steps: 6)
        let contrast = state(id).flatMap { settings.contrast[$0.key] } ?? 1
        for (i, level) in levels.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + duration * Double(i + 1) / Double(levels.count)) { [weak self] in
                guard let self else { return }
                self.hardware.tone(dim: level, contrast: contrast, of: id)
                if i == levels.count - 1 {
                    if to >= from { self.applyTone(id) }
                    done?()
                }
            }
        }
    }

    /// Switching a monitor to another input takes this Mac off the screen, so it is taken back unless kept.
    func switchInput(_ value: UInt16, of id: CGDirectDisplayID) {
        guard let state = state(id), let old = state.controls[.input]?.current, old != value else { return }
        revert()
        update(id) { $0.controls[.input]?.current = value }
        send(.input, value, to: id)
        offer("\(state.name): input switched", on: id, undo: { [weak self] in
            self?.update(id) { $0.controls[.input]?.current = old }
            self?.send(.input, old, to: id)
        }, keep: {})
    }

    // MARK: - HiDPI

    /// Whether this screen is drawn with two pixels for each point.
    func isSharp(_ id: CGDirectDisplayID) -> Bool { state(id)?.mode?.isSharp == true }

    private func shape(_ state: DisplayState) -> Double {
        let size = state.info.upright.width > 0 ? state.info.upright : state.info.frame.size
        return Double(size.width / max(size.height, 1))
    }

    /// The sharp modes this screen can switch to.
    private func sharpModes(_ state: DisplayState) -> [DisplayRules.Mode] {
        DisplayRules.offered(state.modes, sharp: true, shape: shape(state))
    }

    func canSharpen(_ id: CGDirectDisplayID) -> Bool { state(id).map { !sharpModes($0).isEmpty } ?? false }

    /// The sizes the resolution slider offers, smallest first: all sharp while HiDPI is on.
    func sizes(_ id: CGDirectDisplayID) -> [DisplaySettings.Size] {
        guard let state = state(id) else { return [] }
        return DisplayRules.offered(state.modes, sharp: state.info.builtIn || isSharp(id), shape: shape(state))
            .map { .init(width: $0.width, height: $0.height) }
    }

    /// Sharp text on or off, at the size closest to the current one. The monitor's own signal does not
    /// change, only how much the Mac draws before scaling, so this is safe to do at once and to keep.
    func setHiDPI(_ on: Bool, of id: CGDirectDisplayID) {
        guard let state = state(id), !state.info.builtIn, isSharp(id) != on, let current = state.mode else { return }
        revert()
        settings.sharp[state.key] = on ? true : nil
        let target: DisplayRules.Mode?
        if on {
            // The same size if it can be sharp, else the nearest one that can.
            let choice = sharpModes(state).min { abs($0.width - current.width) < abs($1.width - current.width) }
            target = choice.flatMap {
                DisplayRules.mode(state.modes, width: $0.width, height: $0.height, sharp: true, refresh: current.refresh)
            }
        } else {
            // Back to the panel's own pixels.
            target = DisplayRules.mode(state.modes, width: Int(state.info.upright.width), height: Int(state.info.upright.height),
                                       sharp: false, refresh: current.refresh)
        }
        guard let target else {
            settings.sharp[state.key] = nil
            problem = on ? "macOS offers this screen no sharp mode." : "The screen's own size is not on offer."
            return
        }
        apply(target, to: id)
    }

    /// Choosing a size on the slider.
    func setSize(_ size: DisplaySettings.Size, of id: CGDirectDisplayID) {
        guard let state = state(id) else { return }
        // Someone using the slider can see the screen: a question still open is answered.
        confirm()
        let sharp = state.info.builtIn || isSharp(id)
        guard let mode = DisplayRules.mode(state.modes, width: size.width, height: size.height, sharp: sharp,
                                           refresh: state.mode?.refresh ?? 60), mode != state.mode else { return }
        // A sharp size keeps the monitor's signal as it is. A plain one changes it, so it is asked about.
        if sharp { apply(mode, to: id) } else { setMode(mode, of: id) }
    }

    private func apply(_ mode: DisplayRules.Mode, to id: CGDirectDisplayID) {
        guard hardware.apply([.mode(id, mode)], permanently: true) else {
            problem = "macOS did not accept that mode."
            return
        }
        problem = nil
        refresh()
    }

    /// Everything Expat changed about the screens, undone.
    func restoreAll() {
        revert()
        for state in displays {
            update(state.id) { $0.picture = 1 }
            hardware.tone(dim: 1, contrast: 1, of: state.id)
        }
        if settings.noDithering { hardware.setDithering(true) }
        settings.noDithering = false
        ditherOn = true
        settings.contrast = [:]
        for state in displays where !state.apple && state.controls[.brightness] == nil { update(state.id) { $0.brightness = 1 } }
        settings.dimmed = [:]
        refresh()
    }

    #if DEV
    /// Made-up displays, so that offscreen renders show the tool.
    func fill() {
        func mode(_ w: Int, _ h: Int, _ scale: Int, _ id: Int32) -> DisplayRules.Mode {
            .init(width: w, height: h, pixelWidth: w * scale, pixelHeight: h * scale, refresh: 60, id: id)
        }
        let builtIn = DisplayInfo(id: 1, name: "Built-in Display", builtIn: true, identity: .init(vendor: 1, model: 1, serial: 1),
                                  frame: CGRect(x: -1470, y: 0, width: 1470, height: 956), isMain: false, mirrors: 0, rotation: 0,
                                  native: CGSize(width: 2560, height: 1664))
        let outer = DisplayInfo(id: 2, name: "Monitor", builtIn: false, identity: .init(vendor: 2, model: 2, serial: 2),
                                frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), isMain: true, mirrors: 0, rotation: 0,
                                native: CGSize(width: 1920, height: 1080))
        var a = DisplayState(info: builtIn, key: "a", name: builtIn.name, brightness: 0.7, apple: true)
        a.modes = [mode(1470, 956, 2, 1)]
        a.mode = a.modes[0]
        var b = DisplayState(info: outer, key: "b", name: "Desk monitor", brightness: 0.8)
        b.controls = [.brightness: (80, 100), .contrast: (70, 100), .volume: (40, 100), .mute: (2, 2), .sharpness: (50, 100),
                      .input: (0x0F, 0x12)]
        b.modes = [mode(1920, 1080, 2, 1), mode(1600, 900, 2, 2), mode(1280, 720, 2, 3)]
        b.mode = b.modes[0]
        displays = [b, a]
        let own = URL(fileURLWithPath: "/Library/ColorSync/Profiles/Displays/VA2209 Series-88A411D7-238C-40C6-830E-4ACD43088300.icc")
        profiles = [ColorProfile(name: "VA2209 Series-88A411D7-238C-40C6-830E-4ACD43088300", url: own),
                    ColorProfile(name: "sRGB IEC61966-2.1", url: URL(fileURLWithPath: "/sRGB.icc")),
                    ColorProfile(name: "Display P3", url: URL(fileURLWithPath: "/P3.icc"))]
        activeProfile = [2: own]
        rotatable = [2]
    }
    #endif
}
