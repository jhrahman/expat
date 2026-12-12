import SwiftUI

/// The settings window: a sidebar built from the registry, and the selected tab.
struct SettingsView: View {
    static let general = SettingsRouter.general

    @ObservedObject private var router = SettingsRouter.shared
    private var selection: String { router.selection }
    @StateObject private var toast = Toast()

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            detail
        }
        // Flexible height, so the content also fills the strip under the transparent title bar.
        .frame(width: 710)
        .frame(minHeight: 448, idealHeight: 620, maxHeight: .infinity)
        .background(Theme.window)
        .environmentObject(toast)
        .ignoresSafeArea()
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(nsImage: Theme.image("expat-icon")).resizable().frame(width: 32, height: 32)
                Text("Expat").font(.headline)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 12)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    SidebarRow(name: "General", icon: "utility-general", selected: selection == Self.general) { router.selection = Self.general }
                    ForEach(UtilityGroup.allCases, id: \.self) { group in
                        let members = Registry.utilities.filter { $0.group == group }
                        if !members.isEmpty {
                            Text(group.title.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                                .padding(.horizontal, 8).padding(.top, 10)
                            ForEach(members, id: \.id) { utility in
                                UtilityRow(utility: utility, power: utility.power, selected: selection == utility.id) { router.selection = utility.id }
                            }
                        }
                    }
                }
            }
        }
        .padding(8)
        .padding(.top, 30)
        .frame(width: 180)
        .background(Theme.sidebar)
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                Group {
                    if let utility = Registry.utilities.first(where: { $0.id == selection }) {
                        UtilityPage(utility: utility, power: utility.power).id(utility.id)
                    } else {
                        GeneralView()
                    }
                }
                .padding(20)
            }
            HStack {
                Spacer()
                if let message = toast.message {
                    Label(message, systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.medium)).foregroundStyle(.green)
                        .transition(.opacity)
                }
            }
            .frame(height: 20)
            .padding([.horizontal, .bottom], 12)
        }
        .padding(.top, 12)
    }
}

private struct SidebarRow: View {
    let name: String
    let icon: String
    let selected: Bool
    var state: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(nsImage: Theme.image(icon)).resizable().frame(width: 20, height: 20)
                Text(name).lineLimit(1).fixedSize()
                Spacer(minLength: 0)
                if let state { Text(state).font(.caption).opacity(0.7) }
            }
            .foregroundStyle(selected ? Color.white : Color.primary)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(selected ? Theme.selection : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct UtilityRow: View {
    let utility: Utility
    @ObservedObject var power: UtilitySwitch
    let selected: Bool
    let action: () -> Void

    var body: some View {
        SidebarRow(name: utility.name, icon: utility.icon, selected: selected, state: power.isOn ? "On" : "Off", action: action)
    }
}

/// Header with the on/off switch, a note if access is missing, then the utility's own rows.
private struct UtilityPage: View {
    let utility: Utility
    @ObservedObject var power: UtilitySwitch
    @ObservedObject var permission = AccessibilityPermission.shared
    @EnvironmentObject var toast: Toast

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                PageTitle(utility.name, utility.summary)
                Spacer()
                SwitchControl("Enable \(utility.name)", isOn: $power.isOn)
            }
            if utility.permissions.contains(.accessibility) && !permission.isTrusted {
                Card { AccessibilityRow() }
            }
            utility.settingsView()
        }
        .onChange(of: power.isOn) { toast.show($0 ? "\(utility.name) on" : "\(utility.name) off") }
    }
}

struct PageTitle: View {
    private let title: String
    private let summary: String

    init(_ title: String, _ summary: String) {
        self.title = title
        self.summary = summary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title2.bold())
            Text(summary).foregroundStyle(.secondary)
        }
    }
}

struct AccessibilityRow: View {
    @ObservedObject var permission = AccessibilityPermission.shared

    var body: some View {
        SettingRow("Accessibility access", permission.isTrusted ? "Granted. Needed to focus and move windows."
                                                                : "Switch Expat on. Already on after an update? Remove it with the minus button and add it again.") {
            if !permission.isTrusted {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            Button("Open Settings") {
                if !permission.isTrusted { permission.requestPrompt() }
                permission.openSystemSettings()
            }
        }
    }
}
