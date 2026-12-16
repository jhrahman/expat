import Cocoa

/// Made-up screens: a laptop panel and a low resolution monitor with a control channel. Every change asked
/// of them is written down, and nothing real is touched.
private final class FakeDisplays: DisplayHardware {
    var all: [DisplayInfo]
    var controls: [DisplayRules.Code: (current: UInt16, max: UInt16)] = [
        .brightness: (80, 100), .contrast: (70, 100), .sharpness: (50, 100), .volume: (40, 100), .mute: (2, 2), .input: (0x0F, 0x12),
    ]
    var apple = 0.6
    var current: [CGDirectDisplayID: DisplayRules.Mode] = [:]
    var lists: [CGDirectDisplayID: [DisplayRules.Mode]] = [:]
    var writes: [String] = []
    var applied: [(changes: [DisplayChange], permanently: Bool)] = []
    var dimmed: [CGDirectDisplayID: Double] = [:]
    var refuses = false
    /// What macOS would have saved.
    var saved: (screens: [DisplayInfo], modes: [CGDirectDisplayID: DisplayRules.Mode])?
    func restore() {
        guard let saved else { return }
        all = saved.screens
        current = saved.modes.merging(current) { old, _ in old }
    }
    func remember() { saved = (all, current) }

    static func mode(_ w: Int, _ h: Int, _ scale: Int, _ id: Int32, _ hz: Double = 60) -> DisplayRules.Mode {
        .init(width: w, height: h, pixelWidth: w * scale, pixelHeight: h * scale, refresh: hz, id: id)
    }

    init() {
        all = [
            DisplayInfo(id: 1, name: "Built-in", builtIn: true, identity: .init(vendor: 1, model: 1, serial: 7),
                        frame: CGRect(x: -1470, y: 0, width: 1470, height: 956), isMain: false, mirrors: 0, rotation: 0,
                        native: CGSize(width: 2560, height: 1664)),
            DisplayInfo(id: 2, name: "Monitor", builtIn: false, identity: .init(vendor: 2, model: 256, serial: 1),
                        frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), isMain: true, mirrors: 0, rotation: 0,
                        native: CGSize(width: 1920, height: 1080)),
        ]
        lists[1] = [Self.mode(1470, 956, 2, 10)]
        lists[2] = [Self.mode(1920, 1080, 1, 20), Self.mode(1280, 720, 1, 21), Self.mode(1920, 1080, 1, 22, 50)]
        current = [1: lists[1]![0], 2: lists[2]![0]]
    }

    func displays() -> [DisplayInfo] { all }
    func modes(of id: CGDirectDisplayID) -> [DisplayRules.Mode] { lists[id] ?? [] }
    func currentMode(of id: CGDirectDisplayID) -> DisplayRules.Mode? { current[id] }
    func brightness(of id: CGDirectDisplayID) -> Double? { id == 1 ? apple : nil }
    func setBrightness(_ value: Double, of id: CGDirectDisplayID) { apple = value; writes.append("apple \(id)") }
    func control(_ code: DisplayRules.Code, of id: CGDirectDisplayID) -> (current: UInt16, max: UInt16)? {
        id == 2 ? controls[code] : nil
    }
    func setControl(_ code: DisplayRules.Code, _ value: UInt16, of id: CGDirectDisplayID) -> Bool {
        controls[code]?.current = value
        
        writes.append("ddc \(id) \(code) \(value)")
        return true
    }
    var contrast: [CGDirectDisplayID: Double] = [:]
    var dithers = true
    func tone(dim: Double, contrast value: Double, of id: CGDirectDisplayID) { dimmed[id] = dim; contrast[id] = value; if id == 2 { tones.append(dim) } }
    func dithering() -> Bool? { dithers }
    var ditherResult = DitherResult.applied
    func setDithering(_ on: Bool) -> DitherResult { if ditherResult != .ignored { dithers = on }; return ditherResult }
    func apply(_ changes: [DisplayChange], permanently: Bool) -> Bool {
        guard !refuses else { return false }
        if saved == nil { remember() }
        applied.append((changes, permanently))
        for change in changes {
            switch change {
            case .mode(let id, let mode): current[id] = mode
            case .origin(let id, let point):
                if let i = all.firstIndex(where: { $0.id == id }) {
                    all[i].frame.origin = point
                    all[i].isMain = point == .zero
                }
            case .mirror(let id, let master):
                if let i = all.firstIndex(where: { $0.id == id }) { all[i].mirrors = master ?? 0 }
            }
        }
        if permanently { remember() }
        return true
    }
    func profiles() -> [ColorProfile] { [ColorProfile(name: "sRGB", url: URL(fileURLWithPath: "/sRGB.icc"))] }
    var chosenProfile: URL?
    func profile(of id: CGDirectDisplayID) -> URL? { chosenProfile }
    var profileThread: [Bool] = []
    var profileResets: [CGDirectDisplayID] = []
    func setProfile(_ url: URL?, of id: CGDirectDisplayID) { profileThread.append(Thread.isMainThread); chosenProfile = url }
    func profileApplied(of id: CGDirectDisplayID) { profileResets.append(id) }
    var tones: [Double] = []
    func canRotate(_ id: CGDirectDisplayID) -> Bool { id == 2 }
    func rotate(_ id: CGDirectDisplayID, to degrees: Int) {
        if let i = all.firstIndex(where: { $0.id == id }) { all[i].rotation = degrees }
    }
}

