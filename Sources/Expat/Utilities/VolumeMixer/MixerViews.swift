import SwiftUI

/// One app's volume.
private struct MixerRow: View {
    let app: MixerApp
    @ObservedObject var settings = MixerSettings.shared

    private var volume: Double { settings.volume(of: app.id) }
    private var muted: Bool { settings.muted.contains(app.id) }

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: AppIconImage.of(app.path)).resizable().frame(width: 24, height: 24)
                .opacity(muted ? 0.4 : 1)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(app.name).font(.callout).lineLimit(1)
                    if app.playing {
                        Image(systemName: "waveform").font(.caption2).foregroundStyle(Theme.accent).accessibilityLabel("Playing")
                    }
                    Spacer()
                    Text(muted ? "Muted" : "\(Int((volume * 100).rounded()))%")
                        .font(.caption).monospacedDigit().foregroundStyle(volume > 1 && !muted ? Color.orange : .secondary)
                }
                // The slider moves the way ears hear, with a catch at 100%.
                Slider(value: Binding(
                    get: { MixerRules.position(of: volume, boost: settings.boost) },
                    set: { settings.set(volume: MixerRules.volume(at: $0, boost: settings.boost), of: app.id) }), in: 0...1)
                    .controlSize(.small)
                    .tint(volume > 1 ? .orange : Theme.accent)
                    .accessibilityLabel("\(app.name) volume")
                    .accessibilityValue("\(Int((volume * 100).rounded())) percent")
            }
            PanelButton(symbol: muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                        label: "\(muted ? "Unmute" : "Mute") \(app.name)") { settings.toggleMute(app.id) }
            PanelButton(symbol: settings.loudness.contains(app.id) ? "waveform.badge.plus" : "waveform",
                        label: "\(settings.loudness.contains(app.id) ? "Turn off" : "Turn on") loudness for \(app.name)") {
                settings.toggleLoudness(app.id)
            }
            .opacity(settings.loudness.contains(app.id) ? 1 : 0.55)
            PanelButton(symbol: settings.pinned.contains(app.id) ? "star.fill" : "star",
                        label: "\(settings.pinned.contains(app.id) ? "Remove" : "Add") \(app.name) as a favorite") {
                settings.togglePin(app.id)
            }
        }
    }
}

private struct PermissionNote: View {
    @ObservedObject var model = MixerModel.shared

    var body: some View {
        if model.permission == .denied {
            VStack(alignment: .leading, spacing: 6) {
                Label("Allow Expat to record system audio", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout.weight(.medium)).foregroundStyle(.orange)
                Text("Needed to change how loud an app plays. Nothing is recorded or saved.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Open Privacy Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                }
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The Mixer tab of the menu bar panel.
struct MixerPanel: View {
    @ObservedObject var model = MixerModel.shared
    @ObservedObject var settings = MixerSettings.shared

    var body: some View {
        VStack(spacing: 8) {
            if !MixerModel.isSupported {
                Text("Per app volume needs macOS 14.2 or newer.").font(.callout).panelSurface()
            } else {
                if model.permission == .denied { PermissionNote().panelSurface() }
                VStack(spacing: 10) {
                    if model.apps.isEmpty {
                        Text("Apps appear here when they play sound.").font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(model.apps.prefix(10)) { MixerRow(app: $0) }
                }
                .frame(maxWidth: .infinity)
                .panelSurface()
                if let problem = model.problem { Text(problem).font(.caption).foregroundStyle(.orange) }
                Label(model.output, systemImage: "hifispeaker").font(.caption).foregroundStyle(.secondary)
            }
        }
        .onScreen { model.watch($0) }
    }
}

struct MixerView: View {
    @ObservedObject var model = MixerModel.shared
    @ObservedObject var settings = MixerSettings.shared
    @EnvironmentObject var toast: Toast

    var body: some View {
        VStack(spacing: 12) {
            if !MixerModel.isSupported {
                Card { SettingRow("Not available", "Per app volume needs macOS 14.2 or newer") { EmptyView() } }
            } else {
                Card {
                    SettingRow("System Audio Recording", permissionText) {
                        if model.permission != .granted {
                            Button("Open Settings") {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                            }
                        }
                    }
                    Divider()
                    SettingRow("Boost past 100%", "Up to 400%, with a limiter that keeps peaks clean") {
                        SwitchControl("Boost past 100%", isOn: $settings.boost)
                    }
                    Divider()
                    SettingRow("Reset all volumes", "Every app back to 100% and unmuted") {
                        Button("Reset") {
                            settings.volumes = [:]
                            settings.muted = []
                            settings.loudness = []
                            toast.show("Volumes reset")
                        }
                        .disabled(settings.volumes.isEmpty && settings.muted.isEmpty && settings.loudness.isEmpty)
                    }
                }
                Card {
                    SettingRow("Apps", "Output: \(model.output)") { EmptyView() }
                    ForEach(model.apps) { app in
                        Divider()
                        HStack(spacing: 6) {
                            MixerRow(app: app)
                            if let i = settings.pinned.firstIndex(of: app.id) {
                                move(app, "chevron.up", "Move \(app.name) up", from: i, to: i - 1)
                                move(app, "chevron.down", "Move \(app.name) down", from: i, to: i + 1)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                    }
                    if model.apps.isEmpty {
                        Divider()
                        Text("Apps appear here when they play sound.").foregroundStyle(.secondary).padding(12)
                    }
                }
                Text("The waveform button lifts quiet sound, such as soft voices, without making loud parts louder. Boost cannot go past what your speakers can play: turn the Mac's own volume up first.")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                if let problem = model.problem { Text(problem).font(.caption).foregroundStyle(.orange) }
            }
        }
        .onScreen { model.watch($0) }
        .onChange(of: settings.boost) { toast.show($0 ? "Boost allowed up to 400%" : "Volumes stop at 100%") }
    }

    private var permissionText: String {
        switch model.permission {
        case .granted: return "Granted. Sound is passed through, never recorded."
        case .denied: return "Needed to change volumes. Switch Expat on, then reopen it."
        case .unknown: return "macOS asks the first time you change a volume"
        }
    }

    private func move(_ app: MixerApp, _ symbol: String, _ label: String, from: Int, to: Int) -> some View {
        Button {
            settings.pinned.swapAt(from, to)
        } label: { Image(systemName: symbol) }
            .buttonStyle(.borderless)
            .disabled(to < 0 || to >= settings.pinned.count)
            .accessibilityLabel(label)
    }
}
