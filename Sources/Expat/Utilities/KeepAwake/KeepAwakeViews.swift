import SwiftUI

/// Under the switches in the panel while Keep Awake is on: what it is doing, and a quick change of time.
struct KeepAwakePanelRow: View {
    @ObservedObject var model = KeepAwake.shared
    @ObservedObject var settings = KeepAwakeSettings.shared

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: model.awake ? "cup.and.saucer.fill" : "pause.circle")
                .foregroundStyle(model.awake ? Theme.accent : Color.secondary)
            Text(model.status).font(.callout).lineLimit(2)
            Spacer()
            Menu {
                Button("Until switched off") { settings.config.choices.mode = .untilOff }
                ForEach(KeepAwakeSettings.durations, id: \.self) { minutes in
                    Button("For \(KeepAwakeRules.duration(Double(minutes * 60)))") {
                        settings.config.minutes = minutes
                        settings.config.choices.mode = .timer
                        settings.until = nil
                        model.evaluate()
                    }
                }
            } label: {
                Image(systemName: "clock")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel("Change how long")
        }
        .panelSurface(highlighted: model.awake)
    }
}

struct KeepAwakeView: View {
    @ObservedObject var settings = KeepAwakeSettings.shared
    @ObservedObject var model = KeepAwake.shared
    @ObservedObject var power = KeepAwakeSettings.shared.power
    @EnvironmentObject var toast: Toast
    @State private var stuck = false

    var body: some View {
        VStack(spacing: 12) {
            Card {
                SettingRow(power.isOn ? model.status : "Off", power.isOn ? "" : "Switch Keep Awake on to start") {
                    Image(systemName: model.awake ? "cup.and.saucer.fill" : "moon.zzz")
                        .foregroundStyle(model.awake ? Theme.accent : Color.secondary)
                }
                Divider()
                SettingRow("Keep awake", modeDetail) {
                    Picker("Keep awake", selection: $settings.config.choices.mode) {
                        ForEach(KeepAwakeRules.Mode.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                if settings.config.choices.mode == .timer {
                    Divider()
                    SettingRow("How long", "Keep Awake switches off when the time is up") {
                        Picker("How long", selection: $settings.config.minutes) {
                            ForEach(KeepAwakeSettings.durations, id: \.self) {
                                Text(KeepAwakeRules.duration(Double($0 * 60))).tag($0)
                            }
                        }
                        .labelsHidden().controlSize(.small).fixedSize()
                    }
                }
                if settings.config.choices.mode == .conditions {
                    Divider()
                    SettingRow("While plugged in", "") {
                        SwitchControl("While plugged in", isOn: $settings.config.choices.onPower)
                    }
                    Divider()
                    SettingRow("While an external display is connected", "") {
                        SwitchControl("While an external display is connected", isOn: $settings.config.choices.externalDisplay)
                    }
                }
            }
            if settings.config.choices.mode == .conditions {
                ExcludedApps(ids: $settings.config.apps, detail: "Awake while any of these is open",
                             title: "While these apps are open", prompt: "Add")
            }
            Card {
                SettingRow("Keep the screen on too", "Off lets the screen sleep while the Mac keeps working") {
                    SwitchControl("Keep the screen on too", isOn: $settings.config.keepDisplay)
                }
                Divider()
                SettingRow("Also with the lid closed", "Asks for an administrator password each time. A closed Mac can get hot: keep it in the open.") {
                    SwitchControl("Also with the lid closed", isOn: $settings.config.lidClosed)
                }
                Divider()
                SettingRow("Pause on low battery", "Let the Mac sleep at 20% on battery power") {
                    SwitchControl("Pause on low battery", isOn: $settings.config.choices.stopOnLowBattery)
                }
                if let problem = model.lidProblem {
                    Divider()
                    SettingRow("Lid closed is not available", problem) { EmptyView() }
                }
                if stuck && !model.lid.engaged {
                    Divider()
                    SettingRow("Sleep is switched off on this Mac", "Left over from an earlier session, or set by another tool") {
                        Button("Allow sleep again") { model.lid.restore { if $0 { stuck = false } } }
                    }
                }
            }
        }
        .onAppear { stuck = model.lid.sleepDisabled() }
        .onChange(of: settings.config) { _ in toast.show("Keep Awake settings saved") }
    }

    private var modeDetail: String {
        switch settings.config.choices.mode {
        case .untilOff: return "Until you switch it off"
        case .timer: return "For the time below"
        case .conditions: return "Only while something below is happening"
        }
    }
}
