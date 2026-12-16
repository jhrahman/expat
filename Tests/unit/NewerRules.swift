import Cocoa
// Rules of the utilities added in 0.4.1.
import Foundation

func newerRules() {
    // Quit on Close
    let listed = ["com.example.a"]
    check(QuitRules.isTarget("com.example.a", mode: .chosen, apps: listed, probesOnly: false)
          && !QuitRules.isTarget("com.example.b", mode: .chosen, apps: listed, probesOnly: false)
          && !QuitRules.isTarget(nil, mode: .allExcept, apps: [], probesOnly: false), "only chosen apps quit")
    check(!QuitRules.isTarget("com.example.a", mode: .allExcept, apps: listed, probesOnly: false)
          && QuitRules.isTarget("com.example.b", mode: .allExcept, apps: listed, probesOnly: false), "or all but chosen ones")
    check(QuitRules.protected.allSatisfy { !QuitRules.isTarget($0, mode: .allExcept, apps: [], probesOnly: false) },
          "Finder, the Dock and Expat never quit")
    check(!QuitRules.isTarget("com.example.a", mode: .chosen, apps: listed, probesOnly: true)
          && QuitRules.isTarget("com.hoverfocus.probe.a", mode: .allExcept, apps: [], probesOnly: true)
          && !QuitRules.isTarget("com.hoverfocus.probe.a", mode: .allExcept, apps: [], probesOnly: false),
          "a test build only quits probes, and an installed one never does")
    let size = CGSize(width: 600, height: 400)
    func elsewhere(_ spaces: [UInt64]?, layer: Int = 0, onScreen: Bool = false, _ visible: Set<UInt64>? = [1]) -> Bool {
        QuitRules.hasOtherWindow([.init(layer: layer, alpha: 1, size: size, onScreen: onScreen, spaces: spaces)], visible: visible)
    }
    check(elsewhere([1], onScreen: true), "a window still on screen keeps the app, whatever Accessibility says")
    check(elsewhere([2]) && !elsewhere([1]) && !elsewhere([]) && !elsewhere([2], layer: 25), "a window on another desktop counts")
    check(elsewhere(nil) && elsewhere([2], nil), "and when macOS cannot say, the app stays")
    let window = CGRect(x: 100, y: 100, width: 800, height: 600)
    check(QuitRules.isWindowButtons(CGPoint(x: 112, y: 112), window: window)
          && !QuitRules.isWindowButtons(CGPoint(x: 500, y: 112), window: window), "only clicks on the window buttons are looked into")
    let quit = QuitSettings(defaults: defaults)
    check(!quit.power.isOn && quit.config == QuitConfig(), "Quit on Close is off, with no apps chosen")

    // Updates
    check(UpdateRules.isNewer("0.4.2", than: "0.4.1") && UpdateRules.isNewer("0.10.0", than: "0.9.9")
          && !UpdateRules.isNewer("0.4.1", than: "0.4.1") && !UpdateRules.isNewer("0.4", than: "0.4.0")
          && UpdateRules.isNewer("1.0", than: "0.9"), "versions compare by number")
    let noon = Date(timeIntervalSince1970: 1_800_000_000)
    check(UpdateRules.shouldNotify(now: noon, lastNotice: nil, skipped: nil, version: "0.4.4"), "the first notice is shown")
    check(!UpdateRules.shouldNotify(now: noon, lastNotice: noon.addingTimeInterval(-3 * 3600), skipped: nil, version: "0.4.4"),
          "no second notice within hours")
    check(UpdateRules.shouldNotify(now: noon, lastNotice: noon.addingTimeInterval(-11.5 * 3600), skipped: nil, version: "0.4.4"),
          "a second notice the same day, about 12 hours later")
    check(!UpdateRules.shouldNotify(now: noon, lastNotice: nil, skipped: "0.4.4", version: "0.4.4")
          && UpdateRules.shouldNotify(now: noon, lastNotice: nil, skipped: "0.4.4", version: "0.4.5"), "a skipped version stays quiet, a newer one does not")
    check(UpdateRules.percent(received: 50, total: 200) == 25 && UpdateRules.percent(received: 5, total: 0) == 0
          && UpdateRules.percent(received: 300, total: 200) == 100, "download percentage is clamped")
    check(UpdateRules.progressText(received: 4_200_000, total: 6_100_000) == "4.2 of 6.1 MB, 68%", "progress text")
    check(UpdateRules.version("v0.4.1") == "0.4.1" && UpdateRules.version("nightly") == nil
          && UpdateRules.version("v1..2") == nil, "tags that are not versions are ignored")
    func release(_ extra: String, digest: String = "\"sha256:AB\"") -> Release? {
        UpdateRules.release(from: Data("""
            {"tag_name": "v0.4.2", "html_url": "https://example.com/r"\(extra),
             "assets": [{"name": "Expat.dmg", "browser_download_url": "https://example.com/Expat.dmg", "size": 5, "digest": \(digest)}]}
            """.utf8))
    }
    check(release("")?.sha256 == "ab" && release("")?.version == "0.4.2", "a release is read from GitHub's answer")
    check(release(", \"draft\": true") == nil && release(", \"prerelease\": true") == nil && release("", digest: "null") == nil,
          "drafts, previews and unverifiable downloads are not offered")

    // Network
    check(NetworkRules.passed(from: 100, to: 250) == 150 && NetworkRules.passed(from: 1 << 40, to: (1 << 40) + 7) == 7
          && NetworkRules.passed(from: 5000, to: 10) == 0, "traffic is counted from 64-bit counters, reset ones count nothing")
    check(NetworkRules.smoothed(10, after: nil) == 10 && NetworkRules.smoothed(10, after: 0) == 4, "smoothing weighs in the last figure")
    let session = NetworkRules.session(now: ["en0": .init(down: 900, up: 50), "en1": .init(down: 10, up: 10), "en2": .init(down: 7, up: 7)],
                                       baseline: ["en0": .init(down: 100, up: 20), "en1": .init(down: 500, up: 0)])
    check(session == .init(down: 810, up: 40), "session totals are counted from the start, per interface")
    check(NetworkRules.rate(0, bits: false) == "0 KB/s" && NetworkRules.rate(830_000, bits: false) == "830 KB/s"
          && NetworkRules.rate(999_700, bits: false) == "1.0 MB/s" && NetworkRules.rate(12_400_000, bits: false) == "12.4 MB/s"
          && NetworkRules.rate(2_000_000, bits: true) == "16.0 Mb/s", "rates read in bytes or bits")
    check(NetworkRules.speed(from: Data("{\"dl_throughput\": 5e7, \"ul_throughput\": 4e7, \"base_rtt\": 40, \"error_code\": -1200}".utf8))?.down == 5e7
          && NetworkRules.speed(from: Data("{\"error_code\": -1009}".utf8)) == nil
          && NetworkRules.speed(from: Data("nonsense".utf8)) == nil, "a speed test counts by its figures, not its error code")
    let network = NetworkSettings(defaults: defaults)
    check(network.power.isOn && !network.config.barShown && !network.config.keepHistory, "Network is on, with no menu bar item")

    // System
    check(SystemRules.temperature(48, fahrenheit: false) == "48°" && SystemRules.temperature(48, fahrenheit: true) == "118°"
          && SystemRules.temperature(nil, fahrenheit: true) == "–" && SystemRules.percent(1.2) == "100%"
          && SystemRules.watts(8.44) == "8.4 W" && SystemRules.watts(56.2) == "56 W", "figures are written out")
    check(SystemRules.average([0, 40, 50, 200]) == 45 && SystemRules.average([0, -3]) == nil, "dead sensors are left out")
    check(SystemRules.load(busy: (100, 130), idle: (200, 270)) == 0.3
          && SystemRules.load(busy: (.max - 4, 5), idle: (0, 10)) == 0.5, "core load is measured, across a wrap too")
    check(SystemRules.health(full: 4837, design: 4629) == 1 && SystemRules.health(full: 4000, design: 5000) == 0.8
          && SystemRules.health(full: 0, design: 5000) == nil, "battery health is capped and can be unknown")
    check(SystemRules.level(0.9, of: .cpu) == .critical && SystemRules.level(0.9, of: .battery) == .normal
          && SystemRules.level(0.05, of: .battery) == .critical, "a full battery is fine, an empty one is not")
    check(AppBundle.outermost( "/Applications/Google Chrome.app/Contents/Frameworks/X/Helper.app/Contents/MacOS/Helper").name
          == "Google Chrome" && AppBundle.outermost( "/usr/libexec/thing").name == "thing", "helpers count for their app")
    let before = [SystemRules.ProcessUse(pid: 1, path: "/A.app/a", cpu: 1, energy: 0),
                  SystemRules.ProcessUse(pid: 2, path: "/A.app/b", cpu: 1, energy: 0),
                  SystemRules.ProcessUse(pid: 3, path: "/bin/idle", cpu: 5, energy: 5)]
    let after = [SystemRules.ProcessUse(pid: 1, path: "/A.app/a", cpu: 2, energy: 2_000_000_000),
                 SystemRules.ProcessUse(pid: 2, path: "/A.app/b", cpu: 2, energy: 2_000_000_000),
                 SystemRules.ProcessUse(pid: 3, path: "/bin/idle", cpu: 5, energy: 5),
                 SystemRules.ProcessUse(pid: 4, path: "/bin/new", cpu: 9, energy: 9)]
    check(SystemRules.topApps(before: before, after: after, seconds: 2, count: 5)
          == [.init(name: "A", path: "/A.app", cpu: 1, watts: 2)], "energy users are summed per app over the interval")

    // Uninstaller
    let app = UninstallRules.App(bundleID: "com.x.app", name: "App", parts: ["com.x.app.helper", "io.other.part"],
                                 groups: ["TEAM.shared"], team: "TEAM")
    let others = [UninstallRules.Other(bundleID: "com.x.app.beta", groups: ["TEAM.both"])]
    func match(_ file: String, shared: Bool = false, byName: Bool = false) -> UninstallRules.Confidence? {
        UninstallRules.match(file, app: app, others: others, shared: shared, byName: byName)?.confidence
    }
    check(match("com.x.app") == .certain && match("com.x.app.plist") == .certain && match("com.x.app.savedState") == .certain
          && match("io.other.part.plist") == .certain && match("TEAM.shared", shared: true) == .certain
          && match("group.com.x.app.share", shared: true) == .certain, "identifier, helpers and signed containers are certain")
    check(match("com.x.app.ABC.plist") == .likely, "a longer name is only likely")
    check(match("com.x.apple") == nil && match("com.x.app.beta.plist") == nil && match("TEAM.com.x.app") == nil
          && match("TEAM.both", shared: true) == nil, "look-alikes and another app's files are not offered")
    check(match("App", byName: true) == nil && UninstallRules.match("App", app: app, others: [], byName: true)?.confidence == .possible
          && match("App") == nil, "a name alone is only possible, and never with a sister app installed")
    check(UninstallRules.match("com.anything", app: .init(bundleID: "com", name: ""), others: []) == nil,
          "a vague identifier matches nothing")
    check(UninstallRules.isProtected(bundleID: "com.apple.Safari", path: "/Applications/Safari.app")
          && UninstallRules.isProtected(bundleID: "com.hoverfocus.app", path: "/Applications/Expat.app")
          && UninstallRules.isProtected(bundleID: "x.y", path: "/System/Applications/Y.app")
          && !UninstallRules.isProtected(bundleID: "com.x.app", path: "/Applications/App.app"), "Apple's apps and Expat stay")
}

