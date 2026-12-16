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

/// The bar and the words under it while an update downloads and installs. Shared by the General page, the
/// panel's banner and the notice.
struct UpdateProgress: View {
    let state: Updater.State
    var cancel: (() -> Void)?

    private var fraction: Double? {
        if case .downloading(let received, let total) = state, total > 0 {
            return min(1, max(0, Double(received) / Double(total)))
        }
        return nil
    }

    private var text: String {
        switch state {
        case .downloading(let received, let total): return "Downloading " + UpdateRules.progressText(received: received, total: total)
        case .verifying: return "Checking the download…"
        case .installing: return "Installing…"
        case .relaunching: return "Restarting Expat…"
        default: return ""
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Group {
                if let fraction { ProgressView(value: fraction) } else { ProgressView() }
            }
            .progressViewStyle(.linear).tint(Theme.accent)
            HStack {
                Text(text).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if let cancel, case .downloading = state {
                    Button("Cancel", action: cancel).buttonStyle(.link).font(.caption)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityValue(fraction.map { "\(Int($0 * 100)) percent" } ?? "")
    }
}

/// The version and update rows on the General page.
struct UpdatesCard: View {
    @ObservedObject var updater = Updater.shared
    @EnvironmentObject var toast: Toast

    var body: some View {
        Card {
            SettingRow("Version \(updater.version)", status) {
                if updater.state == .checking {
                    ProgressView().controlSize(.small)
                } else if !updater.isBusy {
                    Button("Check now") { updater.check() }
                }
            }
            Divider()
            SettingRow("Check for updates automatically", "Looks twice a day and tells you here. Nothing about you is sent.") {
                SwitchControl("Check for updates automatically", isOn: $updater.automatic)
            }
            if let release = updater.release {
                Divider()
                SettingRow("Version \(release.version) is available", "Expat restarts after updating") {
                    if Updater.canReplaceItself && !updater.isBusy {
                        Button(failed ? "Try again" : "Update now") { updater.installAndRelaunch() }
                            .buttonStyle(.borderedProminent).tint(Theme.accent)
                    }
                    Button("Release page") { NSWorkspace.shared.open(release.page) }
                }
                if updater.isBusy {
                    UpdateProgress(state: updater.state) { updater.cancelDownload() }
                        .padding([.horizontal, .bottom], 12)
                }
                if !updater.isBusy {
                    Divider()
                    SettingRow("Skip this version", updater.skipped == release.version
                               ? "No pop-up for \(release.version). It is still here whenever you want it."
                               : "Stop the pop-up for \(release.version). A newer one will still tell you.") {
                        Button(updater.skipped == release.version ? "Skipped" : "Skip") { updater.skip() }
                            .disabled(updater.skipped == release.version)
                    }
                }
                if !release.notes.isEmpty && !updater.isBusy {
                    ScrollView {
                        Text(release.notes).font(.caption).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 110)
                    .padding([.horizontal, .bottom], 12)
                }
            }
        }
        .id(SettingsRouter.updatesAnchor)
        .onChange(of: updater.automatic) { toast.show($0 ? "Automatic update checks on" : "Automatic update checks off") }
    }

    private var failed: Bool {
        if case .failed = updater.state { return true }
        return false
    }

    private var status: String {
        switch updater.state {
        case .idle: return "Updates are only installed when you say so"
        case .checking: return "Looking for a newer version…"
        case .upToDate: return "This is the latest version"
        case .downloading, .verifying, .installing, .relaunching: return "Updating to \(updater.release?.version ?? "the new version")"
        case .available: return "A newer version is out"
        case .failed(let message, _): return message
        }
    }
}

/// Shown in the panel while there is something newer, or while it is being installed.
struct UpdateBanner: View {
    @ObservedObject var updater = Updater.shared

    var body: some View {
        if let release = updater.release {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Button { SettingsRouter.shared.openUpdates() } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 0) {
                                Text("Version \(release.version) is available").font(.callout.weight(.medium))
                                if case .failed(let message, _) = updater.state {
                                    Text(message).font(.caption).foregroundStyle(.red).lineLimit(2)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the update details")
                    if Updater.canReplaceItself && !updater.isBusy {
                        Button("Update") { updater.installAndRelaunch() }
                            .buttonStyle(.borderedProminent).tint(Theme.accent).controlSize(.small)
                    }
                }
                if updater.isBusy { UpdateProgress(state: updater.state) { updater.cancelDownload() } }
            }
            .panelSurface(highlighted: true)
        }
    }
}

/// The app version as a small capsule. It turns blue when there is an update, shows the percentage while one
/// installs, and a click goes to the updates card (checking first if nothing is known).
struct VersionBadge: View {
    @ObservedObject var updater = Updater.shared
    @State private var hovering = false

    private var percent: Int? {
        if case .downloading(let received, let total) = updater.state { return UpdateRules.percent(received: received, total: total) }
        return nil
    }

    private var label: String {
        if let percent { return "\(percent)%" }
        switch updater.state {
        case .verifying: return "Checking"
        case .installing: return "Installing"
        case .relaunching: return "Restarting"
        default: break
        }
        if let release = updater.release { return "Update \(release.version)" }
        return "v\(updater.version)"
    }

    private var highlighted: Bool { updater.release != nil || updater.isBusy }

    private var help: String {
        if updater.isBusy { return "Updating Expat" }
        if let release = updater.release { return "Expat \(release.version) is available. Click for details" }
        return "Expat \(updater.version). Click to check for updates"
    }

    var body: some View {
        Button {
            if updater.release == nil && !updater.isBusy { updater.check() }
            SettingsRouter.shared.openUpdates()
        } label: {
            HStack(spacing: 4) {
                if highlighted { Circle().fill(Theme.accent).frame(width: 6, height: 6) }
                Text(label).monospacedDigit()
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(highlighted ? Theme.accent : Color.secondary)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Capsule().fill(highlighted ? Theme.accent.opacity(hovering ? 0.26 : 0.16)
                                                   : Color.primary.opacity(hovering ? 0.14 : 0.07)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}
