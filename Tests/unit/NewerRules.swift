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
          && QuitRules.isTarget("com.hoverfocus.probe.a", mode: .allExcept, apps: [], probesOnly: true),
          "a test build only quits probes")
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
    check(NetworkRules.passed(from: 100, to: 250) == 150 && NetworkRules.passed(from: (1 << 32) - 100, to: 50) == 150
          && NetworkRules.passed(from: 5000, to: 10) == 0, "counters that wrap are followed, reset ones count nothing")
    let session = NetworkRules.session(now: ["en0": .init(down: 900, up: 50), "en1": .init(down: 10, up: 10), "en2": .init(down: 7, up: 7)],
                                       baseline: ["en0": .init(down: 100, up: 20), "en1": .init(down: 500, up: 0)])
    check(session == .init(down: 810, up: 40), "session totals are counted from the start, per interface")
    let netstat = """
        Name Mtu Network Address Ipkts Ierrs Ibytes Opkts Oerrs Obytes Coll
        lo0 16384 <Link#1> 10 0 111 10 0 111 0
        en0 1500 <Link#14> aa:bb:cc:dd:ee:ff 5 0 106866323512 4 0 15237234069 0
        en0 1500 192.168.1 192.168.1.2 5 - 106866323512 4 - 15237234069 -
        utun0 1380 <Link#20> 0 0 0 1 0 80 0
        """
    check(NetworkRules.counters(netstat: netstat) == ["en0": .init(down: 106_866_323_512, up: 15_237_234_069)],
          "complete counters are read from netstat, for real interfaces only")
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
    func match(_ file: String, shared: Bool = false, byName: Bool = false) -> UninstallRules.Match? {
        UninstallRules.match(file, bundleID: "com.x.app", appName: "App", others: ["com.x.app.beta"], shared: shared, byName: byName)
    }
    check(match("com.x.app") == .identifier && match("com.x.app.plist") == .identifier && match("com.x.app.savedState") == .identifier
          && match("TEAM.com.x.app", shared: true) == .identifier && match("group.com.x.app.shared", shared: true) == .identifier,
          "files with the app's identifier are its own")
    check(match("com.x.apple") == nil && match("com.x.app.beta.plist") == nil && match("TEAM.com.x.app") == nil,
          "look-alikes and another app's files are not")
    check(match("App", byName: true) == .name && match("App") == nil && match("Apps", byName: true) == nil,
          "a matching name alone is only a suggestion")
    check(UninstallRules.match("com.anything", bundleID: "com", appName: "", others: []) == nil, "a vague identifier matches nothing")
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
    check(!MixerRules.needsTap(volume: 1, muted: false) && MixerRules.needsTap(volume: 1, muted: true)
          && MixerRules.needsTap(volume: 0.5, muted: false), "only changed apps are touched")
    check(MixerRules.gain(volume: 1.7, muted: false, boost: true) == 1.7 && MixerRules.gain(volume: 1.7, muted: false, boost: false) == 1
          && MixerRules.gain(volume: 0.5, muted: true, boost: true) == 0, "boost and mute set the gain")
    check(MixerRules.limited(0.5) == 0.5 && MixerRules.limited(1.6) <= 1 && MixerRules.limited(1.6) > 0.9
          && MixerRules.limited(-1.6) == -MixerRules.limited(1.6), "boosted sound is folded back, never clipped past full")
    let order = MixerRules.ordered([.init(id: "a", name: "Zed", playing: true), .init(id: "b", name: "Alpha", playing: false),
                                    .init(id: "c", name: "Mail", playing: false)], pinned: ["c"])
    check(order.map(\.id) == ["c", "a", "b"], "favorites first, then what is playing")
    let mixer = MixerSettings(defaults: defaults)
    mixer.set(volume: 0.4, of: "a")
    mixer.set(volume: 0.99, of: "b")
    check(mixer.volumes == ["a": 0.4] && !mixer.power.isOn, "volumes near 100% snap back to untouched")
}