func toolRules() {
    // Color Picker
    let white = ColorRules.RGB(red: 1, green: 1, blue: 1), red = ColorRules.RGB(red: 1, green: 0, blue: 0)
    check(ColorRules.text(red, .hex) == "#FF0000" && ColorRules.text(red, .hex, uppercase: false) == "#ff0000"
          && ColorRules.text(red, .rgb) == "rgb(255, 0, 0)" && ColorRules.text(red, .hsl) == "hsl(0, 100%, 50%)"
          && ColorRules.text(white, .hsl) == "hsl(0, 0%, 100%)", "colors are written in every format")
    check(ColorRules.parse("#2F7FEE").map { ColorRules.text($0, .hex) } == "#2F7FEE" && ColorRules.parse("#12") == nil,
          "and read back")

    // Keep Awake
    var choices = KeepAwakeRules.Choices()
    var now = KeepAwakeRules.Situation()
    now.battery = 0.1
    check(KeepAwakeRules.verdict(choices, now, remaining: nil) == .waiting("Paused: the battery is low"), "a low battery pauses it")
    now.onPower = true
    check(KeepAwakeRules.verdict(choices, now, remaining: nil) == .awake("Awake until you switch it off"), "unless plugged in")
    choices.mode = .timer
    check(KeepAwakeRules.verdict(choices, now, remaining: 0) == .expired
          && KeepAwakeRules.verdict(choices, now, remaining: 5400) == .awake("Awake for 1 h 30 min more"), "timers count down and end")
    choices.mode = .conditions
    check(KeepAwakeRules.verdict(choices, now, remaining: nil) == .waiting("Waiting: nothing you chose is happening"),
          "conditions that are not chosen do not count")
    choices.onPower = true
    now.apps = ["Xcode"]
    check(KeepAwakeRules.verdict(choices, now, remaining: nil) == .awake("Awake: Xcode running, plugged in"), "any chosen one does")
    check(KeepAwakeRules.quoted("a'b") == "'a'\\''b'", "paths cannot break out of the administrator script")
    let awake = KeepAwakeSettings(defaults: defaults)
    check(!awake.power.isOn && !awake.config.lidClosed && awake.config.choices.stopOnLowBattery,
          "Keep Awake starts off, with the lid left alone")

    // Cleaner
    check(CleanerRules.bundleID(of: "com.vendor.app.plist") == "com.vendor.app" && CleanerRules.bundleID(of: "Google") == nil
          && CleanerRules.bundleID(of: "my.file.txt") == nil && CleanerRules.bundleID(of: "com.vendor") == nil,
          "only items named like a bundle ID can be leftovers")
    check(["com.apple.Safari", "com.1password.mac", "com.docker.docker", "huggingface", "uv", "com.hoverfocus.app", ".hidden"]
            .allSatisfy { !CleanerRules.mayClearCache($0) } && CleanerRules.mayClearCache("com.louvre.viewer"),
          "secrets, models and package stores are never offered")
    check(CleanerRules.safety(of: "com.vendor.app") == .safe && CleanerRules.safety(of: "JetBrains") == .review
          && CleanerRules.safety(of: "Some Folder") == .review, "only what an app will rebuild is ticked")
    check(!CleanerRules.isOrphan("com.vendor.helper", installed: ["com.vendor.app"])
          && !CleanerRules.isOrphan("com.other.app.helper", installed: ["com.other.app"])
          && !CleanerRules.isOrphan("com.apple.x", installed: []) && CleanerRules.isOrphan("com.gone.app", installed: ["com.vendor.app"]),
          "anything an installed app's maker may own stays")
    let day = Date(timeIntervalSince1970: 1_000_000)
    check(CleanerRules.isDue(last: day, schedule: .daily, now: day + 90_000) && !CleanerRules.isDue(last: day, schedule: .weekly, now: day + 90_000)
          && !CleanerRules.isDue(last: nil, schedule: .off, now: day), "a schedule runs when due")
    let cleaner = CleanerSettings(defaults: defaults)
    check(cleaner.config.schedule == .off && !cleaner.config.permanently && cleaner.config.days == 7,
          "the Cleaner never runs on its own, or deletes for good, unless asked")

    // Volume Mixer
    check(!MixerRules.needsTap(volume: 1, muted: false, loudness: false) && MixerRules.needsTap(volume: 1, muted: true, loudness: false)
          && MixerRules.needsTap(volume: 1, muted: false, loudness: true)
          && MixerRules.needsTap(volume: 0.5, muted: false, loudness: false), "only changed apps are touched")
    check(MixerRules.gain(volume: 3, muted: false, boost: true) == 3 && MixerRules.gain(volume: 3, muted: false, boost: false) == 1
          && MixerRules.gain(volume: 0.5, muted: true, boost: true) == 0, "boost and mute set the gain")
    check([true, false].allSatisfy { boost in
        [0.0, 0.1, 0.5, 1.0].allSatisfy { abs(MixerRules.volume(at: MixerRules.position(of: $0, boost: boost), boost: boost) - $0) < 0.001 }
    } && abs(MixerRules.volume(at: MixerRules.position(of: 2.5, boost: true), boost: true) - 2.5) < 0.001,
          "slider positions and volumes agree")
    check(abs(MixerRules.volume(at: 1, boost: true) - 4) < 0.001 && MixerRules.volume(at: MixerRules.unity + 0.01, boost: true) == 1
          && MixerRules.volume(at: 0.99, boost: false) == 1 && MixerRules.volume(at: 0.5, boost: false) == 0.125,
          "the slider tops out at 400%, catches at 100% and follows loudness as heard")
    let order = MixerRules.ordered([.init(id: "a", name: "Zed", playing: true), .init(id: "b", name: "Alpha", playing: false),
                                    .init(id: "c", name: "Mail", playing: false)], pinned: ["c"])
    check(order.map(\.id) == ["c", "a", "b"], "favorites first, then what is playing")
    let mixer = MixerSettings(defaults: defaults)
    mixer.set(volume: 0.4, of: "a")
    mixer.set(volume: 0.999, of: "b")
    check(mixer.volumes == ["a": 0.4] && !mixer.power.isOn, "a volume of 100% leaves no trace")
    mixer.flush()
    check(MixerSettings(defaults: defaults).volumes == ["a": 0.4], "and volumes are saved")
    soundProcessing()
}