private final class FakeSound: MonitorSound {
    var applies = false
    var level = 0.5
    var muted = false
    func set(level value: Double) { level = value; muted = false }
    func toggleMute() { muted.toggle() }
    func stop() {}
}

func displaySuite() {
    // A gray profile is of the display class too, and handing one to a display aborts the process (a crash in 0.4.3).
    let profiles = "/System/Library/ColorSync/Profiles/"
    check(SystemDisplays.isRGB(URL(fileURLWithPath: profiles + "sRGB Profile.icc")), "an RGB profile can go on a display")
    check(!SystemDisplays.isRGB(URL(fileURLWithPath: profiles + "Generic Gray Profile.icc")), "a gray profile cannot")
    check(!SystemDisplays.isRGB(URL(fileURLWithPath: profiles + "Generic Gray Gamma 2.2 Profile.icc")), "nor the gamma 2.2 gray one")
    check(!SystemDisplays.isRGB(URL(fileURLWithPath: "/nonexistent.icc")), "nor a file that is not there")
    print("-- Displays (made-up screens)")
    let fake = FakeDisplays()
    let settings = DisplaySettings(defaults: testDefaults)
    let sound = FakeSound()
    let model = DisplayModel(hardware: fake, settings: settings, sound: sound)
    var asked: [PendingChange?] = []
    model.ask = { asked.append($0) }
    model.start()
    defer { model.stop() }
    model.drain()
    let monitor = { model.state(2)! }
    check(model.displays.count == 2 && monitor().controls.count == 6 && model.state(1)!.apple,
          "each screen is read: its brightness, sound and modes")
    check(monitor().brightness == 0.8 && model.state(1)!.brightness == 0.6 && fake.writes.isEmpty, "reading changes nothing")

    model.setBrightness(0.5, of: 2)
    model.drain()
    check(fake.controls[.brightness]!.current == 50, "brightness goes to the monitor over its cable")
    model.setBrightness(0.3, of: 1)
    check(fake.apple == 0.3, "and to Apple displays through macOS")
    fake.writes = []
    for i in 0...50 { model.setBrightness(Double(i) / 100, of: 2) }
    model.drain()
    check(fake.controls[.brightness]!.current == 50 && fake.writes.filter { $0.contains("brightness") }.count < 10,
          "a dragged slider sends only the latest values (\(fake.writes.count) writes for 51 moves)")
    model.set(.contrast, to: 0.9, of: 2)
    model.set(.volume, to: 0.25, of: 2)
    model.toggleMute(2)
    model.drain()
    check(fake.controls[.contrast]!.current == 90 && fake.controls[.volume]!.current == 25 && fake.controls[.mute]!.current == 1,
          "contrast, speaker volume and mute reach the monitor")
    model.toggleMute(2)
    model.drain()
    check(fake.controls[.mute]!.current == 2, "and mute comes off")

    settings.extraDimming = true
    model.setBrightness(0.1, of: 2)
    model.drain()
    check(fake.controls[.brightness]!.current == 0 && fake.dimmed[2]! < 1 && fake.dimmed[2]! >= DisplayRules.dimmingFloor,
          "extra dimming darkens the picture below the monitor's minimum")
    model.setBrightness(0, of: 2)
    check(fake.dimmed[2]! == DisplayRules.dimmingFloor, "but never to black")
    model.setBrightness(1, of: 2)
    model.drain()
    check(fake.dimmed[2] == 1 && fake.controls[.brightness]!.current == 100 && settings.dimmed.isEmpty, "full again")
    settings.extraDimming = false

    // Text clarity.
    model.improveText(of: 2)
    check(fake.contrast[2] == DisplayRules.recommendedContrast && !fake.dithers, "clearer text: heavier midtones and no dithering")
    model.revert()
    model.setBrightness(0.1, of: 1)
    model.setTextContrast(1.2, of: 2)
    check(fake.contrast[2] == 1.2 && fake.dimmed[2] == 1, "contrast keeps the brightness it shares a curve with")
    model.stop()
    check(fake.contrast[2] == 1 && fake.dithers, "quitting gives the colors and dithering back")
    model.start()
    check(fake.contrast[2] == 1.2 && !fake.dithers, "starting again applies them")
    model.resetText(of: 2)
    check(fake.contrast[2] == 1 && fake.dithers && settings.contrast.isEmpty && !settings.noDithering, "Reset undoes both")
    model.drain()
    fake.writes = []

    // Keys.
    var shown: [Double] = []
    func press(_ key: DisplayRules.Key, at point: CGPoint, sound: Bool = false) -> Bool {
        model.press(key, at: point, soundToDisplay: sound) { _, _, level in shown.append(level) }
    }
    let onMonitor = CGPoint(x: 100, y: 100), onLaptop = CGPoint(x: -100, y: 100)
    check(!press(.brightnessUp, at: onMonitor), "keys are left to macOS until switched on")
    settings.keys = true
    model.setBrightness(0.5, of: 2)
    check(press(.brightnessUp, at: onMonitor) && abs(monitor().brightness - 0.5625) < 0.001, "a key moves the screen under the pointer")
    settings.step = .quarter
    check(press(.brightnessDown, at: onMonitor) && abs(monitor().brightness - (0.5625 - 1.0 / 64)) < 0.001, "in quarter steps if chosen")
    settings.step = .whole
    check(!press(.brightnessUp, at: onLaptop), "whole steps on the laptop screen stay with macOS")
    settings.keysAllDisplays = true
    shown = []
    check(press(.brightnessUp, at: onLaptop) && shown.count == 2, "or every screen moves together")
    settings.keysAllDisplays = false
    check(!press(.volumeUp, at: onMonitor, sound: false), "volume keys stay with macOS unless sound goes to the monitor")
    check(press(.volumeUp, at: onMonitor, sound: true) && press(.mute, at: onMonitor, sound: true), "else they drive its speakers")
    model.drain()

    // A monitor without a volume of its own.
    let volume = fake.controls.removeValue(forKey: .volume)
    model.forgetControls()
    model.drain()
    check(!press(.volumeUp, at: onMonitor, sound: true), "with no volume anywhere, the keys stay with macOS")
    sound.applies = true
    check(press(.volumeUp, at: onMonitor, sound: true) && sound.level == 0.5625 && press(.mute, at: onMonitor, sound: true) && sound.muted,
          "passed through, its sound can still be turned and muted")
    fake.controls[.volume] = volume

    // A monitor that never answers.
    let kept = fake.controls
    fake.controls = [:]
    model.forgetControls()
    model.drain()
    check(monitor().controls.isEmpty, "a silent monitor offers nothing over its cable")
    settings.blind = [monitor().key]
    fake.writes = []
    model.forgetControls()
    model.drain()
    check(monitor().controls[.brightness] != nil && fake.writes.isEmpty, "unless the user says to try; nothing is sent yet")
    model.setBrightness(0.5, of: 2)
    model.drain()
    check(fake.writes == ["ddc 2 brightness 50"], "then a slider sends the command")
    settings.blind = []
    fake.controls = kept
    model.forgetControls()
    model.drain()

    // Changes that go back by themselves.
    fake.applied = []
    model.setMode(fake.lists[2]![1], of: 2)
    check(fake.current[2]!.width == 1280 && model.pending != nil && fake.applied.last!.permanently == false && !asked.isEmpty,
          "a new resolution is applied for now and asked about")
    model.revert()
    check(fake.current[2]!.width == 1920 && model.pending == nil, "going back restores it")
    check(asked.last! == nil, "and the question is taken away")
    model.setMode(fake.lists[2]![1], of: 2)
    model.confirm()
    check(fake.current[2]!.width == 1280 && fake.applied.last!.permanently, "keeping it makes it last")
    check(asked.last! == nil, "with the question gone")
    fake.current[2] = fake.lists[2]![0]
    fake.remember()
    model.refresh()

    model.makeMain(1)
    check(fake.all[0].frame.origin == .zero && fake.all[1].frame.origin == CGPoint(x: 1470, y: 0), "another screen becomes the main one")
    model.revert()
    check(fake.all[1].frame.origin == .zero && fake.all[0].frame.origin == CGPoint(x: -1470, y: 0), "and back")
    model.place(1, .above)
    check(fake.all[0].frame.origin == CGPoint(x: 225, y: -956), "a screen is placed above the main one")
    model.revert()
    model.mirror(1, onto: 2)
    check(fake.all[0].mirrors == 2, "mirroring")
    model.revert()
    check(fake.all[0].mirrors == 0, "undone")
    model.rotate(2, to: 90)
    check(fake.all[1].rotation == 90, "rotation")
    model.revert()
    check(fake.all[1].rotation == 0, "undone")
    fake.writes = []
    model.switchInput(0x11, of: 2)
    model.drain()
    check(fake.controls[.input]!.current == 0x11, "input switch")
    model.revert()
    model.drain()
    check(fake.controls[.input]!.current == 0x0F, "comes back unless kept")
    // Color profiles: set away from the main thread, the screen's curve read again afterwards.
    model.watch(true)
    check(model.profiles.count == 1 && model.rotatable == [2] && model.activeProfile.isEmpty, "the views' system questions are asked once, on refresh")
    model.setBrightness(0.1, of: 2)
    model.setTextContrast(1.2, of: 2)
    fake.tones = []
    fake.profileThread = []
    fake.profileResets = []
    model.setProfile(fake.profiles()[0].url, of: 2)
    check(model.applyingProfile == [2] && model.activeProfile[2] != nil, "the choice shows at once, with a spinner")
    check(eventually { fake.chosenProfile != nil && model.applyingProfile.isEmpty }, "the profile is applied")
    pause(0.5)
    check(fake.chosenProfile?.lastPathComponent == "sRGB.icc" && fake.profileThread == [false], "color profile, set off the main thread")
    check(fake.profileResets == [2], "and the screen's own curve is read again, not the old profile's")
    let dark = fake.tones.min() ?? 1
    check(dark < fake.tones.last! && abs(fake.tones.last! - fake.dimmed[2]!) < 1e-9 && fake.contrast[2] == 1.2,
          "the screen fades through the change and ends as it was, with its contrast")
    fake.tones = []
    model.setProfile(fake.profiles()[0].url, of: 2)
    check(fake.tones.isEmpty && !model.applyingProfile.contains(2), "choosing the profile in use does nothing")
    model.fadeTime = 0
    model.setProfile(nil, of: 2)
    check(eventually { fake.chosenProfile == nil && model.applyingProfile.isEmpty }, "without a fade it is the same, only abrupt")
    model.watch(false)
    model.setTextContrast(1, of: 2)
    model.setBrightness(1, of: 2)
    model.fadeTime = 0.32

    // Dithering is shown as the chip has it, and a chip that refuses is said to.
    model.setDithering(false)
    check(!model.dithering && fake.dithers == false && model.ditherAllowed && settings.noDithering, "dithering off, as the chip reports")
    model.setDithering(true)
    fake.ditherResult = .ignored
    model.setDithering(false)
    check(model.dithering && !model.ditherAllowed && !settings.noDithering, "a Mac that ignores it keeps the switch on and says so")
    model.improveText(of: 2)
    check(model.problem != nil, "Clearer text says that part was not possible")
    model.resetText(of: 2)
    fake.ditherResult = .applied
    model.setDithering(true)
    check(model.ditherAllowed && model.dithering, "and a later success clears it")
    fake.refuses = true
    model.setMode(fake.lists[2]![1], of: 2)
    check(model.pending == nil && model.problem != nil, "a refused change says so")
    fake.refuses = false

    // HiDPI: a monitor with sharp modes among its own, as the window server lists them.
    let plain = FakeDisplays.mode(1920, 1080, 1, 20), sharp = FakeDisplays.mode(1920, 1080, 2, 78)
    let fast = FakeDisplays.mode(1920, 1080, 2, 75, 75), large = FakeDisplays.mode(1280, 720, 2, 57)
    let medium = FakeDisplays.mode(1600, 900, 2, 69), tiny = FakeDisplays.mode(640, 360, 2, 96)
    let odd = FakeDisplays.mode(1280, 960, 2, 60)
    fake.lists[2] = [plain, FakeDisplays.mode(1280, 720, 1, 21), sharp, fast, large, medium, tiny, odd]
    fake.current[2] = plain
    fake.remember()
    model.refresh()
    asked = []
    check(!model.isSharp(2) && model.canSharpen(2) && model.sizes(2).map(\.width) == [1280, 1920],
          "without HiDPI the slider has the plain sizes")
    fake.applied = []
    model.setHiDPI(true, of: 2)
    check(model.isSharp(2) && fake.current[2] == sharp && model.pending == nil && asked.isEmpty && fake.applied.last!.permanently,
          "one switch gives the same size, sharp, at once and to stay")
    check(model.sizes(2).map(\.width) == [1280, 1600, 1920],
          "the slider then has the sharp sizes of the screen's shape, none too small to use")
    model.setSize(.init(width: 1600, height: 900), of: 2)
    check(fake.current[2] == medium && model.pending == nil && fake.applied.count == 2, "a size applies with one change and no question")
    model.setSize(.init(width: 1600, height: 900), of: 2)
    check(fake.applied.count == 2, "choosing the current size changes nothing")
    model.setHiDPI(false, of: 2)
    check(fake.current[2]!.width == 1920 && !model.isSharp(2), "switched off, the screen is back at its own pixels")
    model.setHiDPI(true, of: 2)
    check(fake.current[2] == sharp, "and on again")
    model.setSize(.init(width: 1280, height: 720), of: 2)
    check(fake.current[2] == large, "down to the largest text")
    fake.refuses = true
    model.setSize(.init(width: 1920, height: 1080), of: 2)
    check(fake.current[2] == large && model.problem != nil, "a refused mode changes nothing and says so")
    fake.refuses = false
    fake.current[2] = fast
    fake.lists[2]!.append(FakeDisplays.mode(1600, 900, 2, 71, 75))
    fake.remember()
    model.refresh()
    model.setSize(.init(width: 1600, height: 900), of: 2)
    check(fake.current[2]!.id == 71, "the refresh rate is kept where the new size has it")
    // A plain size changes the monitor's signal, so it asks.
    model.setHiDPI(false, of: 2)
    model.setSize(.init(width: 1280, height: 720), of: 2)
    check(model.pending != nil && !fake.applied.last!.permanently, "a plain size is asked about")
    model.revert()
    // No sharp mode at all: the switch is not offered.
    fake.lists[2] = [plain, FakeDisplays.mode(1280, 720, 1, 21)]
    fake.current[2] = plain
    fake.remember()
    model.refresh()
    fake.applied = []
    model.setHiDPI(true, of: 2)
    check(!model.canSharpen(2) && fake.applied.isEmpty && model.problem != nil, "a screen without sharp modes is left as it is")
    fake.lists[2] = [plain, sharp]
    fake.remember()
    model.refresh()
    // HiDPI chosen once comes back when macOS drops it, as after a reconnect.
    model.setHiDPI(true, of: 2)
    check(settings.sharp.count == 1 && model.isSharp(2), "HiDPI is remembered for the monitor")
    fake.current[2] = plain
    fake.remember()
    model.screensChanged()
    check(eventually { model.isSharp(2) }, "and brought back after a reconnect")
    model.setHiDPI(false, of: 2)
    check(settings.sharp.isEmpty, "switching it off forgets it")
    // A monitor that reports another identity after a restart keeps its settings, and back again.
    model.setHiDPI(true, of: 2)
    settings.contrast["2:256:1"] = 1.15
    settings.names["2:256:1"] = "Desk"
    model.refresh()
    let first = fake.all[1]
    func identify(_ vendor: UInt32) {
        fake.all[1] = DisplayInfo(id: first.id, name: first.name, builtIn: false, identity: .init(vendor: vendor, model: 256, serial: 1),
                                  frame: first.frame, isMain: true, mirrors: 0, rotation: 0, native: first.native)
        fake.current[2] = plain
        fake.remember()
        model.screensChanged()
    }
    identify(0)
    check(eventually { model.isSharp(2) && settings.sharp["0:256:1"] == true }, "HiDPI follows a monitor that changed identity")
    check(settings.contrast["0:256:1"] == 1.15 && settings.names["0:256:1"] == "Desk" && settings.savedKeys == ["0:256:1"],
          "and so do contrast and its name, with nothing left under the old key")
    identify(2)
    check(eventually { model.isSharp(2) && settings.sharp["2:256:1"] == true && settings.savedKeys == ["2:256:1"] },
          "and back when the old identity returns")
    settings.names = [:]
    model.setHiDPI(false, of: 2)
    settings.contrast = [:]
    model.restoreAll()
    check(settings.dimmed.isEmpty && settings.contrast.isEmpty, "Restore displays forgets everything")

    // Other kinds of screen.
    func screen(_ id: CGDirectDisplayID, _ width: Int, _ height: Int, rotation: Int = 0, name: String = "Screen", x: CGFloat) -> DisplayInfo {
        let turned = rotation % 180 != 0
        let w = turned ? height : width, h = turned ? width : height
        fake.lists[id] = [FakeDisplays.mode(w, h, 1, Int32(id) * 10), FakeDisplays.mode(w * 2 / 3, h * 2 / 3, 2, Int32(id) * 10 + 1),
                          FakeDisplays.mode(w / 2, h / 2, 2, Int32(id) * 10 + 2)]
        fake.current[id] = fake.lists[id]![0]
        return DisplayInfo(id: id, name: name, builtIn: false, identity: .init(vendor: 9, model: 9, serial: 0),
                           frame: CGRect(x: x, y: 0, width: CGFloat(w), height: CGFloat(h)), isMain: false, mirrors: 0,
                           rotation: rotation, native: CGSize(width: width, height: height))
    }
    let before = fake.all
    fake.all = [screen(5, 3840, 2160, x: 0), screen(6, 1920, 1080, rotation: 90, x: 4000), screen(7, 3440, 1440, x: 6000)]
    fake.remember()
    model.refresh()
    model.setHiDPI(true, of: 5)
    check(model.state(5)!.mode!.width == 2560 && model.state(5)!.mode!.isSharp, "a 4K screen takes its nearest sharp size")
    model.setHiDPI(true, of: 6)
    check(model.state(6)!.mode!.width == 720 && model.state(6)!.mode!.height == 1280 && model.sizes(6).allSatisfy { $0.width < $0.height },
          "a turned screen gets upright sizes")
    model.setHiDPI(true, of: 7)
    check(model.state(7)!.mode!.width == 2293 && model.state(7)!.mode!.isSharp, "a wide screen keeps its shape")
    fake.all = [screen(8, 1920, 1080, name: "Twin", x: 0), screen(9, 1920, 1080, name: "Twin", x: 1920)]
    fake.remember()
    model.refresh()
    check(model.displays.map(\.name) == ["Twin 1", "Twin 2"] && Set(model.displays.map(\.key)).count == 2,
          "two alike monitors are numbered and kept apart")
    fake.all = before
    fake.remember()
    model.refresh()

    settings.names["2:256:1"] = "Desk"
    model.refresh()
    check(monitor().name == "Desk", "a given name is used")

    print("-- Displays (this Mac, reading only)")
    let real = SystemDisplays()
    let screens = real.displays()
    check(!screens.isEmpty && screens.allSatisfy { !real.modes(of: $0.id).isEmpty && real.currentMode(of: $0.id) != nil },
          "screens and their modes are read (\(screens.map { "\($0.name) \(Int($0.native.width))×\(Int($0.native.height))" }.joined(separator: ", ")))")
    if let builtIn = screens.first(where: \.builtIn) {
        check(real.brightness(of: builtIn.id).map { $0 >= 0 && $0 <= 1 } == true, "the laptop screen's brightness is read")
        check(!real.canRotate(builtIn.id) && real.control(.brightness, of: builtIn.id) == nil, "it is not spoken to over a cable")
    }
    if let outer = screens.first(where: { !$0.builtIn }) {
        let found = DisplayRules.Code.allCases.compactMap { code in real.control(code, of: outer.id).map { "\(code) \($0.current)/\($0.max)" } }
        if found.isEmpty { skip("displays: \(outer.name) did not answer over its cable") }
        else { check(true, "\(outer.name) answers: \(found.joined(separator: ", "))") }
    } else {
        skip("displays: no external monitor connected")
    }
    check(!real.profiles().isEmpty, "color profiles are listed (\(real.profiles().count))")
    if let outer = screens.first(where: { !$0.builtIn }) {
        let modes = real.modes(of: outer.id)
        let sharp = DisplayRules.offered(modes, sharp: true, shape: Double(outer.upright.width / max(outer.upright.height, 1)))
        check(!sharp.isEmpty, "\(outer.name) has sharp modes: \(sharp.map(\.label).joined(separator: ", "))")
    }
}
