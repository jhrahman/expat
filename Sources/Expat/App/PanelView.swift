import SwiftUI
import Combine

struct PanelView: View {
    static let controls = "controls"
    static let width: CGFloat = 340

    @State var selection: String
    /// Told how tall the panel wants to be, as that changes.
    var onHeight: ((CGFloat) -> Void)?
    @ObservedObject private var permission = AccessibilityPermission.shared
    @ObservedObject private var appSettings = AppSettings.shared
    /// Bumped when a utility is switched, so tabs come and go.
    @State private var generation = 0

    private var tabs: [PanelTab] {
        _ = generation
        return Registry.utilities.filter { $0.power.isOn }.compactMap { $0.panelTab() }
    }

    private var shown: String { tabs.contains { $0.id == selection } ? selection : Self.controls }

    var body: some View {
        if let onHeight {
            ScrollView(showsIndicators: false) {
                content.background(GeometryReader { space in
                    Color.clear.preference(key: PanelHeight.self, value: space.size.height)
                })
            }
            .onPreferenceChange(PanelHeight.self) { onHeight($0) }
            // Drawn as active, though Expat is not the active app while the panel is open.
            .environment(\.controlActiveState, .key)
        } else {
            content
        }
    }

    private var content: some View {
        VStack(spacing: 10) {
            header
            if !tabs.isEmpty { tabBar }
            if let tab = tabs.first(where: { $0.id == shown }) {
                tab.view()
            } else {
                controlsTab
            }
        }
        .padding(12)
        .frame(width: Self.width)
        .onReceive(Publishers.MergeMany(Registry.utilities.map { $0.power.$isOn.dropFirst() })) { _ in
            DispatchQueue.main.async { generation += 1 }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: Theme.image("expat-icon")).resizable().frame(width: 24, height: 24)
            Text("Expat").font(.headline)
            VersionBadge()
            Spacer()
            PanelButton(symbol: appearanceSymbol, label: "Appearance: \(appSettings.appearance.label). Click for \(nextAppearance.label)") {
                appSettings.appearance = nextAppearance
            }
            PanelButton(symbol: "gearshape.fill", label: "Settings") {
                SettingsRouter.shared.open(shown == Self.controls ? nil : shown)
            }
            PanelButton(symbol: "power", label: "Quit Expat") { NSApp.terminate(nil) }
        }
    }

    /// System, then Light, then Dark, and round again.
    private var nextAppearance: AppSettings.Appearance {
        let all = AppSettings.Appearance.allCases
        return all[((all.firstIndex(of: appSettings.appearance) ?? 0) + 1) % all.count]
    }

    private var appearanceSymbol: String {
        switch appSettings.appearance {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            tabButton(Self.controls, "Controls")
            ForEach(tabs) { tabButton($0.id, $0.title) }
        }
        .padding(3)
        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }

    private func tabButton(_ id: String, _ title: String) -> some View {
        let selected = shown == id
        return Button { selection = id } label: {
            Text(title)
                .font(.callout.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.white : Color.primary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 8).fill(Theme.accentGradient)
                            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var controlsTab: some View {
        let tiles = Registry.utilities.filter(\.hasTile)
        let on = Registry.utilities.filter { $0.power.isOn }
        let actions = on.compactMap { $0.panelAction() }
        _ = generation
        return VStack(spacing: 8) {
            UpdateBanner()
            if !permission.isTrusted {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("Expat needs Accessibility access").font(.callout)
                    Spacer()
                    Button("Allow") { permission.requestPrompt(); permission.openSystemSettings() }.controlSize(.small)
                }
                .panelSurface()
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
                ForEach(tiles, id: \.id) { utility in
                    UtilityTile(utility: utility, power: utility.power)
                }
            }
            ForEach(on, id: \.id) { utility in utility.panelRow() }
            if !actions.isEmpty {
                HStack(spacing: 8) {
                    ForEach(actions) { action in
                        Button(action: action.run) {
                            VStack(spacing: 3) {
                                Image(systemName: action.symbol).font(.system(size: 15)).foregroundStyle(Theme.accent)
                                    .frame(height: 18)
                                Text(action.title).font(.caption.weight(.medium)).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .panelSurface()
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(action.title)
                    }
                }
            }
        }
    }
}

private struct PanelHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// An on/off tile. The small button opens the utility's settings.
private struct UtilityTile: View {
    let utility: Utility
    @ObservedObject var power: UtilitySwitch

    var body: some View {
        ZStack(alignment: .trailing) {
            Button { power.isOn.toggle() } label: {
                HStack(spacing: 8) {
                    Image(nsImage: Theme.image(utility.icon)).resizable().frame(width: 28, height: 28)
                        .saturation(power.isOn ? 1 : 0).opacity(power.isOn ? 1 : 0.65)
                        .shadow(color: power.isOn ? Theme.accent.opacity(0.55) : .clear, radius: 5)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(utility.name).font(.callout.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        Text(power.isOn ? "On" : "Off").font(.caption)
                            .foregroundStyle(power.isOn ? Theme.accent : Color.secondary)
                    }
                    Spacer(minLength: 0)
                }
                // Room for the settings button.
                .padding(.trailing, 20)
                .panelSurface(highlighted: power.isOn)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(utility.name)
            .accessibilityValue(power.isOn ? "On" : "Off")

            PanelButton(symbol: "slider.horizontal.3", label: "\(utility.name) settings") {
                SettingsRouter.shared.open(utility.id)
            }
            .padding(.trailing, 6)
        }
    }
}
