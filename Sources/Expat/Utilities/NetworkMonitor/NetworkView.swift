import SwiftUI

struct NetworkView: View {
    @ObservedObject var settings = NetworkSettings.shared
    /// Not observed: the figures change every tick, and the page, with all its controls, must not be redone each
    /// time. The parts that show them (the graphs, the interface list, the preview) watch the model themselves.
    let model = NetworkModel.shared
    @EnvironmentObject var toast: Toast

    var body: some View {
        VStack(spacing: 12) {
            NetworkHistoryView(model: model, settings: settings)
            SpeedTestSettings(settings: settings, model: model)
            Card {
                SettingRow("Units", "Bytes, as file sizes; bits, as internet plans") {
                    Picker("Units", selection: $settings.config.bits) {
                        Text("MB/s").tag(false)
                        Text("Mb/s").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow("Refresh every", "Faster uses a little more power") {
                    Picker("Refresh every", selection: $settings.config.interval) {
                        ForEach(NetworkSettings.intervals, id: \.self) { Text("\(Int($0)) s").tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow("Interface", "All counts Wi-Fi and Ethernet once; pick a VPN tunnel to see only that") {
                    InterfaceChoice(settings: settings, model: model)
                }
                Divider()
                SettingRow("Smooth the figures", "Steadier numbers that follow a change a moment later") {
                    SwitchControl("Smooth the figures", isOn: $settings.config.smooth)
                }
                Divider()
                SettingRow("Record graphs while closed", "Otherwise they start when you open the panel") {
                    SwitchControl("Record graphs while closed", isOn: $settings.config.keepHistory)
                }
            }
            Card {
                SettingRow("Show in the menu bar", "A separate item with your traffic. A full menu bar can hide it.") {
                    SwitchControl("Show in the menu bar", isOn: $settings.config.barShown)
                }
                Divider()
                NetworkPreview(settings: settings, model: model)
                Divider()
                picker("Shows", $settings.config.bar.show, NetworkBarStyle.Show.allCases) { $0.label }
                Divider()
                picker("Style", $settings.config.bar.layout, NetworkBarStyle.Layout.allCases) { $0.label }
                Divider()
                picker("Icons", $settings.config.bar.icons, NetworkBarStyle.Icons.allCases) { $0.label }
                Divider()
                ReadoutFontRows(font: $settings.config.bar.font)
                Divider()
                SettingRow("Color", "Off follows the menu bar, black or white") {
                    SwitchControl("Color", isOn: $settings.config.bar.colored)
                }
                if settings.config.bar.colored {
                    Divider()
                    picker("Download color", $settings.config.bar.downColor, ReadoutDrawing.Tint.allCases) { $0.label }
                    Divider()
                    picker("Upload color", $settings.config.bar.upColor, ReadoutDrawing.Tint.allCases) { $0.label }
                }
                Divider()
                ReadoutBackgroundRows(background: $settings.config.bar.background)
                Divider()
                SettingRow("Compact", "Smaller text, narrower item") {
                    SwitchControl("Compact", isOn: $settings.config.bar.compact)
                }
            }
        }
        .onScreen { model.watch($0) }
        .onChange(of: settings.config) { _ in toast.show("Network settings saved") }
    }

    private func picker<T: Hashable & Identifiable>(_ title: String, _ value: Binding<T>, _ all: [T],
                                                    label: @escaping (T) -> String) -> some View {
        SettingRow(title, "") {
            Picker(title, selection: value) {
                ForEach(all) { Text(label($0)).tag($0) }
            }
            .labelsHidden().controlSize(.small).fixedSize()
        }
    }
}

/// The interface list. It changes when a network comes or goes, not with the figures.
private struct InterfaceChoice: View {
    @ObservedObject var settings: NetworkSettings
    @ObservedObject var model: NetworkModel

    var body: some View {
        Picker("Interface", selection: $settings.config.interface) {
            Text("All").tag("")
            ForEach(model.interfaces, id: \.self) { name in
                Text(model.interfaceLabels[name].map { "\(name) (\($0))" } ?? name).tag(name)
            }
            if !settings.config.interface.isEmpty && !model.interfaces.contains(settings.config.interface) {
                Text("\(settings.config.interface) (away)").tag(settings.config.interface)
            }
        }
        .labelsHidden().controlSize(.small).fixedSize()
    }
}

/// The item as it will look, on a strip like the menu bar. The only part of the page that follows the figures.
private struct NetworkPreview: View {
    @ObservedObject var settings: NetworkSettings
    @ObservedObject var model: NetworkModel

    var body: some View {
        let image = NetworkBarImage.make(settings.config.bar,
                                         down: NetworkRules.rate(model.down, bits: settings.config.bits),
                                         up: NetworkRules.rate(model.up, bits: settings.config.bits),
                                         downHistory: model.downHistory, upHistory: model.upHistory)
        HStack {
            Spacer()
            Image(nsImage: image).renderingMode(image.isTemplate ? .template : .original)
                .padding(.horizontal, 10).padding(.vertical, 3)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
            Spacer()
        }
        .padding(.vertical, 10)
        .accessibilityLabel("Preview of the menu bar item")
    }
}
