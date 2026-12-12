import SwiftUI

struct CleanerView: View {
    @ObservedObject var model = CleanerModel.shared
    @ObservedObject var settings = CleanerSettings.shared
    @EnvironmentObject var toast: Toast
    @State private var confirming = false
    @State private var open: Set<CleanerRules.Category> = []

    var body: some View {
        VStack(spacing: 12) {
            scanCard
            if model.step == .review { results }
            options
        }
        .onChange(of: settings.config) { _ in toast.show("Cleaner settings saved") }
    }

    private var scanCard: some View {
        Card {
            switch model.step {
            case .idle:
                SettingRow("Look for things to clear", settings.lastResult ?? "Nothing is removed until you say so") {
                    Button("Scan") { model.scan() }.buttonStyle(.borderedProminent).tint(Theme.accent)
                        .disabled(settings.config.categories.isEmpty)
                }
            case .scanning, .cleaning:
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(model.step == .scanning ? "Looking…" : "Cleaning…")
                    Spacer()
                }
                .padding(16)
            case .review:
                SettingRow(model.found.isEmpty ? "Nothing to clear" : "\(size(model.chosenSize)) selected",
                           settings.config.permanently ? "Caches and logs are deleted, leftovers go to the Trash"
                                                       : "Everything goes to the Trash. Empty it to free the space.") {
                    Button("Cancel") { model.reset() }
                    Button(settings.config.permanently ? "Delete" : "Move to Trash") { confirming = true }
                        .buttonStyle(.borderedProminent).tint(.red).disabled(model.chosen.isEmpty)
                }
            case .done(let outcome):
                SettingRow("Cleared \(size(outcome.freed))",
                           outcome.busy > 0 ? "\(outcome.count) items. \(outcome.busy) came into use and were left."
                           : outcome.failed > 0 ? "\(outcome.failed) items are protected, and were left" : "\(outcome.count) items") {
                    Button("Done") { model.reset() }
                }
            }
        }
        .confirmationDialog(settings.config.permanently ? "Delete \(size(model.chosenSize))?"
                                                        : "Move \(size(model.chosenSize)) to the Trash?", isPresented: $confirming) {
            Button(settings.config.permanently ? "Delete" : "Move to Trash", role: .destructive) { model.clean() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var results: some View {
        VStack(spacing: 12) {
            Text("Ticked items are rebuilt by their apps. The rest are worth a look first. Anything a running program is using is not listed: quit an app to clear its cache.")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            categories
        }
    }

    private var categories: some View {
        ForEach(CleanerRules.Category.allCases) { category in
            let items = model.found.filter { $0.category == category }
            if !items.isEmpty { card(category, items) }
        }
    }

    private func card(_ category: CleanerRules.Category, _ items: [Junk]) -> some View {
        let ids = Set(items.map(\.id))
        let total = items.reduce(0) { $0 + $1.size }
        let shown = open.contains(category)
        return Card {
            HStack(spacing: 8) {
                Toggle(category.label, isOn: Binding(
                    get: { ids.isSubset(of: model.chosen) },
                    set: { if $0 { model.chosen.formUnion(ids) } else { model.chosen.subtract(ids) } }))
                    .labelsHidden()
                VStack(alignment: .leading, spacing: 1) {
                    Text(category.label)
                    Text(category.detail).font(.caption).foregroundStyle(category.isRoutine ? Color.secondary : Color.orange)
                }
                Spacer()
                Text(size(total)).monospacedDigit()
                Button {
                    if shown { open.remove(category) } else { open.insert(category) }
                } label: { Image(systemName: shown ? "chevron.up" : "chevron.down") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("\(shown ? "Hide" : "Show") \(category.label)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            if shown {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        Divider()
                        row(item)
                    }
                }
            }
        }
    }

    private func row(_ item: Junk) -> some View {
        HStack(spacing: 8) {
            Toggle(item.url.lastPathComponent, isOn: Binding(
                get: { model.chosen.contains(item.id) },
                set: { if $0 { model.chosen.insert(item.id) } else { model.chosen.remove(item.id) } }))
                .labelsHidden()
            VStack(alignment: .leading, spacing: 1) {
                Text(item.url.lastPathComponent).font(.callout).lineLimit(1).truncationMode(.middle)
                Text((item.safety == .review ? "Check first · " : "")
                     + (item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                    .font(.caption2).foregroundStyle(item.safety == .review ? .orange : .secondary).lineLimit(1)
            }
            Spacer()
            Text(size(item.size)).font(.caption).monospacedDigit()
            Button { model.exclude(item) } label: { Image(systemName: "eye.slash") }
                .buttonStyle(.borderless)
                .help("Never offer this")
                .accessibilityLabel("Never offer \(item.url.lastPathComponent)")
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless)
                .accessibilityLabel("Show \(item.url.lastPathComponent) in Finder")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
    }

    private var options: some View {
        Card {
            SettingRow("What to look for", "") { EmptyView() }
            ForEach(CleanerRules.Category.allCases) { category in
                Divider()
                SettingRow(category.label, "") {
                    SwitchControl(category.label, isOn: Binding(
                        get: { settings.config.categories.contains(category) },
                        set: { if $0 { settings.config.categories.insert(category) } else { settings.config.categories.remove(category) } }))
                }
            }
            Divider()
            SettingRow("Keep what was used recently", "Caches and logs changed within this time stay") {
                Picker("Keep what was used recently", selection: $settings.config.days) {
                    Text("Nothing").tag(0)
                    Text("1 day").tag(1)
                    Text("1 week").tag(7)
                    Text("1 month").tag(30)
                }
                .labelsHidden().controlSize(.small).fixedSize()
            }
            Divider()
            SettingRow("Delete caches and logs for good", "Off moves them to the Trash, so you can look first") {
                SwitchControl("Delete caches and logs for good", isOn: $settings.config.permanently)
            }
            Divider()
            SettingRow("Clean on a schedule", "Caches, logs and developer files, while Expat is running. Never leftovers.") {
                Picker("Clean on a schedule", selection: $settings.config.schedule) {
                    ForEach(CleanerRules.Schedule.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().controlSize(.small).fixedSize()
            }
            kept
        }
    }

    private var kept: some View {
        Group {
            if !settings.config.excluded.isEmpty {
                Divider()
                SettingRow("Never offered", "\(settings.config.excluded.count) items you hid") {
                    Button("Offer them again") { settings.config.excluded = [] }
                }
            }
        }
    }

    private func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}