/// The sound processing, measured on made signals. Nothing is played.
func soundProcessing() {
    let rate = 48_000.0
    /// Runs a signal through, returning what comes out once the look-ahead has filled.
    func run(_ input: [Float], gain: Float, start: Float? = nil, loudness: Bool = false) -> [Float] {
        let dsp = AudioDSP(sampleRate: rate, gain: start ?? gain)
        dsp.target = gain
        dsp.loudness = loudness
        return input.map { sample in
            var l = sample, r = sample
            dsp.process(&l, &r)
            return l
        }
    }
    func sine(_ amplitude: Float, seconds: Double = 1, hz: Double = 1000) -> [Float] {
        (0..<Int(rate * seconds)).map { amplitude * Float(sin(2 * .pi * hz * Double($0) / rate)) }
    }
    /// The share of a settled signal that is not the 1 kHz tone it went in as.
    func distortion(_ out: [Float]) -> Double {
        let part = Array(out.suffix(4800))
        var s = 0.0, c = 0.0
        for (i, x) in part.enumerated() {
            s += Double(x) * sin(2 * .pi * 1000 * Double(i) / rate)
            c += Double(x) * cos(2 * .pi * 1000 * Double(i) / rate)
        }
        s *= 2 / Double(part.count)
        c *= 2 / Double(part.count)
        var total = 0.0, rest = 0.0
        for (i, x) in part.enumerated() {
            let tone = s * sin(2 * .pi * 1000 * Double(i) / rate) + c * cos(2 * .pi * 1000 * Double(i) / rate)
            total += Double(x * x)
            rest += (Double(x) - tone) * (Double(x) - tone)
        }
        return (rest / total).squareRoot()
    }
    func peak(_ x: [Float]) -> Float { x.map(abs).max() ?? 0 }
    let delay = AudioDSP(sampleRate: rate, gain: 1).delay

    let half = run(sine(0.8), gain: 0.5)
    check(zip(half.dropFirst(delay), sine(0.8)).allSatisfy { abs($0 - $1 * 0.5) < 0.000_01 },
          "turning down changes the level and nothing else, \(Int(Double(delay) / rate * 1000)) ms later")
    let boosted = run(sine(0.2), gain: 4)
    check(abs(peak(boosted) - 0.8) < 0.001 && distortion(boosted) < 0.000_1, "quiet sound boosted 12 dB stays clean")
    let limited = run(sine(0.9), gain: 4)
    check(peak(limited) <= AudioDSP.ceiling && peak(Array(limited.suffix(4800))) > 0.94,
          "loud sound boosted 12 dB stays under full scale")
    check(distortion(limited) < 0.01, String(format: "and clean: %.3f%% distortion, where the old curve gave over 10%%",
                                             distortion(limited) * 100))
    var burst = sine(0.05, seconds: 0.2)
    burst += sine(1, seconds: 0.1)
    burst += sine(0.05, seconds: 0.5)
    let caught = run(burst, gain: 4)
    check(peak(caught) <= AudioDSP.ceiling, "a sudden loud sound never gets past")
    check(abs(peak(Array(caught.suffix(2400))) - 0.2) < 0.01, "and the level comes back afterwards")
    let tone = sine(0.2)
    let moved = run(tone, gain: 1, start: 0)
    let jumps = zip(moved.dropFirst(), moved).map { abs($0 - $1) }.max()!
    check(jumps < 0.2 * 2 * .pi * 1000 / Float(rate) * 1.05 && abs(peak(Array(moved.suffix(480))) - 0.2) < 0.001,
          "a change of level slides, with no click")
    check(peak(run(sine(0.02), gain: 1, loudness: true)) > 0.05 && peak(Array(run(sine(0.8), gain: 1, loudness: true).suffix(4800))) < 0.9,
          "loudness lifts quiet sound and leaves loud sound where it is")
}

