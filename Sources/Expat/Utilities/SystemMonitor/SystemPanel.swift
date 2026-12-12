import SwiftUI

/// The System tab of the menu bar panel.
struct SystemPanel: View {
    @ObservedObject var model = SystemModel.shared
    @ObservedObject var settings = SystemSettings.shared

    private var now: SystemSnapshot { model.now }
    private var cards: Set<SystemCard> { settings.config.cards }
    private var fahrenheit: Bool { settings.config.fahrenheit }

    var body: some View {
        VStack(spacing: 8) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                if cards.contains(.cpu) {
                    gauge("Processor", .cpu) {
                        cores
                        Text("User \(SystemRules.percent(now.user)) · System \(SystemRules.percent(now.system))")
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        ForEach(now.chip?.clusters ?? [], id: \.name) { cluster in
                            Text("\(cluster.name) \(SystemRules.percent(cluster.active))"
                                 + (cluster.ghz.map { String(format: " · %.1f GHz", $0) } ?? ""))
                                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        if let load = now.load.first {
                            Text(String(format: "Load %.2f", load)).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                if cards.contains(.gpu) { gauge("Graphics", .gpu) { EmptyView() } }
                if cards.contains(.memory) {
                    gauge("Memory", .memory) {
                        Text("\(size(now.memoryUsed)) of \(size(now.memoryTotal)) · \(pressure)")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        ForEach([("App", now.uses.app), ("Wired", now.uses.wired), ("Compressed", now.uses.compressed),
                                 ("Cached", now.uses.cached), ("Swap", now.uses.swap)], id: \.0) { name, bytes in
                            HStack {
                                Text(name)
                                Spacer()
                                Text(size(bytes)).monospacedDigit()
                            }
                            .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                if cards.contains(.power) {
                    gauge("Power", .power) {
                        Text(now.battery.map { $0.charging ? "Charging" : $0.plugged ? "Plugged in" : "On battery" } ?? "Plugged in")
                            .font(.caption).foregroundStyle(.secondary)
                        if let chip = now.chip {
                            ForEach([("Processor", chip.cpuWatts), ("Graphics", chip.gpuWatts), ("Neural engine", chip.neuralWatts),
                                     ("Memory", chip.memoryWatts)], id: \.0) { name, watts in
                                if let watts {
                                    HStack {
                                        Text(name)
                                        Spacer()
                                        Text(String(format: "%.2f W", watts)).monospacedDigit()
                                    }
                                    .font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            if cards.contains(.temperature) { temperatures }
            if cards.contains(.battery) { battery }
            if cards.contains(.apps) { apps }
            if cards.isEmpty {
                Text("All cards are switched off in the System settings.").font(.callout).foregroundStyle(.secondary).panelSurface()
            }
        }
        .onScreen { model.watch($0) }
    }

    private func gauge<Extra: View>(_ title: String, _ metric: SystemRules.Metric, @ViewBuilder extra: () -> Extra) -> some View {
        let fraction = now.fraction(metric)
        let tint = Color(nsColor: SystemBarImage.color(fraction ?? 0, of: metric))
        return VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: metric.symbol).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(fraction == nil ? "Not available" : now.text(metric, fahrenheit: fahrenheit))
                .font(fraction == nil ? .callout : .title3.weight(.semibold)).monospacedDigit()
            Sparkline(values: model.history[metric] ?? [], capacity: SystemModel.capacity, ceiling: 1, color: tint).frame(height: 30)
            extra()
        }
        .frame(maxWidth: .infinity, minHeight: 100, maxHeight: .infinity, alignment: .topLeading)
        .panelSurface()
    }

    /// One small bar for each core.
    private var cores: some View {
        HStack(spacing: 2) {
            ForEach(Array(now.cores.enumerated()), id: \.offset) { offset, load in
                GeometryReader { space in
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 1.5).fill(Color.primary.opacity(0.1))
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(now.clusterOfCore.indices.contains(offset) && now.clusterOfCore[offset] == "E" ? Color.teal : Theme.accent)
                            .frame(height: max(1, space.size.height * load))
                    }
                }
            }
        }
        .frame(height: 16)
        .accessibilityLabel("Load of each core")
    }

    private var pressure: String {
        now.pressure >= 4 ? "critical" : now.pressure >= 2 ? "under pressure" : "normal"
    }

    private func size(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .memory)
    }

    private var temperatures: some View {
        HStack {
            figure("Processor", now.temperatures.cpu)
            figure("Hottest", now.temperatures.hottest)
            figure("Graphics", now.temperatures.gpu)
            figure("Battery", now.temperatures.battery)
            VStack(spacing: 1) {
                Text(now.fans.first.map { "\(Int($0))" } ?? "None").font(.headline).monospacedDigit()
                Text(now.fans.isEmpty ? "Fan" : "Fan rpm").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
        }
        .panelSurface()
    }

    private func figure(_ title: String, _ celsius: Double?) -> some View {
        VStack(spacing: 1) {
            Text(SystemRules.temperature(celsius, fahrenheit: fahrenheit)).font(.headline).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var battery: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Battery", systemImage: "battery.100").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            if let battery = now.battery {
                HStack {
                    detail("Charge", SystemRules.percent(battery.charge))
                    detail("Health", battery.health.map { SystemRules.percent($0) } ?? "–")
                    detail("Cycles", "\(battery.cycles)")
                }
            } else {
                Text("This Mac has no battery.").font(.callout)
            }
        }
        .panelSurface()
    }

    private func detail(_ title: String, _ value: String) -> some View {
        VStack(spacing: 1) {
            Text(value).font(.headline).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var apps: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Using the most energy", systemImage: "flame").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            if model.apps.isEmpty {
                Text("Measuring…").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(model.apps) { app in
                HStack(spacing: 6) {
                    Image(nsImage: AppIconImage.of(app.path)).resizable().frame(width: 16, height: 16)
                    Text(app.name).font(.callout).lineLimit(1)
                    Spacer()
                    Text("\(Int((app.cpu * 100).rounded()))% CPU").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    Text(app.watts < 0.05 ? "<0.1 W" : SystemRules.watts(app.watts)).font(.callout).monospacedDigit().frame(width: 48, alignment: .trailing)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelSurface()
    }
}
