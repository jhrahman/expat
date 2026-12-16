import SwiftUI

struct SystemView: View {
    @ObservedObject var settings = SystemSettings.shared
    /// Not observed: the figures change every tick and the page must not be redone each time. The preview watches.
    let model = SystemModel.shared
    @EnvironmentObject var toast: Toast

    var body: some View {
        VStack(spacing: 12) {
            Card {
                SettingRow("Temperature", "") {
                    Picker("Temperature", selection: $settings.config.fahrenheit) {
                        Text("°C").tag(false)
                        Text("°F").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow("Refresh every", "Faster uses a little more power") {
                    Picker("Refresh every", selection: $settings.config.interval) {
                        ForEach(SystemSettings.intervals, id: \.self) { Text("\(Int($0)) s").tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow("Record graphs while closed", "Otherwise they start when you open the panel") {
                    SwitchControl("Record graphs while closed", isOn: $settings.config.keepHistory)
                }
            }
            Card {
                SettingRow("Show in the menu bar", "A separate item with your figures. A full menu bar can hide it.") {
                    SwitchControl("Show in the menu bar", isOn: $settings.config.barShown)
                }
                Divider()
                SystemPreview(settings: settings, model: model)
                Divider()
                picker("Style", $settings.config.bar.layout, SystemBarStyle.Layout.allCases) { $0.label }
                Divider()
                picker("Marks", $settings.config.bar.marks, SystemBarStyle.Marks.allCases) { $0.label }
                    .disabled(settings.config.bar.layout == .labelValue)
                Divider()
                ReadoutFontRows(font: $settings.config.bar.font)
                Divider()
                SettingRow("Color by load", "Off follows the menu bar, black or white") {
                    SwitchControl("Color by load", isOn: $settings.config.bar.colored)
                }
                Divider()
                SettingRow("Compact", "Smaller text, narrower item") {
                    SwitchControl("Compact", isOn: $settings.config.bar.compact)
                }
                Divider()
                SettingRow("Figures", "Tick what to show and set the order") { EmptyView() }
                ForEach(orderedMetrics) { metric in metricRow(metric) }
            }
            Card {
                SettingRow("Cards in the panel", "") { EmptyView() }
                ForEach(SystemCard.allCases) { card in
                    Divider()
                    SettingRow(card.label, "") {
                        SwitchControl(card.label, isOn: Binding(
                            get: { settings.config.cards.contains(card) },
                            set: { if $0 { settings.config.cards.insert(card) } else { settings.config.cards.remove(card) } }))
                    }
                }
            }
        }
        .onScreen { model.watch($0) }
        .onChange(of: settings.config) { _ in toast.show("System settings saved") }
    }

    /// The chosen figures in their order, then the rest.
    private var orderedMetrics: [SystemRules.Metric] {
        settings.config.bar.metrics + SystemRules.Metric.allCases.filter { !settings.config.bar.metrics.contains($0) }
    }

    private func metricRow(_ metric: SystemRules.Metric) -> some View {
        let index = settings.config.bar.metrics.firstIndex(of: metric)
        return HStack {
            Toggle(metric.label, isOn: Binding(
                get: { index != nil },
                set: { on in
                    if on { settings.config.bar.metrics.append(metric) } else { settings.config.bar.metrics.removeAll { $0 == metric } }
                }))
            Spacer()
            move(metric, "chevron.up", "Move \(metric.label) left", index.map { $0 - 1 })
            move(metric, "chevron.down", "Move \(metric.label) right", index.map { $0 + 1 })
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }

    private func move(_ metric: SystemRules.Metric, _ symbol: String, _ label: String, _ target: Int?) -> some View {
        let count = settings.config.bar.metrics.count
        return Button {
            guard let target, let from = settings.config.bar.metrics.firstIndex(of: metric) else { return }
            settings.config.bar.metrics.swapAt(from, target)
        } label: { Image(systemName: symbol) }
            .buttonStyle(.borderless)
            .disabled(target.map { $0 < 0 || $0 >= count } ?? true)
            .accessibilityLabel(label)
    }

    private func picker<T: Hashable & Identifiable>(_ title: String, _ value: Binding<T>, _ all: [T],
                                                    label: @escaping (T) -> String) -> some View {
        SettingRow(title, "") {
            Picker(title, selection: value) {
                ForEach(all) { Text(label($0)).tag($0) }
            }
            .labelsHidden().controlSize(.small).fixedSize()
        }
    }
}

/// The item as it will look, on a strip like the menu bar. The only part of the page that follows the figures.
private struct SystemPreview: View {
    @ObservedObject var settings: SystemSettings
    @ObservedObject var model: SystemModel

    var body: some View {
        let image = SystemBarImage.make(settings.config.bar, readings: settings.config.bar.metrics.map {
            .init(metric: $0, text: model.now.text($0, fahrenheit: settings.config.fahrenheit), fraction: model.now.fraction($0),
                  history: model.history[$0] ?? [])
        })
        HStack {
            Spacer()
            Image(nsImage: image).renderingMode(image.isTemplate ? .template : .original)
                .padding(.horizontal, 10).padding(.vertical, 3)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
            Spacer()
        }
        .padding(.vertical, 10)
        .accessibilityLabel("Preview of the menu bar item")
    }
}
