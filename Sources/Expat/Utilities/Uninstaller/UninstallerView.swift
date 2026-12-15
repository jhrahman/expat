import SwiftUI
import UniformTypeIdentifiers

struct UninstallerView: View {
    @ObservedObject var model = UninstallerModel.shared
    @State private var search = ""
    @State private var confirming = false
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 12) {
            if let message = model.message {
                Label(message, systemImage: "info.circle").font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if model.step == .review || model.step == .removing || isDone { backBar }
            switch model.step {
            case .choose: chooser
            case .scanning: progress("Looking for \(model.app?.name ?? "the app")'s files…")
            case .review: review
            case .removing: progress("Moving to the Trash…")
            case .done(let moved, let failed): done(moved, failed)
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.step)
        .onAppear { model.loadApps() }
    }

    private var isDone: Bool { if case .done = model.step { return true } else { return false } }

    /// The way back to the list, as at the top of a page in System Settings.
    private var backBar: some View {
        HStack {
            Button { model.back() } label: {
                Label("All apps", systemImage: "chevron.left").font(.callout.weight(.medium))
            }
            .buttonStyle(.plain).foregroundStyle(Theme.accent)
            .keyboardShortcut("[", modifiers: .command)
            .disabled(model.step == .removing)
            .help("Back to the list of apps")
            .accessibilityLabel("Back to the list of apps")
            Spacer()
        }
    }

    private func progress(_ text: String) -> some View {
        Card {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(text)
                Spacer()
            }
            .padding(16)
        }
    }

    private var chooser: some View {
        VStack(spacing: 12) {
            VStack(spacing: 6) {
                Image(systemName: "arrow.down.app").font(.system(size: 28)).foregroundStyle(Theme.accent)
                Text("Drop an app here, or pick one below").font(.callout)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .background(RoundedRectangle(cornerRadius: 10).fill(targeted ? Theme.accent.opacity(0.15) : .clear))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(targeted ? Theme.accent : Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6])))
            .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
                _ = providers.first?.loadObject(ofClass: URL.self) { url, _ in
                    if let url { DispatchQueue.main.async { model.choose(url) } }
                }
                return !providers.isEmpty
            }

            TextField("Search apps", text: $search).textFieldStyle(.roundedBorder)
            Card {
                let shown = model.apps.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
                LazyVStack(spacing: 0) {
                    ForEach(shown) { app in
                        Button { model.choose(app.url) } label: {
                            HStack(spacing: 8) {
                                Image(nsImage: AppIconImage.of(app.url.path)).resizable().frame(width: 24, height: 24)
                                Text(app.name)
                                // Two copies of an app look the same without their folders.
                                if model.apps.filter({ $0.name == app.name }).count > 1 {
                                    Text((app.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if shown.isEmpty { Text("No apps found").foregroundStyle(.secondary).padding(12) }
                }
            }
        }
    }

    private var review: some View {
        VStack(spacing: 12) {
            if let app = model.app {
                Card {
                    HStack(spacing: 10) {
                        Image(nsImage: AppIconImage.of(app.url.path)).resizable().frame(width: 32, height: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(app.name)
                            Text("\(app.bundleID)\(model.isRunning ? " · open now, will be quit first" : "")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                }
            }
            Card {
                SettingRow("Files", model.otherCopy ? "Another copy of this app is installed and uses the same files, so only this copy goes"
                           : model.leftovers.isEmpty ? "No other files were found"
                           : "Ticked items are certainly the app's. Read the others before ticking them.") { EmptyView() }
                ForEach(model.leftovers) { item in
                    Divider()
                    row(item)
                }
            }
            ForEach(model.notes, id: \.self) { note in
                Label(note, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Text("The app and \(model.chosen.count) item\(model.chosen.count == 1 ? "" : "s"), "
                     + ByteCountFormatter.string(fromByteCount: model.chosenSize, countStyle: .file) + " besides the app")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Move to Trash") { confirming = true }.buttonStyle(.borderedProminent).tint(.red)
            }
        }
        .confirmationDialog("Move \(model.app?.name ?? "the app") and the ticked files to the Trash?", isPresented: $confirming) {
            Button("Move to Trash", role: .destructive) { model.remove() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can put them back from the Trash until you empty it.")
        }
    }

    private func row(_ item: Leftover) -> some View {
        HStack(spacing: 8) {
            Toggle(item.url.lastPathComponent, isOn: Binding(
                get: { model.chosen.contains(item.id) },
                set: { if $0 { model.chosen.insert(item.id) } else { model.chosen.remove(item.id) } }))
                .labelsHidden()
            VStack(alignment: .leading, spacing: 1) {
                Text(item.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Text("\(item.confidence.label) · \(item.kind) · \(item.reason)" + (item.needsAdmin ? " · asks for a password" : ""))
                    .font(.caption).foregroundStyle(item.confidence == .certain && !item.needsAdmin ? Color.secondary : Color.orange)
                    .lineLimit(2)
            }
            Spacer()
            Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)).font(.caption).monospacedDigit()
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless)
                .help("Show in Finder")
                .accessibilityLabel("Show \(item.url.lastPathComponent) in Finder")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func done(_ moved: Int, _ failed: [URL]) -> some View {
        VStack(spacing: 12) {
            Card {
                SettingRow(moved == 0 ? "Nothing was moved" : "Moved \(moved) item\(moved == 1 ? "" : "s") to the Trash",
                           failed.isEmpty ? "Empty the Trash to free the space" : "macOS did not allow the items below") {
                    Button("Done") { model.back() }
                }
                ForEach(failed, id: \.self) { url in
                    Divider()
                    SettingRow(url.lastPathComponent, url.deletingLastPathComponent().path) {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    }
                }
            }
            if !failed.isEmpty {
                Text("Remove these in Finder, or allow Expat under Privacy & Security, App Management, and try again.")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
