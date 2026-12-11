import SwiftUI
import UniformTypeIdentifiers

struct DockClickView: View {
    @ObservedObject var settings = DockClickSettings.shared
    @EnvironmentObject var toast: Toast

    var body: some View {
        VStack(spacing: 12) {
            Card { illustration.frame(maxWidth: .infinity).padding(16) }
            Card {
                SettingRow("What to minimize", "Click again to bring it back") {
                    Picker("What to minimize", selection: $settings.mode) {
                        ForEach(DockClickSettings.Mode.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow("Excluded apps", settings.excluded.isEmpty ? "None" : "The Dock treats these as usual") {
                    Button("Add app", action: addApp)
                }
                ForEach(settings.excluded, id: \.self) { id in
                    Divider()
                    HStack {
                        Text(name(of: id))
                        Spacer()
                        Button {
                            settings.excluded.removeAll { $0 == id }
                        } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(name(of: id))")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
            }
        }
        .onChange(of: settings.mode) { toast.show("Dock click minimizes \($0 == .all ? "all windows" : "the front window")") }
        .onChange(of: settings.excluded) { _ in toast.show("Excluded apps saved") }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = "Exclude"
        guard panel.runModal() == .OK else { return }
        let new = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }.filter { !settings.excluded.contains($0) }
        settings.excluded += new
    }

    private func name(of id: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            .map { $0.deletingPathExtension().lastPathComponent } ?? id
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
