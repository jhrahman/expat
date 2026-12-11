import SwiftUI

struct DockClickView: View {
    @ObservedObject var settings = DockClickSettings.shared
    @EnvironmentObject var toast: Toast

    var body: some View {
        VStack(spacing: 12) {
            Card { illustration.frame(maxWidth: .infinity).padding(16) }
            Card {
                SettingRow("A click minimizes", settings.scope.detail) {
                    Picker("A click minimizes", selection: $settings.scope) {
                        ForEach(DockClickSettings.Scope.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow("What to minimize", "Click again to bring it back") {
                    Picker("What to minimize", selection: $settings.mode) {
                        ForEach(DockClickSettings.Mode.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
            }
            ExcludedApps(ids: $settings.excluded, detail: "The Dock treats these as usual")
        }
        .onChange(of: settings.mode) { toast.show("Dock click minimizes \($0 == .all ? "all windows" : "the front window")") }
        .onChange(of: settings.scope) { toast.show($0 == .dockDisplay ? "Dock clicks leave other screens alone" : "Dock clicks cover every screen") }
        .onChange(of: settings.excluded) { _ in toast.show("Excluded apps saved") }
    }

    private var illustration: some View {
        VStack(spacing: 2) {
            RoundedRectangle(cornerRadius: 5).fill(Theme.accent.opacity(0.18))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.accent, lineWidth: 1.5))
                .frame(width: 62, height: 32)
            Image(systemName: "arrow.down").foregroundStyle(Theme.accent)
            HStack(spacing: 20) {
                ForEach(0..<3, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 4).fill(i == 1 ? Theme.accent : Color.secondary).frame(width: 18, height: 18)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.secondary, lineWidth: 1.5))
        }
        .accessibilityHidden(true)
    }
}
