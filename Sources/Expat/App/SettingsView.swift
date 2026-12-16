import SwiftUI

/// The settings window: navigation built from the registry, a search that reaches every setting, and the
/// selected page. It reads its own width once and tells the pages through the environment.
struct SettingsView: View {
    static let general = SettingsRouter.general

    @ObservedObject private var router = SettingsRouter.shared
    @StateObject private var toast = Toast()
    @StateObject private var search = SearchModel(index: SettingsSearch.makeIndex())
    @State private var flashed: String?
    @State private var scrollTarget: String?
    @FocusState private var searchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var selection: String { router.selection }

    var body: some View {
        GeometryReader { proxy in
            let size = SettingsSize.of(width: proxy.size.width)
            let page = SettingsSize.pageWidth(window: proxy.size.width)
            HStack(spacing: 0) {
                SettingsNavigation(size: size, selection: selection, select: select, search: search,
                                   searchFocused: $searchFocused, open: openCurrent)
                detail(size)
            }
            .environment(\.settingsSize, size)
            .environment(\.stackRows, page < SettingsSize.stackBelow)
            .environment(\.flashedSetting, flashed)
        }
        // Flexible in both directions, so the content also fills the strip under the transparent title bar.
        .frame(minWidth: 600, idealWidth: 900, maxWidth: .infinity, minHeight: 440, idealHeight: 640, maxHeight: .infinity)
        .background(Theme.window)
        .environmentObject(toast)
        .ignoresSafeArea()
        .background(findShortcut)
    }

    /// ⌘F puts the cursor in the search field.
    private var findShortcut: some View {
        Button("Search settings") { searchFocused = true }
            .keyboardShortcut("f", modifiers: .command)
            .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
    }

    private func select(_ id: String) {
        search.clear()
        router.selection = id
    }

    private func detail(_ size: SettingsSize) -> some View {
        VStack(spacing: 0) {
            if size == .compact {
                HStack {
                    Spacer()
                    SearchField(model: search, focus: $searchFocused, open: openCurrent).frame(maxWidth: 260)
                }
                .padding(.top, 12).padding(.horizontal, 16)
            }
            ZStack {
                if search.isSearching {
                    SearchResults(model: search, open: open).transition(.opacity)
                } else {
                    pageScroll(size).transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: search.isSearching)
            HStack {
                Spacer()
                if let message = toast.message {
                    Label(message, systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.medium)).foregroundStyle(.green)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(height: 20)
            .padding([.horizontal, .bottom], 12)
        }
        .padding(.top, size == .compact ? 0 : 12)
    }

    private func pageScroll(_ size: SettingsSize) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                Color.clear.frame(height: 0).id("page-top")
                Group {
                    if let utility = Registry.utilities.first(where: { $0.id == selection }) {
                        UtilityPage(utility: utility, power: utility.power)
                    } else {
                        GeneralView()
                    }
                }
                .id(selection)
                .frame(maxWidth: size == .wide ? SettingsSize.columnWidth : .infinity)
                .frame(maxWidth: .infinity)
                .padding(20)
            }
            .onChange(of: selection) { _ in reader.scrollTo("page-top", anchor: .top) }
            .onChange(of: router.scrollTo) { _ in takeRouterAnchor() }
            .onAppear { takeRouterAnchor() }
            .onChange(of: scrollTarget) { target in
                guard let target else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { reader.scrollTo(target, anchor: .center) }
                scrollTarget = nil
            }
        }
    }

    /// Something outside asked for a place on the page (the version badge). The page builds first.
    private func takeRouterAnchor() {
        guard let anchor = router.scrollTo else { return }
        router.scrollTo = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { scrollTarget = anchor }
    }

    private func openCurrent() {
        if let entry = search.current { open(entry) }
    }

    /// Opens the page of a search result, scrolls to the setting and lights it up for a moment.
    private func open(_ entry: SearchEntry) {
        search.clear()
        router.selection = entry.page
        searchFocused = false
        // The page builds first, so there is something to scroll to.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            scrollTarget = settingAnchor(entry.title)
            flashed = entry.title
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                if flashed == entry.title { flashed = nil }
            }
        }
    }
}

/// Header with the on/off switch, a note if access is missing, then the utility's own rows.
private struct UtilityPage: View {
    let utility: Utility
    @ObservedObject var power: UtilitySwitch
    @ObservedObject var permission = AccessibilityPermission.shared
    @EnvironmentObject var toast: Toast

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                Image(nsImage: Theme.image(utility.icon)).resizable().frame(width: 44, height: 44)
                    .accessibilityHidden(true)
                PageTitle(utility.name, utility.summary)
                Spacer(minLength: 8)
                SwitchControl("Enable \(utility.name)", isOn: $power.isOn)
            }
            if utility.permissions.contains(.accessibility) && !permission.isTrusted {
                Card { AccessibilityRow() }
            }
            // A habit that is off still shows its settings, quieter, so they can be set before switching it on.
            utility.settingsView()
                .opacity(utility.group == .habit && !power.isOn ? 0.55 : 1)
                .animation(.easeOut(duration: 0.15), value: power.isOn)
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
            Text(summary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
