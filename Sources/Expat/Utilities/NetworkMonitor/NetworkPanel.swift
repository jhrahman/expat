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

    private var speed: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Speed test").font(.callout.weight(.semibold))
                Spacer()
                if model.speedTest == .running {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { model.cancelSpeedTest() }.controlSize(.small)
                } else {
                    Button("Start") { model.runSpeedTest() }.controlSize(.small)
                }
            }
            switch model.speedTest {
            case .done(let result):
                HStack {
                    figure("Down", String(format: "%.0f Mb/s", result.down / 1_000_000))
                    figure("Up", String(format: "%.0f Mb/s", result.up / 1_000_000))
                    figure("Latency", String(format: "%.0f ms", result.latency))
                }
            case .running:
                Text("Measuring with Apple's test, about 20 seconds…").font(.caption).foregroundStyle(.secondary)
            case .failed:
                Text("The test could not finish. Check the connection and try again.").font(.caption).foregroundStyle(.secondary)
            case .idle:
                Text("Uses data: it downloads and uploads as fast as it can for a few seconds.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .panelSurface()
    }

    private func figure(_ title: String, _ value: String) -> some View {
        VStack(spacing: 1) {
            Text(value).font(.headline).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
