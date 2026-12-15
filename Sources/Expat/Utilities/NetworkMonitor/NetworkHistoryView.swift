import SwiftUI
import UniformTypeIdentifiers

/// Daily, monthly and yearly data use, with filters. Read from the ledger, which is only touched while this shows.
struct NetworkHistoryView: View {
    @ObservedObject var model: NetworkModel
    @ObservedObject var settings: NetworkSettings
    @EnvironmentObject var toast: Toast

    @State private var range = NetworkUsage.Range.days
    @State private var anchor = Date()
    @State private var direction = NetworkUsage.Direction.both
    @State private var interface = ""
    @State private var hovered: String?
    @State private var clearing = false

    private let down = Color(nsColor: .systemBlue), up = Color(nsColor: .systemOrange)

    var body: some View {
        _ = model.usageRevision
        let ledger = model.usage.ledger
        let chosen = interface.isEmpty ? nil : interface
        let buckets = NetworkUsage.series(ledger, range: range, anchor: anchor, interface: chosen)
        let shown = buckets.map { bar($0) }
        return Card {
            header(ledger)
            Divider()
            controls(ledger)
            VStack(spacing: 6) {
                readout(buckets)
                BarChart(bars: shown, colors: colors, labelEvery: range == .days ? 5 : 1, hovered: $hovered)
                    .frame(height: 130)
            }
            .padding(.horizontal, 12).padding(.bottom, 10)
            Divider()
            stats(buckets, ledger)
            Divider()
            footer(ledger)
        }
        .confirmationDialog("Clear all saved data usage?", isPresented: $clearing) {
            Button("Clear history", role: .destructive) {
                model.usage.clear()
                model.refreshUsage()
                toast.show("History cleared")
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Totals for every day and month are removed. Counting starts again from now.")
        }
    }

    private var colors: [Color] {
        switch direction {
        case .both: return [down, up]
        case .down: return [down]
        case .up: return [up]
        }
    }

    private func bar(_ bucket: NetworkUsage.Bucket) -> BarChart.Bar {
        let parts: [Double]
        switch direction {
        case .both: parts = [Double(bucket.amount.down), Double(bucket.amount.up)]
        case .down: parts = [Double(bucket.amount.down)]
        case .up: parts = [Double(bucket.amount.up)]
        }
        return .init(id: bucket.id, label: bucket.label, parts: parts)
    }

    private func header(_ ledger: NetworkUsage.Ledger) -> some View {
        let now = Date()
        let today = NetworkUsage.amount(onDay: now, in: ledger), month = NetworkUsage.amount(inMonth: now, in: ledger)
        return HStack(spacing: 0) {
            figure("Today", today)
            Divider().frame(height: 34)
            figure("This month", month)
        }
        .padding(.vertical, 10)
    }

    private func figure(_ title: String, _ amount: NetworkUsage.Amount) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(NetworkRules.amount(amount.total)).font(.title3.weight(.semibold)).monospacedDigit()
            HStack(spacing: 8) {
                Label(NetworkRules.amount(amount.down), systemImage: "arrow.down").foregroundStyle(down)
                Label(NetworkRules.amount(amount.up), systemImage: "arrow.up").foregroundStyle(up)
            }
            .font(.caption2).labelStyle(.titleAndIcon).monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func controls(_ ledger: NetworkUsage.Ledger) -> some View {
        VStack(spacing: 8) {
            HStack {
                Picker("Range", selection: $range) {
                    ForEach(NetworkUsage.Range.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                Spacer()
                Picker("Direction", selection: $direction) {
                    ForEach(NetworkUsage.Direction.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
            }
            HStack(spacing: 6) {
                stepper("chevron.left", "Earlier", -1)
                Text(NetworkUsage.title(anchor, range: range)).font(.callout.weight(.medium)).frame(minWidth: 110)
                stepper("chevron.right", "Later", 1)
                Button("Today") { anchor = Date() }.controlSize(.small)
                Spacer()
                let names = NetworkUsage.interfaces(ledger)
                if names.count > 1 {
                    Picker("Interface", selection: $interface) {
                        Text("All interfaces").tag("")
                        ForEach(names, id: \.self) { Text(label($0)).tag($0) }
                    }
                    .labelsHidden().controlSize(.small).fixedSize()
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }

    private func label(_ name: String) -> String {
        model.interfaceLabels[name].map { "\($0) (\(name))" } ?? name
    }

    private func stepper(_ symbol: String, _ title: String, _ by: Int) -> some View {
        Button { anchor = NetworkUsage.step(anchor, range: range, by: by) } label: {
            Image(systemName: symbol).frame(width: 18, height: 18)
        }
        .buttonStyle(.bordered).controlSize(.small).help(title).accessibilityLabel(title)
    }

    /// What the hovered bar holds, or a hint.
    private func readout(_ buckets: [NetworkUsage.Bucket]) -> some View {
        HStack {
            if let hovered, let bucket = buckets.first(where: { $0.id == hovered }) {
                Text(describe(bucket)).font(.caption.weight(.medium))
                Spacer()
                Text("\(NetworkRules.amount(bucket.amount.down)) down · \(NetworkRules.amount(bucket.amount.up)) up")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            } else {
                Text("Point at a bar for its figures").font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
        }
        .frame(height: 16)
    }

    private func describe(_ bucket: NetworkUsage.Bucket) -> String {
        let style: Date.FormatStyle = range == .days ? .dateTime.weekday(.abbreviated).day().month(.abbreviated)
            : range == .months ? .dateTime.month(.wide).year() : .dateTime.year()
        return bucket.start.formatted(style)
    }

    private func stats(_ buckets: [NetworkUsage.Bucket], _ ledger: NetworkUsage.Ledger) -> some View {
        let total = buckets.reduce(NetworkUsage.Amount()) { $0 + $1.amount }
        let value = { (b: NetworkUsage.Bucket) in b.value(direction) }
        // Only periods that have begun count toward the average.
        let begun = buckets.filter { $0.start <= Date() }
        let average = begun.isEmpty ? 0 : begun.map(value).reduce(0, +) / UInt64(begun.count)
        let busiest = buckets.max { value($0) < value($1) }
        let unit = range == .days ? "day" : range == .months ? "month" : "year"
        return HStack {
            stat("Total", NetworkRules.amount(direction == .down ? total.down : direction == .up ? total.up : total.total))
            stat("Average a \(unit)", NetworkRules.amount(average))
            stat("Busiest", busiest.map { value($0) > 0 ? "\(short($0)) · \(NetworkRules.amount(value($0)))" : "None" } ?? "None")
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }

    private func short(_ bucket: NetworkUsage.Bucket) -> String {
        bucket.start.formatted(range == .days ? .dateTime.day().month(.abbreviated)
                               : range == .months ? .dateTime.month(.abbreviated) : .dateTime.year())
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func footer(_ ledger: NetworkUsage.Ledger) -> some View {
        VStack(spacing: 0) {
            SettingRow("Count data usage", settings.countUsage
                       ? (ledger.since.flatMap { NetworkUsage.date(fromKey: $0) }
                          .map { "Counted since \($0.formatted(date: .abbreviated, time: .omitted)), while Expat was running" }
                          ?? "Nothing counted yet")
                       : "Off: nothing is counted or saved") {
                SwitchControl("Count data usage", isOn: $settings.countUsage)
            }
            if let problem = model.usage.problem {
                Text(problem).font(.caption).foregroundStyle(.orange).padding(.horizontal, 12).padding(.bottom, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Button("Export as CSV…") { export(ledger) }.disabled(ledger.days.isEmpty && ledger.months.isEmpty)
                Spacer()
                Button("Clear history…") { clearing = true }.disabled(ledger.days.isEmpty && ledger.months.isEmpty)
            }
            .controlSize(.small)
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
    }

    private func export(_ ledger: NetworkUsage.Ledger) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "Expat network usage.csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try NetworkUsage.csv(ledger).write(to: url, atomically: true, encoding: .utf8)
            toast.show("Exported")
        } catch {
            toast.show("Could not save the file")
        }
    }
}

/// The speed test rows of the settings page.
struct SpeedTestSettings: View {
    @ObservedObject var settings: NetworkSettings
    @ObservedObject var model: NetworkModel

    var body: some View {
        Card {
            SettingRow("Speed test", "Starts from the panel. It moves data only when you press Start.") {
                Picker("Test", selection: $settings.speed.engine) {
                    ForEach(SpeedConfig.Engine.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
            }
            Divider()
            SettingRow("Longest each way", "A direction stops at this time, or earlier at the data limit") {
                Picker("Time", selection: $settings.speed.seconds) {
                    ForEach(SpeedConfig.times, id: \.self) { Text("\($0) s").tag($0) }
                }
                .labelsHidden().controlSize(.small).fixedSize()
            }
            if settings.speed.engine == .cloudflare {
                Divider()
                SettingRow("Data", settings.speed.automatic
                           ? "Starts small and grows to what your connection can use, up to the limit"
                           : "Moves exactly the limit each way, if time allows") {
                    Picker("Data", selection: $settings.speed.automatic) {
                        Text("Automatic").tag(true)
                        Text("Fixed").tag(false)
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow(settings.speed.automatic ? "Data limit" : "Data size", "Up to 1000 MB each way") {
                    Picker("Data limit", selection: $settings.speed.megabytes) {
                        ForEach(SpeedConfig.sizes, id: \.self) { Text("\($0) MB").tag($0) }
                    }
                    .labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow("Connections", "More at once can fill a fast line") {
                    Picker("Connections", selection: $settings.speed.streams) {
                        ForEach(SpeedConfig.streamCounts, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                Text("Uses Cloudflare's public test servers (speed.cloudflare.com). Up to \(settings.speed.worstCase) MB can be used by one test.")
                    .font(.caption).foregroundStyle(settings.speed.worstCase > 250 ? Color.orange : Color.secondary)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Divider()
                Text("Apple's networkQuality tool, against Apple's servers. It chooses its own amount of data.")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !model.runs.isEmpty {
                Divider()
                SettingRow("Earlier tests", "\(model.runs.count) kept") { Button("Clear") { model.clearRuns() }.controlSize(.small) }
                ForEach(Array(model.runs.enumerated()), id: \.offset) { _, run in
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(run.date.formatted(date: .abbreviated, time: .shortened)).font(.callout)
                            Text(run.server.isEmpty ? run.engine : run.server).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text("\(NetworkRules.linkSpeed(run.down)) down · \(NetworkRules.linkSpeed(run.up)) up · \(Int(run.latency.rounded())) ms")
                            .font(.caption).monospacedDigit()
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                }
            }
        }
    }
}
