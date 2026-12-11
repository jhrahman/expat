import SwiftUI

struct ScrollingView: View {
    @ObservedObject var settings = ScrollSettings.shared
    @EnvironmentObject var toast: Toast
    @State private var rivals = Self.runningRivals()

    private let appsChanged = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)
        .merge(with: NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification))

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !rivals.isEmpty {
                Card {
                    SettingRow("\(rivals.joined(separator: " and ")) is also changing scrolling",
                               "Quit it, so the two don't fight over your wheel") {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }
            }

            heading("Direction")
            Card {
                toggle("Reverse mouse wheel", "Opposite of your Mac's scroll direction", \.reverseVertical)
                Divider()
                toggle("Reverse horizontal wheel", "Tilt wheels and side wheels", \.reverseHorizontal)
                Divider()
                toggle("Reverse trackpad", "Also applies to Magic Mouse", \.reverseTrackpad)
            }

            heading("Smooth scrolling")
            Card {
                toggle("Smooth scrolling", "Each wheel notch glides. Trackpads are already smooth", \.smooth)
                VStack(spacing: 0) {
                    Divider()
                    slider("Step", "Shortest move for one notch", \.step, ScrollSettings.stepRange, increment: 1)
                    Divider()
                    slider("Speed", "How far a notch carries", \.speed, ScrollSettings.speedRange, increment: 0.1)
                    Divider()
                    slider("Duration", "How long the glide lasts", \.duration, ScrollSettings.durationRange, increment: 0.1)
                    Divider()
                    SettingRow("Feel", "Puts Step, Speed and Duration back") {
                        Button("Reset to defaults") {
                            settings.resetFeel()
                            toast.show("Step, Speed and Duration reset")
                        }
                    }
                }
                .disabled(!settings.config.smooth)
                .opacity(settings.config.smooth ? 1 : 0.5)
            }

            heading("Keys held while scrolling")
            Card {
                keyRow("Faster", "Covers long pages quickly", \.fastKey, needsSmooth: true)
                Divider()
                keyRow("Sideways", "Scrolls left and right", \.horizontalKey, needsSmooth: false)
                Divider()
                keyRow("No smoothing", "Plain scrolling while held", \.rawKey, needsSmooth: true)
            }

            heading("Apps")
            ExcludedApps(ids: $settings.config.excluded, detail: "Scrolling in these is left as it is")

            heading("Try it")
            tryArea
        }
        .onReceive(appsChanged) { _ in rivals = Self.runningRivals() }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func toggle(_ title: String, _ detail: String, _ path: WritableKeyPath<ScrollConfig, Bool>) -> some View {
        SettingRow(title, detail) {
            SwitchControl(title, isOn: Binding(get: { settings.config[keyPath: path] }, set: {
                settings.config[keyPath: path] = $0
                toast.show("\(title) \($0 ? "on" : "off")")
            }))
        }
    }

    private func slider(_ title: String, _ detail: String, _ path: WritableKeyPath<ScrollConfig, Double>,
                        _ range: ClosedRange<Double>, increment: Double) -> some View {
        let value = Binding(get: { settings.config[keyPath: path] }, set: {
            settings.config[keyPath: path] = ($0 / increment).rounded() * increment
        })
        let text = String(format: increment < 1 ? "%.1f" : "%.0f", value.wrappedValue)
        return SettingRow(title, detail) {
            Slider(value: value, in: range) { Text(title) }
                .labelsHidden()
                .tint(Theme.accent)
                .frame(width: 170)
                .accessibilityValue(text)
            Text(text).monospacedDigit().frame(width: 34, alignment: .trailing)
        }
    }

    private func keyRow(_ title: String, _ detail: String, _ path: WritableKeyPath<ScrollConfig, ScrollRules.Key>,
                        needsSmooth: Bool) -> some View {
        let enabled = !needsSmooth || settings.config.smooth
        return SettingRow(title, enabled ? detail : "Needs smooth scrolling") {
            Picker(title, selection: Binding(get: { settings.config[keyPath: path] }, set: {
                settings.config[keyPath: path] = $0
                toast.show("\(title): \($0 == .none ? "no key" : $0.rawValue.capitalized)")
            })) {
                ForEach(ScrollRules.Key.allCases) { Text(Self.symbol($0)).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
            .disabled(!enabled)
        }
    }

    private static func symbol(_ key: ScrollRules.Key) -> String {
        switch key {
        case .none: return "None"
        case .option: return "⌥"
        case .shift: return "⇧"
        case .command: return "⌘"
        case .control: return "⌃"
        }
    }

    /// Somewhere to feel the settings without leaving the window.
    private var tryArea: some View {
        Card {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(1...60, id: \.self) { line in
                        Text("Line \(line). Scroll here to feel your settings.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                    }
                }
            }
            .frame(height: 120)
        }
    }

    /// Other tools that rewrite scroll events.
    private static func runningRivals() -> [String] {
        let known = ["com.caldis.Mos": "Mos", "com.pilotmoon.scroll-reverser": "Scroll Reverser",
                     "com.lujjjh.LinearMouse": "LinearMouse", "com.nuebling.mac-mouse-fix.helper": "Mac Mouse Fix"]
        return NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier.flatMap { known[$0] } }
    }
}
