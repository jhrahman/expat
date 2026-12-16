import SwiftUI

struct GeneralView: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var permission = AccessibilityPermission.shared
    @EnvironmentObject var toast: Toast
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var loginNeedsApproval = LoginItem.status == .requiresApproval
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PageTitle("General", "Startup, visibility and permissions")
            Card {
                SettingRow("Appearance", "Follow macOS, or always light or dark") {
                    Picker("Appearance", selection: $settings.appearance) {
                        ForEach(AppSettings.Appearance.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow("Launch at Login", "Start Expat when you log in") {
                    SwitchControl("Launch at Login", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                }
                Divider()
                SettingRow("Start hidden at login", "Don't open this window") {
                    SwitchControl("Start hidden at login", isOn: $settings.startHiddenAtLogin).disabled(!launchAtLogin)
                }
                Divider()
                SettingRow("Show Dock icon", "Show Expat in the Dock") {
                    SwitchControl("Show Dock icon", isOn: $settings.showDockIcon)
                }
                Divider()
                SettingRow("Show menu bar icon", settings.showMenuBarIcon ? "Quick switches for each feature"
                                                                          : "Open Expat from Applications to get back here") {
                    SwitchControl("Show menu bar icon", isOn: $settings.showMenuBarIcon)
                }
                if loginNeedsApproval {
                    Divider()
                    SettingRow("Login item needs approval", "Approve it in Login Items to finish") {
                        Button("Open Login Items") { LoginItem.openSystemSettings() }
                    }
                }
            }
            if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
            Card { AccessibilityRow() }
            Card("Settings", footer: "Moving to a new Mac? Export here, then import on the other one. The file holds your choices, not what Expat has seen, and not Accessibility access.") {
                SettingRow("Export settings", "Save your choices to a file") {
                    Button("Export…") { SettingsTransfer.export { toast.show($0) } }
                }
                Divider()
                SettingRow("Import settings", "Replace your choices with a file's. Expat restarts") {
                    Button("Import…") { SettingsTransfer.importFile() }
                }
            }
            UpdatesCard()
        }
        .onChange(of: settings.appearance) { toast.show("Appearance: \($0.label)") }
        .onChange(of: settings.startHiddenAtLogin) { toast.show($0 ? "Will start hidden at login" : "Window will open at login") }
        .onChange(of: settings.showDockIcon) { toast.show($0 ? "Dock icon shown" : "Dock icon hidden") }
        .onChange(of: settings.showMenuBarIcon) { toast.show($0 ? "Menu bar icon shown" : "Menu bar icon hidden") }
        .onAppear { refreshLogin(); permission.refresh() }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            try LoginItem.set(on); loginError = nil
            toast.show(on ? "Launch at Login enabled" : "Launch at Login disabled")
        } catch { loginError = error.localizedDescription }
        refreshLogin()
    }

    private func refreshLogin() {
        launchAtLogin = LoginItem.isEnabled
        loginNeedsApproval = LoginItem.status == .requiresApproval
    }
}