func displayRules() {
    let started = Date()
    check(DisplayRules.within(0.1) { Thread.sleep(forTimeInterval: 5); return 1 } == nil && -started.timeIntervalSinceNow < 1
          && DisplayRules.within(1) { 7 } == 7, "a monitor call that never returns is given up on")
    check(DisplayRules.tone(0, contrast: 1.2, dim: 1) == 0 && DisplayRules.tone(1, contrast: 1.2, dim: 1) == 1
          && DisplayRules.tone(0.5, contrast: 1.2, dim: 1) < 0.45 && DisplayRules.tone(0.5, contrast: 0.85, dim: 1) > 0.54
          && DisplayRules.tone(1, contrast: 1, dim: 0) == Float(DisplayRules.dimmingFloor)
          && DisplayRules.tone(0.5, contrast: 9, dim: 1) == DisplayRules.tone(0.5, contrast: 1.35, dim: 1),
          "text contrast bends the midtones, keeps black and white, and stays in range")
    check(DisplayRules.getRequest(.brightness) == [0x82, 0x01, 0x10, 0x6E ^ 0x82 ^ 0x01 ^ 0x10], "a monitor is asked in DDC's words")
    let set = DisplayRules.setRequest(.volume, 300)
    check(Array(set.prefix(5)) == [0x84, 0x03, 0x62, 0x01, 0x2C] && set.reduce(0x6E ^ 0x51, ^) == 0, "and told with a checksum")
    var reply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x50]
    reply.append(reply.reduce(0x50, ^))
    check(DisplayRules.reply(reply, for: .brightness).map { $0.current == 80 && $0.max == 100 } == true, "its answer is read")
    var bad = reply
    bad[9] = 0x51
    var unsupported = reply
    unsupported[3] = 1
    unsupported[10] = unsupported.prefix(10).reduce(0x50, ^)
    check(DisplayRules.reply(bad, for: .brightness) == nil && DisplayRules.reply(reply, for: .contrast) == nil
          && DisplayRules.reply(unsupported, for: .brightness) == nil && DisplayRules.reply([0, 1], for: .brightness) == nil,
          "damaged, mistaken and unsupported answers are refused")

    check(DisplayRules.stepped(0.5, up: true, .whole) == 0.5625 && DisplayRules.stepped(0.99, up: true, .whole) == 1
          && DisplayRules.stepped(0, up: false, .quarter) == 0 && DisplayRules.stepped(0.503, up: false, .half) == 0.46875,
          "keys move in sixteenths or finer, on the grid")
    check(DisplayRules.level(0, hardware: false, extra: false).picture == DisplayRules.dimmingFloor
          && DisplayRules.level(0, hardware: true, extra: true) == .init(hardware: 0, picture: DisplayRules.dimmingFloor)
          && DisplayRules.level(0.25, hardware: true, extra: true) == .init(hardware: 0, picture: 1)
          && DisplayRules.level(1, hardware: true, extra: true) == .init(hardware: 1, picture: 1)
          && DisplayRules.level(0.4, hardware: true, extra: false) == .init(hardware: 0.4, picture: 1),
          "dimming has a floor, below the monitor's minimum only when asked")
    check(abs(DisplayRules.level(DisplayRules.position(hardware: 0.6, extra: true), hardware: true, extra: true).hardware! - 0.6) < 0.001,
          "slider and monitor agree")
    let down = DisplayRules.key(subtype: 8, data: 2 << 16 | 0x0A00)
    check(down?.key == .brightnessUp && down?.down == true && DisplayRules.key(subtype: 8, data: 7 << 16 | 0x0B00)?.down == false
          && DisplayRules.key(subtype: 8, data: 16 << 16) == nil && DisplayRules.key(subtype: 1, data: 2 << 16) == nil,
          "brightness and volume keys are recognised, others are not")
    let a = DisplayRules.Identity(vendor: 1, model: 2, serial: 9), b = DisplayRules.Identity(vendor: 1, model: 2, serial: 0)
    check(DisplayRules.nameKey(a, among: [a, b], index: 0) == "1:2:9" && DisplayRules.nameKey(a, among: [a, a], index: 1) == "1:2:port1"
          && DisplayRules.nameKey(b, among: [b], index: 0) == "1:2:port0", "names follow the serial when it tells monitors apart")
    let panel = "1080x1920"
    check(DisplayRules.carryOver(key: "n", panel: panel, connected: ["n"], saved: ["o"], seen: ["o": panel], externals: 1) == "o",
          "a monitor with a new identity takes what the same panel had saved")
    check(DisplayRules.carryOver(key: "n", panel: panel, connected: ["n"], saved: ["o", "p"], seen: ["o": panel, "p": panel], externals: 1) == nil,
          "two candidates: nothing is guessed")
    check(DisplayRules.carryOver(key: "n", panel: panel, connected: ["n"], saved: ["o"], seen: ["o": "800x600"], externals: 1) == nil,
          "another panel size is another monitor")
    check(DisplayRules.carryOver(key: "n", panel: panel, connected: ["n", "o"], saved: ["o"], seen: ["o": panel], externals: 2) == nil,
          "a key still connected is never taken")
    check(DisplayRules.carryOver(key: "n", panel: panel, connected: ["n"], saved: ["o"], seen: [:], externals: 1) == "o"
          && DisplayRules.carryOver(key: "n", panel: panel, connected: ["n", "x"], saved: ["o"], seen: [:], externals: 2) == nil,
          "settings from before panels were recorded move only with a single external monitor")
    func mode(_ w: Int, _ scale: Int, _ hz: Double, _ id: Int32) -> DisplayRules.Mode {
        .init(width: w, height: w * 9 / 16, pixelWidth: w * scale, pixelHeight: w * 9 / 16 * scale, refresh: hz, id: id)
    }
    let modes = [mode(1920, 1, 60, 1), mode(1920, 2, 60, 2), mode(1280, 1, 60, 3), mode(1920, 1, 50, 4)]
    check(DisplayRules.sizes(modes, refresh: 60).map(\.id) == [2, 3], "one of each size, the sharp one")
    check(DisplayRules.refreshRates(modes, size: modes[0]) == [60, 50], "and its refresh rates")
    func screenMode(_ w: Int, _ h: Int, _ scale: Int, _ hz: Double = 60) -> DisplayRules.Mode {
        .init(width: w, height: h, pixelWidth: w * scale, pixelHeight: h * scale, refresh: hz, id: Int32(w + scale))
    }
    let all = [screenMode(1920, 1080, 2), screenMode(1600, 900, 2), screenMode(1600, 900, 2, 75), screenMode(640, 360, 2),
               screenMode(1280, 960, 2), screenMode(1920, 1080, 1), screenMode(1080, 1920, 2)]
    check(DisplayRules.offered(all, sharp: true, shape: 16.0 / 9).map(\.width) == [1600, 1920]
          && DisplayRules.offered(all, sharp: false, shape: 16.0 / 9).map(\.width) == [1920]
          && DisplayRules.offered(all, sharp: true, shape: 9.0 / 16).map(\.width) == [1080],
          "the slider offers sizes of the screen's shape, large enough to use")
    check(DisplayRules.mode(all, width: 1600, height: 900, sharp: true, refresh: 75)?.refresh == 75
          && DisplayRules.mode(all, width: 1600, height: 900, sharp: false, refresh: 60) == nil, "and picks the nearest refresh rate")
    check(DisplayRules.origin(of: CGSize(width: 100, height: 100), beside: CGSize(width: 200, height: 200), .left) == CGPoint(x: -100, y: 50)
          && DisplayRules.origins([1: CGPoint(x: 0, y: 0), 2: CGPoint(x: -100, y: 20)], makingMain: 2)
             == [1: CGPoint(x: 100, y: -20), 2: .zero], "arrangement arithmetic")
    check(DisplayRules.profileTitle("VA2209 Series-88A411D7-238C-40C6-830E-4ACD43088300") == "VA2209 Series"
          && DisplayRules.profileTitle("sRGB IEC61966-2.1") == "sRGB IEC61966-2.1"
          && DisplayRules.profileTitle("Display P3") == "Display P3" && DisplayRules.profileTitle("VA221A-H") == "VA221A-H",
          "a profile made for a screen loses its identifiers, other names stay")
    let long = DisplayRules.profileTitle("An unusually long calibrated profile name for one monitor")
    check(long.count <= 34 && long.contains("…") && long.hasPrefix("An unusually") && long.hasSuffix("monitor"), "long names are cut in the middle")
    check(DisplayRules.profileOrder(["sRGB", "VA2209 Series", "Display P3"], for: "VA2209") == [1, 0, 2], "profiles named after the screen come first")
    let labelled = DisplayRules.tickLabels(count: 12, current: 3, native: 11, room: 300)
    check(labelled.contains(3) && labelled.contains(11) && labelled.contains(0)
          && labelled.sorted().adjacentPairs.allSatisfy { Double($1 - $0) * 300 / 11 >= 74 }, "slider labels name the used and native size and never overlap")
    check(DisplayRules.tickLabels(count: 1, current: 0, native: nil, room: 100) == [0] && DisplayRules.tickLabels(count: 0, current: 0, native: nil, room: 100).isEmpty,
          "and cope with one size or none")
    let fade = DisplayRules.fade(from: 1, to: 0.7, steps: 6)
    check(fade.count == 6 && abs(fade.last! - 0.7) < 1e-9 && zip(fade, fade.dropFirst()).allSatisfy { $0 > $1 }, "a fade goes straight there in steps")
    let settings = DisplaySettings(defaults: defaults)
    check(settings.power.isOn && !settings.keys && !settings.extraDimming && settings.contrast.isEmpty,
          "Displays changes nothing until asked")
}

