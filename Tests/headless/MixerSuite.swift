import Cocoa

func mixerSuite() {
    print("-- Volume Mixer")
    guard #available(macOS 14.2, *) else { return skip("mixer: needs macOS 14.2") }
    let probe = Process()
    probe.executableURL = work.appendingPathComponent("ProbeQuitA.app/Contents/MacOS/probe")
    probe.arguments = [work.appendingPathComponent("tone.log").path, "tone"]
    let settings = MixerSettings(defaults: testDefaults)
    let model = MixerModel(settings: settings)
    MixerModel.idle = 1
    settings.onLevel = { model.apply() }
    settings.onList = { model.refresh() }
    model.start()
    model.watch(true)
    check(!model.output.isEmpty, "the output device is read (\(model.output))")
    try! probe.run()
    defer { probe.terminate() }
    let id = "com.hoverfocus.probe.quita"
    check(eventually(10) { model.apps.contains { $0.id == id && $0.playing } }, "an app that starts playing appears, without polling")
    check(model.activeTaps == 0, "at 100% no app is touched")
    check(!model.apps.contains { $0.path == Bundle.main.bundlePath }, "Expat does not list itself")

    if model.permission == .granted, let device = AudioSystem.outputDevice?.uid {
        // Everything but this process, without muting anything and replayed at nothing: no audible effect.
        let own = AudioSystem.process(of: getpid()).map { [$0] } ?? []
        let tap = AudioTap(processes: own, outputUID: device, gain: 0, everythingBut: true, muted: false)
        check(tap != nil && eventually(3) { (tap?.peakHeard ?? 0) > 0.0001 }, "a tap of everything hears the probe")
        tap?.invalidate()
    }

    if model.permission == .granted {
        settings.set(volume: 0.5, of: id)
        check(eventually(5) { model.activeTaps == 1 }, "a changed volume takes the app's sound")
        pause(1.5)
        check((model.tap(of: id)?.peakHeard ?? 0) > 0.0001, "which arrives (peak \(model.tap(of: id)?.peakHeard ?? 0))")
        check(model.tap(of: id)?.gain == 0.5, "and plays at the chosen level")
        settings.toggleMute(id)
        check(model.tap(of: id)?.gain == 0, "mute silences it")
        settings.toggleMute(id)
        settings.set(volume: 1, of: id)
        check(model.activeTaps == 1 && model.tap(of: id)?.gain == 1, "back at 100% the sound passes unchanged")
        settings.set(volume: 0.4, of: id)
        check(model.tap(of: id)?.gain == 0.4, "so moving on again needs no rebuilding")
        settings.set(volume: 1, of: id)
        check(eventually(3) { model.activeTaps == 0 }, "and after a while it is let go")
        settings.toggleLoudness(id)
        check(eventually(5) { model.tap(of: id)?.loudness == true }, "loudness takes the sound at 100% too")
        settings.toggleLoudness(id)
        check(eventually(3) { model.activeTaps == 0 }, "and lets go")
        settings.set(volume: 3, of: id)
        check(eventually(5) { model.tap(of: id)?.gain == 3 && (model.tap(of: id)?.rounds ?? 0) > 20 }, "boost to 300% runs")
        settings.set(volume: 1, of: id)
        eventually(3) { model.activeTaps == 0 }
        settings.set(volume: 1.5, of: id)
        eventually(5) { model.activeTaps == 1 }
        model.stop()
        check(model.activeTaps == 0, "switching the mixer off lets every app go")
    } else {
        skip("mixer: changing a volume needs System Audio Recording for this terminal (\(model.permission)), so it is untested here")
        model.stop()
    }
    probe.terminate()
    check(eventually(8) { !model.apps.contains { $0.id == id } }, "a closed app leaves the list")
    model.watch(false)
}
