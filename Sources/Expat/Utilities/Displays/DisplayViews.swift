import SwiftUI

/// Tools that manage the same screens; two at once work against each other.
private var otherTool: String? {
    let known = ["pro.betterdisplay.BetterDisplay": "BetterDisplay", "fyi.lunar.Lunar": "Lunar",
                 "me.guillaumeb.MonitorControl": "MonitorControl"]
    return NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier.flatMap { known[$0] } }.first
}

private struct OtherToolNote: View {
    var body: some View {
        if let name = otherTool {
            Label("\(name) is running and manages the same screens. Quit it before changing things here.",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundStyle(.orange)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A slider that reads as a percentage, with a symbol in front.
private struct LevelSlider: View {
    let symbol: String
    let title: String
    let value: Double
    let set: (Double) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 18).foregroundStyle(.secondary).accessibilityHidden(true)
            Slider(value: Binding(get: { value }, set: set), in: 0...1)
                .controlSize(.small).tint(Theme.accent)
                .accessibilityLabel(title)
                .accessibilityValue("\(Int((value * 100).rounded())) percent")
            Text("\(Int((value * 100).rounded()))%").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 36, alignment: .trailing)
        }
    }
}

/// "1920 × 1080 · HiDPI · 60 Hz".
private func summary(_ state: DisplayState, sharp: Bool) -> String {
    guard let mode = state.mode else { return "" }
    return mode.label + (sharp ? " · HiDPI" : "") + (mode.refresh > 0 ? " · \(Int(mode.refresh.rounded())) Hz" : "")
}

/// The sizes on a slider, smaller to the left. The screen changes when the knob is let go.
private struct ResolutionSlider: View {
    let state: DisplayState
    let model: DisplayModel
    @State private var dragged: Double?

    var body: some View {
        let sizes = model.sizes(state.id)
        let current = sizes.firstIndex { $0.width == state.mode?.width && $0.height == state.mode?.height } ?? 0
        if sizes.count > 1 {
            let shown = sizes[min(Int((dragged ?? Double(current)).rounded()), sizes.count - 1)]
            HStack(spacing: 8) {
                Image(systemName: "textformat.size").frame(width: 18).foregroundStyle(.secondary).accessibilityHidden(true)
                Slider(value: Binding(get: { dragged ?? Double(current) }, set: { dragged = $0 }),
                       in: 0...Double(sizes.count - 1), step: 1) { editing in
                    guard !editing, let index = dragged.map({ Int($0.rounded()) }) else { return }
                    dragged = nil
                    if index != current && sizes.indices.contains(index) {
                        SettingsRouter.shared.holdPointer()
                        model.setSize(sizes[index], of: state.id)
                    }
                }
                .controlSize(.small).tint(Theme.accent)
                .accessibilityLabel("Resolution of \(state.name)")
                .accessibilityValue("\(shown.width) by \(shown.height)")
                Text(verbatim: "\(shown.width) × \(shown.height)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 76, alignment: .trailing)
            }
        }
    }
}

/// Darker midtones make the soft edges of dark text read heavier.
private struct ContrastSlider: View {
    let state: DisplayState
    let model: DisplayModel
    /// Passed in, so that the knob is redrawn when it changes: nothing else about the screen does.
    let value: Double

    var body: some View {
        let range = DisplayRules.contrastRange
        HStack(spacing: 8) {
            Image(systemName: "circle.lefthalf.filled").frame(width: 18).foregroundStyle(.secondary).accessibilityHidden(true)
            Slider(value: Binding(get: { value }, set: { model.setTextContrast($0, of: state.id) }), in: range)
                .controlSize(.small).tint(Theme.accent)
                .accessibilityLabel("Text contrast of \(state.name)")
            Text(value == 1 ? "Contrast" : String(format: "%+.0f%%", (value - 1) * 100))
                .font(.caption).monospacedDigit().foregroundStyle(.secondary).frame(width: 76, alignment: .trailing)
        }
        .help("Text contrast: right makes dark text heavier, left makes it lighter")
    }
}

/// The one switch for sharp text, as monitors below 4K need it.
private struct HiDPISwitch: View {
    let state: DisplayState
    let model: DisplayModel

