import SwiftUI

struct WindowSnapView: View {
    @ObservedObject var settings = WindowSnapSettings.shared
    @EnvironmentObject var toast: Toast
    @State private var nativeTiling = Self.nativeTilingIsOn()

    var body: some View {
        VStack(spacing: 12) {
            Card { illustration.frame(maxWidth: .infinity).padding(16) }
            Card {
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
                if nativeTiling {
                    Divider()
                    SettingRow("macOS menu bar tiling is on", "Turn it off so the two don't both act") {
                        Button("Desktop & Dock") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension")!)
                        }
                    }
                }
            }
        }
        .onChange(of: settings.dwell) { toast.show("Preview delay set to \($0.label)") }
        .onChange(of: settings.showPreview) { toast.show($0 ? "Preview shown" : "Preview hidden") }
        .onChange(of: settings.restoreSize) { toast.show($0 ? "Previous size will be restored" : "Windows keep the filled size") }
        // Coming back from System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            nativeTiling = Self.nativeTilingIsOn()
        }
    }

    /// "Drag windows to menu bar to fill screen" (macOS 15 and later, on unless switched off).
    private static func nativeTilingIsOn() -> Bool {
        guard #available(macOS 15, *) else { return false }
        return UserDefaults(suiteName: "com.apple.WindowManager")?.object(forKey: "EnableTopTilingByEdgeDrag") as? Bool ?? true
    }

    private var illustration: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 8).stroke(Color.secondary, lineWidth: 1.5)
            RoundedRectangle(cornerRadius: 6).fill(Theme.accent.opacity(0.15))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.accent, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])))
                .padding(6)
            RoundedRectangle(cornerRadius: 4).fill(Theme.accent).frame(width: 60, height: 36).padding(.top, 10)
            Image(systemName: "cursorarrow").font(.system(size: 22)).offset(x: 6, y: 8)
        }
        .frame(width: 140, height: 76)
        .accessibilityHidden(true)
    }
}
