import SwiftUI

extension Updater {
    /// Only an installed copy replaces itself; a build folder or a disk image is left alone.
    static var canReplaceItself: Bool {
        let path = Bundle.main.bundlePath
        return ["/Applications", NSHomeDirectory() + "/Applications"].contains { path.hasPrefix($0 + "/") }
    }

    func installAndRelaunch() {
        let installer = UpdateInstaller(app: Bundle.main.bundleURL, bundleID: Bundle.main.bundleIdentifier ?? "",
                                        version: version, requirement: UpdateInstaller.ownRequirement())
        install(installer) {
            // Opens the new copy once this one has gone.
            let relaunch = Process()
            relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
            relaunch.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$2\"",
                                  "sh", String(ProcessInfo.processInfo.processIdentifier), installer.app.path]
            try? relaunch.run()
            NSApp.terminate(nil)
        }
    }
}

/// The version and update rows on the General page.
struct UpdatesCard: View {
    @ObservedObject var updater = Updater.shared
    @EnvironmentObject var toast: Toast

    var body: some View {
        Card {
            SettingRow("Version \(updater.version)", status) {
                if updater.state == .checking || updater.state == .installing {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Check now") { updater.check() }
                }
            }
            Divider()
            SettingRow("Check for updates daily", "Asks GitHub for the latest version. Nothing about you is sent.") {
                SwitchControl("Check for updates daily", isOn: $updater.automatic)
            }
            if let release = updater.release {
                Divider()
                SettingRow("Version \(release.version) is available", "Expat restarts after updating") {
                    if Updater.canReplaceItself {
                        Button("Update now") { updater.installAndRelaunch() }.buttonStyle(.borderedProminent).tint(Theme.accent)
                            .disabled(updater.state == .installing)
                    }
                    Button("Release page") { NSWorkspace.shared.open(release.page) }
                }
                if !release.notes.isEmpty {
                    ScrollView {
                        Text(release.notes).font(.caption).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 110)
                    .padding([.horizontal, .bottom], 12)
                }
            }
        }
        .onChange(of: updater.automatic) { toast.show($0 ? "Daily update check on" : "Daily update check off") }
    }

    private var status: String {
        switch updater.state {
        case .idle: return "Updates are only installed when you say so"
        case .checking: return "Looking for a newer version…"
        case .upToDate: return "This is the latest version"
        case .installing: return "Downloading and checking the new version…"
        case .available: return "A newer version is out"
        case .failed(let message, _): return message
        }
    }
}

/// Shown in the panel while there is something newer.
struct UpdateBanner: View {
    @ObservedObject var updater = Updater.shared

    var body: some View {
        if let release = updater.release {
            Button { SettingsRouter.shared.open(SettingsRouter.general) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.accent)
                    Text("Version \(release.version) is available").font(.callout.weight(.medium))
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }
                .panelSurface(highlighted: true)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}
