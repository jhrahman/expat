import SwiftUI

/// The Network tab of the menu bar panel.
struct NetworkPanel: View {
    @ObservedObject var model = NetworkModel.shared
    @ObservedObject var settings = NetworkSettings.shared
    @State private var copied = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                rate("Download", "arrow.down", model.down, model.downHistory, settings.config.bar.downColor)
                rate("Upload", "arrow.up", model.up, model.upHistory, settings.config.bar.upColor)
            }
            VStack(spacing: 6) {
                HStack {
                    Text("This session").font(.callout.weight(.semibold))
                    Spacer()
                    Button("Reset") { model.resetSession() }.controlSize(.mini)
                }
                line("Downloaded", NetworkRules.amount(model.session.down))
                line("Uploaded", NetworkRules.amount(model.session.up))
                Divider()
                HStack {
                    Text(model.ip.isEmpty ? "Not connected" : "Local IP (\(model.interface))").foregroundStyle(.secondary)
                    Spacer()
                    if !model.ip.isEmpty {
                        Text(model.ip).monospacedDigit().textSelection(.enabled)
                        PanelButton(symbol: copied ? "checkmark" : "doc.on.doc", label: "Copy IP address") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(model.ip, forType: .string)
                            copied = true
                        }
                    }
                }
                .font(.callout)
            }
            .panelSurface()
            usageCard
            speed
        }
        .onScreen { model.watch($0) }
    }

    private func rate(_ title: String, _ symbol: String, _ value: Double, _ history: [Double],
                      _ tint: ReadoutDrawing.Tint) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol).font(.caption.weight(.semibold)).foregroundStyle(Color(nsColor: tint.color))
            Text(NetworkRules.rate(value, bits: settings.config.bits)).font(.title3.weight(.semibold)).monospacedDigit()
            // A floor, so that a few kilobytes do not look like a flood.
            if let peak = history.max(), !history.isEmpty {
                Text("Peak \(NetworkRules.rate(peak, bits: settings.config.bits)) · Average "
                     + NetworkRules.rate(history.reduce(0, +) / Double(history.count), bits: settings.config.bits))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            Sparkline(values: history, capacity: NetworkModel.capacity, ceiling: max(history.max() ?? 0, 100_000),
                      color: Color(nsColor: tint.color)).frame(height: 34)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelSurface()
        .accessibilityElement(children: .combine)
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.callout)
    }

    /// Today and this month, and a way to the history.
    private var usageCard: some View {
        _ = model.usageRevision
        let now = Date(), ledger = model.usage.ledger
        let today = NetworkUsage.amount(onDay: now, in: ledger), month = NetworkUsage.amount(inMonth: now, in: ledger)
        let week = NetworkUsage.series(ledger, range: .days, anchor: now)
        let recent = week.filter { $0.start <= now }.suffix(7)
        return VStack(spacing: 6) {
            HStack {
                Text("Data usage").font(.callout.weight(.semibold))
                Spacer()
                Button("Details") { SettingsRouter.shared.open("network") }.controlSize(.mini)
            }
            if settings.countUsage {
                line("Today", "\(NetworkRules.amount(today.total))  (↓ \(NetworkRules.amount(today.down)) ↑ \(NetworkRules.amount(today.up)))")
                line("This month", "\(NetworkRules.amount(month.total))  (↓ \(NetworkRules.amount(month.down)) ↑ \(NetworkRules.amount(month.up)))")
                if recent.contains(where: { $0.amount.total > 0 }) {
                    BarChart(bars: recent.map { .init(id: $0.id, label: $0.label, parts: [Double($0.amount.down), Double($0.amount.up)]) },
                             colors: [Color(nsColor: settings.config.bar.downColor.color), Color(nsColor: settings.config.bar.upColor.color)],
                             hovered: .constant(nil))
                        .frame(height: 44)
                }
            } else {
                Text("Counting is off. Switch it on in the Network settings.").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .panelSurface()
    }

    private var speed: some View {
        let config = settings.speed
        return VStack(spacing: 8) {
            HStack {
                Text("Speed test").font(.callout.weight(.semibold))
                Spacer()
                if model.speedTest == .running {
                    Button("Stop") { model.cancelSpeedTest() }.controlSize(.small)
                } else {
                    Menu {
                        Picker("Test", selection: $settings.speed.engine) {
                            ForEach(SpeedConfig.Engine.allCases) { Text($0.label).tag($0) }
                        }
                        Picker("Longest each way", selection: $settings.speed.seconds) {
                            ForEach(SpeedConfig.times, id: \.self) { Text("\($0) seconds").tag($0) }
                        }
                        if config.engine == .cloudflare {
                            Picker("Data limit", selection: $settings.speed.megabytes) {
                                ForEach(SpeedConfig.sizes, id: \.self) { Text("\($0) MB").tag($0) }
                            }
                        }
                    } label: {
                        Text(config.engine == .cloudflare ? "\(config.megabytes) MB · \(config.seconds) s" : "Apple · \(config.seconds) s")
                    }
                    .menuStyle(.borderlessButton).fixedSize().controlSize(.small)
                    Button("Start") { model.runSpeedTest() }.controlSize(.small)
                        .buttonStyle(.borderedProminent).tint(Theme.accent)
                }
            }
            switch model.speedTest {
            case .running: running
            case .done(let result): done(result)
            case .failed:
                Text(model.speedMessage ?? "The test could not finish. Check the connection and try again.")
                    .font(.caption).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
            case .idle:
                if let last = model.runs.first { done(last, old: true) }
                else {
                    Text(config.engine == .cloudflare
                         ? "Uses data: up to \(config.worstCase) MB, from Cloudflare's test servers."
                         : "Uses data: it downloads and uploads as fast as it can for a few seconds.")
                        .font(.caption).foregroundStyle(config.worstCase > 250 && config.engine == .cloudflare ? Color.orange : Color.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .panelSurface()
    }

    private var running: some View {
        let progress = model.speedProgress
        let phase = progress?.phase
        return VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(phase == .upload ? "Upload" : phase == .download ? "Download" : phase == .latency ? "Latency" : "Connecting")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if let rate = progress?.bitsPerSecond, rate > 0 {
                    Text(NetworkRules.linkSpeed(rate)).font(.title3.weight(.semibold)).monospacedDigit()
                } else if settings.speed.engine == .apple {
                    ProgressView().controlSize(.small)
                }
            }
            if settings.speed.engine == .cloudflare {
                ProgressView(value: progress?.fraction ?? 0).tint(Theme.accent)
                HStack {
                    Text(progress?.server?.label ?? "Looking for a server…").lineLimit(1)
                    Spacer()
                    if let moved = progress?.bytes, moved > 0 { Text(NetworkRules.amount(moved)).monospacedDigit() }
                }
                .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Measuring with Apple's test, up to \(settings.speed.seconds) seconds each way…")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func done(_ result: NetworkRules.SpeedResult, old: Bool = false) -> some View {
        VStack(spacing: 6) {
            HStack {
                figure("Down", NetworkRules.linkSpeed(result.down))
                figure("Up", NetworkRules.linkSpeed(result.up))
                figure("Latency", String(format: "%.0f ms", result.latency))
                if result.jitter > 0 { figure("Jitter", String(format: "%.0f ms", result.jitter)) }
            }
            if !result.server.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "server.rack").font(.caption2)
                    Text(result.server + (result.provider.isEmpty ? "" : " · your line: \(result.provider)")).lineLimit(1)
                    Spacer()
                    if old { Text(result.date.formatted(date: .omitted, time: .shortened)) }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func figure(_ title: String, _ value: String) -> some View {
        VStack(spacing: 1) {
            Text(value).font(.headline).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