private extension Array {
    var adjacentPairs: [(Element, Element)] { zip(self, dropFirst()).map { ($0, $1) } }
}

func usageRules() {
    print("-- Network usage")
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }
    typealias B = NetworkRules.Bytes
    let moved = NetworkUsage.delta(from: ["en0": B(down: 100, up: 10), "en1": B(down: 5, up: 5)],
                                   to: ["en0": B(down: 600, up: 40), "en1": B(down: 5, up: 5), "en7": B(down: 9_000, up: 9_000)])
    check(moved == ["en0": .init(down: 500, up: 30)], "what passed is the difference; an idle or new interface counts nothing yet")
    let reset = NetworkUsage.delta(from: ["en0": B(down: 9_000, up: 900)], to: ["en0": B(down: 70, up: 7)])
    check(reset == ["en0": .init(down: 70, up: 7)], "a counter that went back (a restart) counts from zero")

    var ledger = NetworkUsage.Ledger()
    NetworkUsage.add(["en0": .init(down: 100, up: 10)], on: at(2026, 12, 15), to: &ledger, cal)
    NetworkUsage.add(["en0": .init(down: 50, up: 5), "utun3": .init(down: 1, up: 1)], on: at(2026, 12, 15, 23), to: &ledger, cal)
    NetworkUsage.add(["en0": .init(down: 7, up: 7)], on: at(2026, 12, 16, 0), to: &ledger, cal)
    NetworkUsage.add(["en0": .init(down: 1000, up: 0)], on: at(2025, 3, 2), to: &ledger, cal)
    check(NetworkUsage.amount(onDay: at(2026, 12, 15), in: ledger, cal).total == 167
          && NetworkUsage.amount(onDay: at(2026, 12, 15), in: ledger, interface: "en0", cal).down == 150, "a day adds up, for all or one interface")
    check(NetworkUsage.amount(inMonth: at(2026, 12, 1), in: ledger, cal).total == 181 && ledger.since == "2025-03-02", "so does a month")
    let days = NetworkUsage.series(ledger, range: .days, anchor: at(2026, 12, 20), cal)
    check(days.count == 31 && days[14].amount.down == 151 && days[15].amount.down == 7 && days[0].amount.total == 0, "a month's chart has every day")
    let months = NetworkUsage.series(ledger, range: .months, anchor: at(2026, 6, 1), cal)
    check(months.count == 12 && months[11].amount.total == 181 && months[0].amount.total == 0, "a year's chart has every month")
    let years = NetworkUsage.series(ledger, range: .years, anchor: at(2026, 6, 1), cal)
    check(years.map(\.label) == ["2022", "2023", "2024", "2025", "2026"] && years[3].amount.down == 1000 && years[4].amount.total == 181,
          "and the last five years")
    check(NetworkUsage.series(ledger, range: .days, anchor: at(2026, 2, 1), cal).count == 28, "a short month has fewer bars")
    check(NetworkUsage.interfaces(ledger) == ["en0", "utun3"], "interfaces seen are listed")

    NetworkUsage.trim(&ledger, now: at(2026, 12, 15), cal)
    check(ledger.days["2025-03-02"] != nil && ledger.months.isEmpty, "days inside the keep time stay as days")
    NetworkUsage.trim(&ledger, now: at(2031, 1, 15), cal)
    check(ledger.days["2026-12-15"] == nil && ledger.months["2026-12"]?["en0"]?.down == 157 && ledger.months["2025-03"] == nil,
          "later days fold into months, and months are dropped after five years")
    check(NetworkUsage.amount(inMonth: at(2026, 12, 1), in: ledger, cal).total == 181, "folding loses nothing")

    check(NetworkUsage.dayKey(at(2026, 1, 5), cal) == "2026-01-05" && NetworkUsage.monthKey(at(2026, 1, 5), cal) == "2026-01", "keys are plain dates")
    check(NetworkUsage.step(at(2026, 12, 15), range: .days, by: 1, cal) == at(2027, 1, 15) && NetworkUsage.step(at(2026, 6, 1), range: .years, by: -1, cal) == at(2021, 6, 1),
          "the stepper moves a month, a year or five years")
    let next = NetworkUsage.nextCheckpoint(after: at(2026, 12, 15, 23), cal)
    check(next > at(2026, 12, 15, 23) && next <= at(2026, 12, 16, 0).addingTimeInterval(1), "the day change is a checkpoint")
    check(NetworkUsage.nextCheckpoint(after: at(2026, 12, 15, 5), cal) == at(2026, 12, 15, 6), "and otherwise every hour")
    check(NetworkUsage.csv(ledger).hasPrefix("period,interface,downloaded_bytes,uploaded_bytes\n2026-12,en0,157,"), "history exports as CSV")
    var round = NetworkUsage.Ledger()
    NetworkUsage.add(["en0": .init(down: 1, up: 2)], on: at(2026, 1, 1), to: &round, cal)
    check((try? JSONDecoder().decode(NetworkUsage.Ledger.self, from: JSONEncoder().encode(round))) == round, "the ledger survives being saved")

    print("-- Speed test arithmetic")
    check(NetworkRules.chunks(of: 1_000_000_000) == Array(repeating: 100_000_000, count: 10) && NetworkRules.chunks(of: 250_000_000) == [100_000_000, 100_000_000, 50_000_000]
          && NetworkRules.chunks(of: 0).isEmpty, "a large transfer is asked for in pieces of at most 100 MB")
    check(NetworkRules.nextRequest(last: nil, seconds: nil, left: 50_000_000) == 1_000_000 && NetworkRules.nextRequest(last: nil, seconds: nil, left: 300_000) == 300_000,
          "automatic starts with one megabyte")
    check(NetworkRules.nextRequest(last: 1_000_000, seconds: 0.01, left: 900_000_000) == 8_000_000, "and grows at most eightfold")
    check(NetworkRules.nextRequest(last: 40_000_000, seconds: 0.5, left: 900_000_000) == 80_000_000 && NetworkRules.nextRequest(last: 80_000_000, seconds: 0.1, left: 900_000_000) == 100_000_000,
          "toward a second's worth, never beyond a piece")
    check(NetworkRules.nextRequest(last: 40_000_000, seconds: 8, left: 900_000_000) == 5_000_000 && NetworkRules.nextRequest(last: 4_000_000, seconds: 8, left: 900_000_000) == 1_000_000
          && NetworkRules.nextRequest(last: 40_000_000, seconds: 1, left: 3_000_000) == 3_000_000, "shrinks on a slow line, and stops at what is left")
    check(NetworkRules.median([5, 1, 3]) == 3 && NetworkRules.median([4, 2]) == 3 && NetworkRules.median([]) == 0 && NetworkRules.jitter([10, 14, 10]) == 4 && NetworkRules.jitter([7]) == 0,
          "median and jitter of round trips")
    check(NetworkRules.bitsPerSecond(bytes: 12_500_000, seconds: 1) == 100_000_000 && NetworkRules.bitsPerSecond(bytes: 1, seconds: 0) == 0, "bits a second")
    check(NetworkRules.linkSpeed(940_000_000) == "940 Mb/s" && NetworkRules.linkSpeed(4_200_000) == "4.2 Mb/s" && NetworkRules.linkSpeed(2_400_000_000) == "2.40 Gb/s", "speeds read as providers give them")
    let meta = Data(#"{"city":"Singapore","colo":"SIN","asOrganization":"Test Telecom","clientIp":"1.2.3.4"}"#.utf8)
    check(NetworkRules.server(fromMeta: meta) == .init(name: "Cloudflare", city: "Singapore", code: "SIN", provider: "Test Telecom")
          && NetworkRules.server(fromMeta: meta)?.label == "Cloudflare, Singapore (SIN)", "the server is named from Cloudflare's answer")
    let newer = Data(#"{"colo":{"iata":"FRA","city":"Frankfurt"}}"#.utf8)
    check(NetworkRules.server(fromMeta: newer)?.label == "Cloudflare, Frankfurt (FRA)" && NetworkRules.server(fromMeta: Data("nope".utf8)) == nil, "also in the newer shape")
    check(NetworkRules.appleServer(from: Data(#"{"test_endpoint":"sg1.aaplimg.com"}"#.utf8)) == "Apple, sg1.aaplimg.com" && NetworkRules.appleServer(from: Data("{}".utf8)) == "Apple",
          "and Apple's by the host it used")

    print("-- Menu bar background")
    var plate = ReadoutBackground()
    check(!plate.isFilled && plate.padding == 0 && plate.ink == .labelColor, "no background changes nothing")
    plate.preset = .black
    check(plate.ink == .white, "light lettering on black")
    plate.preset = .white
    check(plate.ink != .white && plate.ink != .labelColor, "dark lettering on white")
    plate.preset = .custom
    plate.custom = "#FFE08A"
    check(ReadoutBackground.isLight(plate.base) && !ReadoutBackground.isLight(NSColor(hex: "#1B3A6B")!), "a custom color decides by its brightness")
    plate.opacity = 0.3
    check(plate.ink == .labelColor && plate.fill.alphaComponent == 0.3, "a mostly see-through plate lets the menu bar decide")
    plate.opacity = 5
    check(plate.fill.alphaComponent == 1, "opacity stays in range")
    check(ReadoutBackground(stored: plate.stored).preset == .custom && ReadoutBackground(stored: ["preset": "nope", "opacity": 0.0]).opacity == 0.2, "it is saved and read back, bad values corrected")
}

func appearanceRules() {
    print("-- Appearance")
    let suite = UserDefaults(suiteName: "com.hoverfocus.app.appearance-test")!
    suite.removePersistentDomain(forName: "com.hoverfocus.app.appearance-test")
    let settings = AppSettings(defaults: suite)
    check(settings.appearance == .system && AppSettings.Appearance.system.value == nil, "Expat follows macOS until told otherwise")
    settings.appearance = .dark
    check(AppSettings(defaults: suite).appearance == .dark && AppSettings.Appearance.dark.value?.name == .darkAqua
          && AppSettings.Appearance.light.value?.name == .aqua, "dark and light are remembered")
    suite.set("nonsense", forKey: "appearance")
    check(AppSettings(defaults: suite).appearance == .system, "a bad value means system")
    suite.removePersistentDomain(forName: "com.hoverfocus.app.appearance-test")
}
