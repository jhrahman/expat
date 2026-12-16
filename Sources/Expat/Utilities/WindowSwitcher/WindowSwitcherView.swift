import SwiftUI

struct WindowSwitcherView: View {
    @ObservedObject var settings = SwitcherSettings.shared
    @EnvironmentObject var toast: Toast
    @State private var allowed = SwitcherCapture.isAllowed

    private var previewDetail: String {
        if !settings.previews { return "Each tile shows the app's icon" }
        return allowed ? "Each tile shows the window, taken only while the switcher is open"
                       : "Needs Screen Recording, so Expat can see the windows. Until then tiles show icons"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card { SwitcherDemo(trigger: settings.trigger).padding(14) }
            Card("Switching", footer: "Hold the key and press Tab to move through your windows, ⇧ Tab to go back, or use the arrow keys. Let go to switch. A quick tap goes straight to the last window you used.") {
                SettingRow("Shortcut", "Held together with Tab") {
                    Picker("Shortcut", selection: $settings.trigger) {
                        ForEach(SwitcherSettings.Trigger.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow("Windows from", "Which displays the switcher lists") {
                    Picker("Windows from", selection: $settings.scope) {
                        ForEach(SwitcherSettings.Scope.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow("Show window previews", previewDetail) {
                    if settings.previews && !allowed {
                        Button("Allow") { SwitcherCapture.request() }
                    }
                    SwitchControl("Show window previews", isOn: $settings.previews)
                }
                Divider()
                SettingRow("Include minimized windows", "They come last, and bring the window back") {
                    SwitchControl("Include minimized windows", isOn: $settings.includeMinimized)
                }
            }
            ExcludedApps(ids: $settings.excluded, detail: "Their windows are not listed")
        }
        .onChange(of: settings.trigger) { toast.show("Shortcut: \($0.label)") }
        .onChange(of: settings.previews) { toast.show($0 ? "Window previews on" : "Window previews off") }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            allowed = SwitcherCapture.isAllowed
        }
        .onChange(of: settings.scope) { toast.show("Windows from: \($0.label.lowercased())") }
        .onChange(of: settings.includeMinimized) { toast.show($0 ? "Minimized windows are listed" : "Minimized windows are left out") }
    }
}

/// A sample of the switcher on its page: click a tile, or press the keys' buttons, to move the highlight.
private struct SwitcherDemo: View {
    let trigger: SwitcherSettings.Trigger
    @State private var selected = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let tiles: [(String, String)] = [("safari", "Docs"), ("terminal", "Build"), ("doc.text", "Notes"), ("photo", "Mockups")]
    private let width: CGFloat = 86, gap: CGFloat = 8

    var body: some View {
        VStack(spacing: 12) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 9).fill(Theme.accent.opacity(0.22))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.accent, lineWidth: 1.5))
                    .frame(width: width, height: 78)
                    .offset(x: CGFloat(selected) * (width + gap))
                HStack(spacing: gap) {
                    ForEach(tiles.indices, id: \.self) { index in
                        VStack(spacing: 6) {
                            Image(systemName: tiles[index].0).font(.system(size: 24)).frame(height: 32)
                            Text(tiles[index].1).font(.caption).lineLimit(1)
                        }
                        .frame(width: width, height: 78)
                        .contentShape(Rectangle())
                        .onTapGesture { move(to: index) }
                        .onHover { if $0 { move(to: index) } }
                    }
                }
            }
            .padding(10)
            .background(Theme.window)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            HStack(spacing: 6) {
                KeyCap(text: trigger.symbol)
                Text("+").foregroundStyle(.secondary)
                Button { move(to: (selected + 1) % tiles.count) } label: { KeyCap(text: "Tab") }.buttonStyle(.plain)
                    .accessibilityLabel("Press Tab")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func move(to index: Int) {
        guard index != selected else { return }
        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8)) { selected = index }
    }
}
