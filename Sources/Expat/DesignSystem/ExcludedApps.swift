import SwiftUI
import UniformTypeIdentifiers

/// A card listing apps a utility treats differently (by default: leaves alone), with buttons to add and remove them.
struct ExcludedApps: View {
    /// Bundle IDs.
    @Binding var ids: [String]
    /// Shown while the list is not empty.
    let detail: String
    var title = "Excluded apps"
    var prompt = "Exclude"

    var body: some View {
        Card {
            SettingRow(title, ids.isEmpty ? "None" : detail) {
                Button("Add app", action: addApp)
            }
            ForEach(ids, id: \.self) { id in
                Divider()
                HStack {
                    Text(name(of: id))
                    Spacer()
                    Button {
                        ids.removeAll { $0 == id }
                    } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove \(name(of: id))")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = prompt
        guard panel.runModal() == .OK else { return }
        let new = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }.filter { !ids.contains($0) }
        ids += new
    }

    private func name(of id: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            .map { $0.deletingPathExtension().lastPathComponent } ?? id
    }
}
