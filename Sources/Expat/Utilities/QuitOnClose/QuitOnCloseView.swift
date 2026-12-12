import SwiftUI

struct QuitOnCloseView: View {
    @ObservedObject var settings = QuitSettings.shared
    @EnvironmentObject var toast: Toast

    var body: some View {
        VStack(spacing: 12) {
            Card {
                SettingRow("Which apps quit", settings.config.mode == .chosen
                           ? "Only the apps in the list below" : "Every app except those in the list below") {
                    Picker("Which apps quit", selection: $settings.config.mode) {
                        ForEach(QuitRules.Mode.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow("Wait before quitting", "Time to open another window") {
                    Picker("Wait before quitting", selection: $settings.config.delay) {
                        ForEach(QuitSettings.delays, id: \.self) { Text($0 < 1 ? "0.5 s" : "\(Int($0)) s").tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
            }
            if settings.config.mode == .chosen {
                ExcludedApps(ids: $settings.config.chosen, detail: "These quit with their last window",
                             title: "Apps that quit", prompt: "Add")
            } else {
                ExcludedApps(ids: $settings.config.exceptions, detail: "These stay open with no window",
                             title: "Apps that stay open", prompt: "Add")
            }
            Text("Minimized windows, windows on other desktops and apps hidden with Command H keep an app running. Apps can still ask about unsaved work. Finder never quits.")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onChange(of: settings.config.mode) { toast.show($0 == .chosen ? "Only chosen apps quit" : "All apps quit except chosen ones") }
        .onChange(of: settings.config.delay) { _ in toast.show("Delay saved") }
        .onChange(of: settings.config.apps) { _ in toast.show("Apps saved") }
    }
}
