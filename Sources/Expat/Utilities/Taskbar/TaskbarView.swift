import SwiftUI

struct TaskbarView: View {
    @ObservedObject var settings = TaskbarSettings.shared
    @EnvironmentObject var toast: Toast
    @State private var screenCount = NSScreen.screens.count

    var body: some View {
        VStack(spacing: 12) {
            Card { illustration.frame(maxWidth: .infinity).padding(16) }
            if screenCount < 2 && settings.config.screens == .withoutDock {
                Card {
                    SettingRow("No bar to show yet", "Your only screen has the Dock") {
                        Button("Show on it anyway") { settings.config.screens = .every }
                    }
                }
            }
            Card {
                SettingRow("Shape", settings.config.shape == .floating ? "A rounded bar, as wide as its buttons" : "Across the whole screen") {
                    picker("Shape", $settings.config.shape, TaskbarRules.Shape.allCases) { $0.title }
                }
                Divider()
                SettingRow("Position", "Where along the bottom edge") {
                    picker("Position", $settings.config.position, TaskbarRules.Position.allCases) { $0.title }
                }
                Divider()
                SettingRow("Magnify on hover", "Icons grow under the pointer, as in the Dock") {
                    SwitchControl("Magnify on hover", isOn: $settings.config.magnify)
                }
                Divider()
                SettingRow("Background", settings.config.background == .clear ? "Only the buttons show" : "What is behind the buttons") {
                    picker("Background", $settings.config.background, TaskbarRules.Background.allCases) { $0.title }
                }
                if settings.config.background == .color {
                    Divider()
                    SettingRow("Bar color", "Pick one, or any color you like") {
                        ForEach(Self.swatches, id: \.hex) { swatch in
                            Button {
                                settings.config.color = swatch.hex
                            } label: {
                                Circle().fill(Self.color(swatch.hex)).frame(width: 18, height: 18)
                                    .overlay(Circle().stroke(settings.config.color == swatch.hex ? Theme.accent : Color.secondary.opacity(0.4),
                                                             lineWidth: settings.config.color == swatch.hex ? 3 : 1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(swatch.name) bar")
                        }
                        ColorPicker("Custom bar color", selection: Binding(get: { Self.color(settings.config.color) },
                                                                           set: { settings.config.color = Self.hex($0) }))
                            .labelsHidden()
                    }
                }
            }
            Card {
                SettingRow("Show on", "Which screens get a bar") {
                    Picker("Show on", selection: $settings.config.screens) {
                        ForEach(TaskbarRules.Screens.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow("Buttons show", "Hover a button for the full name") {
                    Picker("Buttons show", selection: $settings.config.style) {
                        ForEach(TaskbarRules.Style.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow("Hide automatically", "Appears when the pointer reaches the bottom edge") {
                    SwitchControl("Hide automatically", isOn: $settings.config.autoHide)
                }
                Divider()
                SettingRow("Keep windows above the bar",
                           settings.config.autoHide ? "Not needed while the bar hides itself" : "Shortens windows that reach under it") {
                    SwitchControl("Keep windows above the bar", isOn: $settings.config.moveWindows)
                        .disabled(settings.config.autoHide)
                }
            }
            ExcludedApps(ids: $settings.config.excluded, detail: "Their windows are left off the bar")
        }
        .onChange(of: settings.config) { _ in toast.show("Taskbar updated") }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screenCount = NSScreen.screens.count
        }
    }

    private func picker<Value: Hashable & Identifiable>(_ title: String, _ selection: Binding<Value>, _ values: [Value],
                                                        label: @escaping (Value) -> String) -> some View {
        Picker(title, selection: selection) {
            ForEach(values) { Text(label($0)).tag($0) }
        }
        .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
    }

    private static let swatches = [(name: "Graphite", hex: "#2B2E32"), (name: "Black", hex: "#000000"),
                                   (name: "Blue", hex: "#1E3A6E"), (name: "Light", hex: "#E9EBEF")]

    private static func color(_ hex: String) -> Color {
        guard let c = TaskbarRules.components(hex: hex) else { return .gray }
        return Color(.sRGB, red: c.red, green: c.green, blue: c.blue, opacity: c.alpha)
    }

    private static func hex(_ color: Color) -> String {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return "#2B2E32" }
        let byte = { (v: CGFloat) in Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent), byte(c.alphaComponent))
    }

    private var illustration: some View {
        HStack(alignment: .bottom, spacing: 14) {
            screen(bar: true)
            screen(bar: false)
        }
        .accessibilityHidden(true)
    }

    private func screen(bar: Bool) -> some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 7).stroke(Color.secondary, lineWidth: 1.5)
            HStack(spacing: 3) {
                if bar {
                    ForEach(0..<3, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 3).fill(i == 0 ? Theme.accent : Color.secondary.opacity(0.6)).frame(width: 28, height: 10)
                    }
                    Spacer(minLength: 0)
                } else {
                    ForEach(0..<4, id: \.self) { _ in RoundedRectangle(cornerRadius: 2).fill(Color.secondary).frame(width: 9, height: 9) }
                }
            }
            .padding(5)
        }
        .frame(width: 112, height: 70)
    }
}
