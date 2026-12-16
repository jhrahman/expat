import SwiftUI

/// The sidebar, or a rail of icons when the window is narrow.
struct SettingsNavigation: View {
    let size: SettingsSize
    let selection: String
    let select: (String) -> Void
    @ObservedObject var search: SearchModel
    var searchFocused: FocusState<Bool>.Binding
    let open: () -> Void

    var body: some View {
        Group {
            if size == .compact { rail } else { sidebar }
        }
        .padding(8)
        .padding(.top, 30)
        .frame(width: size.navigationWidth)
        .background(Theme.sidebar)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(nsImage: Theme.image("expat-icon")).resizable().frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Expat").font(.headline)
                    VersionBadge()
                }
            }
            .padding(.horizontal, 6)
            SearchField(model: search, focus: searchFocused, open: open).padding(.vertical, 8)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    NavRow(name: "General", icon: "utility-general", selected: selection == SettingsView.general,
                           power: nil) { select(SettingsView.general) }
                    ForEach(UtilityGroup.allCases, id: \.self) { group in
                        let members = Registry.utilities.filter { $0.group == group }
                        if !members.isEmpty {
                            Text(group.title.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                                .padding(.horizontal, 8).padding(.top, 12).padding(.bottom, 2)
                            ForEach(members, id: \.id) { utility in
                                NavRow(name: utility.name, icon: utility.icon, selected: selection == utility.id,
                                       power: utility.power) { select(utility.id) }
                            }
                        }
                    }
                }
            }
        }
    }

    private var rail: some View {
        VStack(spacing: 4) {
            Image(nsImage: Theme.image("expat-icon")).resizable().frame(width: 30, height: 30)
                .help("Expat \(Updater.shared.version)").padding(.bottom, 8)
            ScrollView(showsIndicators: false) {
                VStack(spacing: 4) {
                    RailItem(name: "General", icon: "utility-general", selected: selection == SettingsView.general,
                             power: nil) { select(SettingsView.general) }
                    ForEach(Registry.utilities, id: \.id) { utility in
                        RailItem(name: utility.name, icon: utility.icon, selected: selection == utility.id,
                                 power: utility.power) { select(utility.id) }
                    }
                }
            }
        }
    }
}

/// A blue dot while the utility is on, a faint grey one while it is off.
private struct StatusDot: View {
    @ObservedObject var power: UtilitySwitch

    var body: some View {
        Circle().fill(power.isOn ? Theme.accent : Color.secondary.opacity(0.35)).frame(width: 7, height: 7)
            .accessibilityLabel(power.isOn ? "On" : "Off")
    }
}

private struct NavRow: View {
    let name: String
    let icon: String
    let selected: Bool
    let power: UtilitySwitch?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(nsImage: Theme.image(icon)).resizable().frame(width: 22, height: 22)
                Text(name).lineLimit(1)
                Spacer(minLength: 4)
                if let power { StatusDot(power: power).opacity(selected ? 0.9 : 1) }
            }
            .foregroundStyle(selected ? Color.white : Color.primary)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(selected ? Theme.selection : hovering ? Theme.hover : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct RailItem: View {
    let name: String
    let icon: String
    let selected: Bool
    let power: UtilitySwitch?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(nsImage: Theme.image(icon)).resizable().frame(width: 26, height: 26)
                .frame(width: 42, height: 38)
                .background(selected ? Theme.selection.opacity(0.9) : hovering ? Theme.hover : .clear)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay(alignment: .topTrailing) {
                    if let power { StatusDot(power: power).padding(3) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
