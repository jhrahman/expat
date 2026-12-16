import SwiftUI

struct WindowSnapView: View {
    @ObservedObject var settings = WindowSnapSettings.shared
    @EnvironmentObject var toast: Toast
    @State private var nativeTiling = Self.nativeTilingIsOn()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card { SnapMap(settings: settings).padding(14) }

            Card("Dragging", footer: "Drag a window by its title bar to the top of a display to fill it. With sides and corners on, the left and right edges give halves and the corners give quarters.") {
                SettingRow("Sides and corners", "Halves from the side edges, quarters from the corners") {
                    SwitchControl("Sides and corners", isOn: $settings.edges)
                }
                Divider()
                SettingRow("Delay before preview", "Prevents accidental snaps") {
                    Picker("Delay before preview", selection: $settings.dwell) {
                        ForEach(WindowSnapSettings.Dwell.allCases) {
                            Text($0 == .instant ? "Instant" : $0 == .ms500 ? "500 ms" : "\($0.rawValue)").tag($0)
                        }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow("Show preview overlay", "Outline where the window will land") {
                    SwitchControl("Show preview overlay", isOn: $settings.showPreview)
                }
                Divider()
                SettingRow("Restore size when dragged away", "Return to the previous size") {
                    SwitchControl("Restore size when dragged away", isOn: $settings.restoreSize)
                }
            }

            Card("Keyboard", footer: "Press a half again to carry the window to the next display. Add ⇧ to move a window to the next display and keep its layout. Down on the bottom row minimizes.") {
                SettingRow("Arrow shortcuts", "Snap the focused window from the keyboard") {
                    SwitchControl("Arrow shortcuts", isOn: $settings.shortcuts)
                }
                Divider()
                SettingRow("Shortcut keys", "Held together with the arrows") {
                    Picker("Shortcut keys", selection: $settings.modifiers) {
                        ForEach(WindowSnapSettings.Modifiers.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                if settings.shortcutsTaken {
                    Divider()
                    SettingRow("Some shortcuts are taken", "Another app already uses these keys. Try other shortcut keys") {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }
                Divider()
                shortcutRow("Halves", "Left and right", [("←", "Left"), ("→", "Right")])
                Divider()
                shortcutRow("Fill and restore", "Up fills, down gives the old size back", [("↑", "Up"), ("↓", "Down")])
            }

            Card("Green button") {
                SettingRow("Green button fills the screen", "Instead of full screen. Hold ⌥ for macOS full screen") {
                    SwitchControl("Green button fills the screen", isOn: $settings.greenButton)
                }
            }

            if nativeTiling {
                Card {
                    SettingRow("macOS menu bar tiling is on", "Turn it off so the two don't both act") {
                        Button("Desktop & Dock") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension")!)
                        }
                    }
                }
            }
        }
        .onChange(of: settings.edges) { toast.show($0 ? "Sides and corners on" : "Only the top edge snaps") }
        .onChange(of: settings.dwell) { toast.show("Preview delay set to \($0.label)") }
        .onChange(of: settings.showPreview) { toast.show($0 ? "Preview shown" : "Preview hidden") }
        .onChange(of: settings.restoreSize) { toast.show($0 ? "Previous size will be restored" : "Windows keep the filled size") }
        .onChange(of: settings.shortcuts) { toast.show($0 ? "Arrow shortcuts on" : "Arrow shortcuts off") }
        .onChange(of: settings.modifiers) { toast.show("Shortcut keys: \($0.label)") }
        .onChange(of: settings.greenButton) { toast.show($0 ? "Green button fills the screen" : "Green button is macOS's own") }
        // Coming back from System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            nativeTiling = Self.nativeTilingIsOn()
        }
    }

    private func shortcutRow(_ title: String, _ detail: String, _ keys: [(String, String)]) -> some View {
        SettingRow(title, detail) {
            ForEach(keys, id: \.0) { key in
                HStack(spacing: 3) {
                    KeyCap(text: settings.modifiers.label)
                    KeyCap(text: key.0)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(settings.modifiers.label) \(key.1) arrow")
            }
        }
    }

    /// macOS's own tiling: "Drag windows to menu bar to fill screen" (macOS 15 and later, on unless switched
    /// off), and dragging to the left, right and corners. Either one acts on the same drags.
    private static func nativeTilingIsOn() -> Bool {
        guard #available(macOS 15, *) else { return false }
        let tiling = UserDefaults(suiteName: "com.apple.WindowManager")
        return ["EnableTopTilingByEdgeDrag", "EnableTilingByEdgeDrag"].contains { tiling?.object(forKey: $0) as? Bool ?? true }
    }
}