    var body: some View {
        SwitchControl("HiDPI on \(state.name)", isOn: Binding(
            get: { model.isSharp(state.id) },
            set: {
                SettingsRouter.shared.holdPointer()
                model.setHiDPI($0, of: state.id)
            }))
            .disabled(!model.isSharp(state.id) && !model.canSharpen(state.id))
    }
}

/// The Displays tab of the menu bar panel.
struct DisplayPanel: View {
    @ObservedObject var model = DisplayModel.shared
    @ObservedObject var sound = SoftwareSound.shared

    var body: some View {
        VStack(spacing: 8) {
            OtherToolNote()
            if let change = model.pending { waiting(change) }
            ForEach(model.displays) { card($0) }
            if model.sound.applies && !model.displays.contains(where: { $0.value(.volume) != nil }) { monitorSound }
            if let problem = model.problem { Text(problem).font(.caption).foregroundStyle(.orange) }
            Button("Restore displays") { model.restoreAll() }
                .controlSize(.small)
                .help("Undoes dimming, text contrast and dithering")
        }
        .onScreen { model.watch($0) }
    }

    /// For speakers neither macOS nor the monitor can turn down.
    private var monitorSound: some View {
        HStack(spacing: 4) {
            LevelSlider(symbol: "speaker.wave.2.fill", title: "Monitor speakers", value: sound.muted ? 0 : sound.level) {
                sound.set(level: $0)
            }
            PanelButton(symbol: sound.muted ? "speaker.slash.fill" : "speaker.fill",
                        label: sound.muted ? "Unmute the monitor" : "Mute the monitor") { sound.toggleMute() }
        }
        .panelSurface()
        .help("Passes the sound through Expat to set its level, as macOS cannot")
    }

    private func waiting(_ change: PendingChange) -> some View {
        HStack {
            Text("Keep: \(change.title)?").font(.callout).lineLimit(2)
            Spacer()
            Button("Go back") { model.revert() }.controlSize(.small)
            Button("Keep") { model.confirm() }.controlSize(.small).buttonStyle(.borderedProminent).tint(Theme.accent)
        }
        .panelSurface(highlighted: true)
    }

    private func card(_ state: DisplayState) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: state.info.builtIn ? "laptopcomputer" : "display").font(.title3).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Text(state.name).font(.callout.weight(.semibold)).lineLimit(1)
                        if state.info.isMain { Text("Main").font(.caption2).foregroundStyle(.secondary) }
                    }
                    Text(summary(state, sharp: model.isSharp(state.id))).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if !state.info.builtIn && !state.apple {
                    Text("HiDPI").font(.caption.weight(.semibold))
                        .foregroundStyle(model.isSharp(state.id) ? Theme.accent : Color.secondary)
                    HiDPISwitch(state: state, model: model).controlSize(.small)
                }
            }
            ResolutionSlider(state: state, model: model)
            if !state.info.builtIn { ContrastSlider(state: state, model: model, value: model.textContrast(state.id)) }
            LevelSlider(symbol: "sun.max.fill", title: "Brightness of \(state.name)", value: state.brightness) {
                model.setBrightness($0, of: state.id)
            }
            if let volume = state.value(.volume) {
                HStack(spacing: 4) {
                    LevelSlider(symbol: "speaker.wave.2.fill", title: "Volume of \(state.name)", value: volume) {
                        model.set(.volume, to: $0, of: state.id)
                    }
                    if let mute = state.controls[.mute] {
                        PanelButton(symbol: mute.current == 1 ? "speaker.slash.fill" : "speaker.fill",
                                    label: mute.current == 1 ? "Unmute \(state.name)" : "Mute \(state.name)") {
                            model.toggleMute(state.id)
                        }
                    }
                }
            }
        }
        .panelSurface()
    }
}

struct DisplaysView: View {
    @ObservedObject var model = DisplayModel.shared
    @ObservedObject var settings = DisplaySettings.shared
    @ObservedObject var permission = AccessibilityPermission.shared
    @EnvironmentObject var toast: Toast
    @State private var weight = TextWeight.current

