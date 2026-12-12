import SwiftUI

/// A round color, which copies itself when clicked.
private struct Swatch: View {
    let hex: String
    var size: CGFloat = 18

    var body: some View {
        if let rgb = ColorRules.parse(hex) {
            Button { ColorPickerModel.shared.copy(rgb) } label: {
                Circle().fill(Color(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue))
                    .frame(width: size, height: size)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.25)))
            }
            .buttonStyle(.plain)
            .help("Copy \(hex)")
            .accessibilityLabel("Copy color \(hex)")
        }
    }
}

/// Recent colors under the switches in the panel.
struct ColorPanelRow: View {
    @ObservedObject var settings = ColorSettings.shared
    @ObservedObject var model = ColorPickerModel.shared

    var body: some View {
        if !settings.history.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(settings.history.prefix(10), id: \.self) { Swatch(hex: $0) }
                    Spacer(minLength: 0)
                }
                if let copied = model.copied {
                    Label("Copied \(copied)", systemImage: "checkmark").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .panelSurface()
        }
    }
}

struct ColorPickerView: View {
    @ObservedObject var settings = ColorSettings.shared
    @ObservedObject var model = ColorPickerModel.shared
    @EnvironmentObject var toast: Toast

    var body: some View {
        VStack(spacing: 12) {
            Card {
                SettingRow("Pick a color", "Click anywhere on screen. Escape cancels.") {
                    Button("Pick…") { model.pick() }.buttonStyle(.borderedProminent).tint(Theme.accent)
                }
                Divider()
                SettingRow("Copy as", ColorRules.text(.init(red: 0.184, green: 0.498, blue: 0.933), settings.format,
                                                      uppercase: settings.uppercase)) {
                    Picker("Copy as", selection: $settings.format) {
                        ForEach(ColorRules.Format.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow("Capital letters in HEX", "") {
                    SwitchControl("Capital letters in HEX", isOn: $settings.uppercase)
                }
            }
            Card {
                SettingRow("Recent colors", settings.history.isEmpty ? "None yet" : "Click a format to copy it again") {
                    if !settings.history.isEmpty { Button("Clear") { settings.history = [] } }
                }
                ForEach(settings.history, id: \.self) { hex in
                    Divider()
                    row(hex)
                }
            }
        }
        .onChange(of: settings.format) { toast.show("Colors are copied as \($0.label)") }
        .onChange(of: model.copied) { if let text = $0 { toast.show("Copied \(text)") } }
    }

    private func row(_ hex: String) -> some View {
        HStack(spacing: 8) {
            Swatch(hex: hex, size: 24)
            Text(hex).monospaced()
            Spacer()
            if let rgb = ColorRules.parse(hex) {
                ForEach(ColorRules.Format.allCases) { format in
                    Button(format.label) { model.copy(rgb, as: format) }.controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}