    var body: some View {
        VStack(spacing: 12) {
            OtherToolNote()
            ForEach(model.displays) { display($0) }
            keys
            picture
            Card {
                SettingRow("Restore displays", "Undoes dimming, text contrast and dithering") {
                    Button("Restore") {
                        model.restoreAll()
                        toast.show("Displays restored")
                    }
                }
            }
            Text("Every change to resolution, arrangement, rotation or input goes back by itself after 15 seconds unless you keep it.")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .onScreen { model.watch($0) }
        .onChange(of: settings.extraDimming) { toast.show($0 ? "Extra dimming on" : "Extra dimming off") }
        .onChange(of: settings.step) { toast.show("Brightness keys move in \($0.label.lowercased()) steps") }
    }

    private var keys: some View {
        Card {
            SettingRow("Brightness keys change the screen under the pointer", permission.isTrusted
                       ? "Also works on monitors macOS cannot adjust" : "Needs Accessibility access") {
                SwitchControl("Brightness keys change the screen under the pointer", isOn: $settings.keys)
            }
            if settings.keys {
                Divider()
                SettingRow("Each press moves by", "A whole step is a sixteenth, as in macOS") {
                    Picker("Each press moves by", selection: $settings.step) {
                        ForEach(DisplayRules.Step.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow("Change every screen together", "Instead of only the one under the pointer") {
                    SwitchControl("Change every screen together", isOn: $settings.keysAllDisplays)
                }
            }
            Divider()
            SettingRow("Volume keys control the monitor's speakers", "When sound goes out through the display cable") {
                SwitchControl("Volume keys control the monitor's speakers", isOn: $settings.volumeKeys)
            }
        }
    }

    private var picture: some View {
        Card {
            SettingRow("Extra dimming", "The lowest quarter of the slider darkens the picture below the monitor's minimum") {
                SwitchControl("Extra dimming", isOn: $settings.extraDimming)
            }
            Divider()
            SettingRow("Text weight", "Heavier can help on low resolution screens. Apps pick it up when reopened.") {
                Picker("Text weight", selection: Binding(get: { weight }, set: {
                    weight = $0
                    TextWeight.set($0)
                    toast.show("Text weight: \($0.label)")
                })) {
                    ForEach(TextWeight.Level.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().controlSize(.small).fixedSize()
            }
        }
    }

    private func display(_ state: DisplayState) -> some View {
        Card {
            SettingRow(state.name, "\(Int(state.info.native.width)) × \(Int(state.info.native.height)) panel"
                       + (state.info.isMain ? ", main display" : "")
                       + (state.hasHardware ? "" : ", brightness by darkening the picture")) {
                if !state.info.isMain { Button("Make main") { model.makeMain(state.id) } }
            }
            if !state.info.builtIn && !state.apple && !state.hasHardware || settings.blind.contains(state.key) {
                Divider()
                SettingRow("Control the monitor anyway",
                           "It does not answer over its cable. Some still obey: switch this on and try the sliders.") {
                    SwitchControl("Control the monitor anyway", isOn: Binding(
                        get: { settings.blind.contains(state.key) },
                        set: { on in
                            if on { settings.blind.append(state.key) } else { settings.blind.removeAll { $0 == state.key } }
                            model.forgetControls()
                        }))
                }
            }
            Divider()
            SettingRow("Name", "To tell monitors apart") {
                TextField("Name", text: Binding(
                    get: { settings.names[state.key] ?? "" },
                    set: { settings.names[state.key] = $0.isEmpty ? nil : $0 }), prompt: Text(state.info.name))
                    .textFieldStyle(.roundedBorder).frame(width: 190).labelsHidden()
                    .onSubmit { model.refresh() }
            }
            Divider()
            LevelSlider(symbol: "sun.max.fill", title: "Brightness", value: state.brightness) {
                model.setBrightness($0, of: state.id)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            ForEach([(DisplayRules.Code.contrast, "circle.lefthalf.filled", "Contrast"),
                     (.sharpness, "triangle", "Sharpness"), (.volume, "speaker.wave.2.fill", "Speaker volume")], id: \.2) {
                code, symbol, title in
                if let value = state.value(code) {
                    Divider()
                    HStack(spacing: 8) {
                        Text(title).frame(width: 110, alignment: .leading)
                        LevelSlider(symbol: symbol, title: title, value: value) { model.set(code, to: $0, of: state.id) }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                }
            }
            Divider()
            if !state.info.builtIn && !state.apple {
                SettingRow("HiDPI (sharper text)", model.isSharp(state.id) || model.canSharpen(state.id)
                           ? "Draws the screen with twice the pixels and scales it to the panel. Matters most below 4K."
                           : "macOS offers this screen no sharp mode.") {
                    HiDPISwitch(state: state, model: model)
                }
                Divider()
            }
            SettingRow("Resolution", summary(state, sharp: model.isSharp(state.id))) {
                if let mode = state.mode, !model.isSharp(state.id) {
                    let rates = DisplayRules.refreshRates(state.modes, size: mode)
                    if rates.count > 1 {
                        Menu("\(Int(mode.refresh.rounded())) Hz") {
                            ForEach(rates, id: \.self) { rate in
                                Button("\(Int(rate.rounded())) Hz") {
                                    if let next = state.modes.first(where: {
                                        $0.width == mode.width && $0.height == mode.height && $0.refresh == rate && !$0.isSharp
                                    }) { model.setMode(next, of: state.id) }
                                }
                            }
                        }
                        .fixedSize()
                    }
                }
            }
            ResolutionSlider(state: state, model: model).padding(.horizontal, 12).padding(.bottom, 10)
            if !state.info.builtIn { clarity(state) }
            if model.displays.count > 1 { arrangement(state) }
            Divider()
            SettingRow("Color profile", "") {
                Menu(model.hardware.profile(of: state.id)?.deletingPathExtension().lastPathComponent ?? "Default") {
                    Button("Default") { model.setProfile(nil, of: state.id) }
                    ForEach(model.hardware.profiles(), id: \.self) { profile in
                        Button(profile.name) { model.setProfile(profile.url, of: state.id) }
                    }
                }
                .fixedSize()
            }
            if model.hardware.canRotate(state.id) {
                Divider()
                SettingRow("Rotation", "") {
                    Menu("\(state.info.rotation)°") {
                        ForEach([0, 90, 180, 270], id: \.self) { degrees in
                            Button("\(degrees)°") { model.rotate(state.id, to: degrees) }
                        }
                    }
                    .fixedSize()
                }
            }
            if let input = state.controls[.input] {
                Divider()
                SettingRow("Input", "Switching away takes this Mac off the screen; it comes back in 15 s unless kept") {
                    Menu(DisplayRules.inputs.first { $0.value == input.current }?.name ?? "Input \(input.current)") {
                        ForEach(DisplayRules.inputs, id: \.value) { choice in
                            Button(choice.name) { model.switchInput(choice.value, of: state.id) }
                        }
                    }
                    .fixedSize()
                }
            }
        }
    }

    @ViewBuilder
    private func clarity(_ state: DisplayState) -> some View {
        Divider()
        SettingRow("Clearer text", "Heavier dark text and no dithering, at once. Compare, and reset if you prefer it as it was.") {
            HStack {
                Button("Reset") { model.resetText(of: state.id) }
                Button("Apply") { model.improveText(of: state.id) }.buttonStyle(.borderedProminent).tint(Theme.accent)
            }
            // The long description would otherwise squeeze the buttons to one letter.
            .fixedSize()
        }
        Divider()
        SettingRow("Text contrast", "Darkens or lightens the midtones, pictures included") { EmptyView() }
        ContrastSlider(state: state, model: model, value: model.textContrast(state.id)).padding(.horizontal, 12).padding(.bottom, 10)
        Divider()
        SettingRow("GPU dithering", "The graphics chip flickers pixels to fake extra shades. Off can look steadier.") {
            SwitchControl("GPU dithering", isOn: Binding(get: { model.dithering }, set: { model.setDithering($0) }))
        }
        Divider()
        SettingRow("Also worth trying", "A smaller size on the slider makes text bigger and clearer. Check the sharpness setting in your monitor's own menu.") {
            EmptyView()
        }
    }

    @ViewBuilder
    private func arrangement(_ state: DisplayState) -> some View {
        Divider()
        SettingRow("Mirror", "Show another screen's picture here") {
            Menu(model.displays.first { $0.id == state.info.mirrors }?.name ?? "Off") {
                Button("Off") { model.mirror(state.id, onto: nil) }
                ForEach(model.displays.filter { $0.id != state.id }) { other in
                    Button(other.name) { model.mirror(state.id, onto: other.id) }
                }
            }
            .fixedSize()
        }
        if !state.info.isMain {
            Divider()
            SettingRow("Position", "Beside the main display") {
                Menu("Move") {
                    ForEach(DisplayRules.Side.allCases) { side in Button(side.label) { model.place(state.id, side) } }
                }
                .fixedSize()
            }
        }
    }
}
