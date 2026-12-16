import SwiftUI

struct KeysView: View {
    @ObservedObject var settings = KeysSettings.shared
    @EnvironmentObject var toast: Toast

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                VStack(spacing: 16) {
                    FinderDemo()
                    Divider()
                    QuitDemo(settings: settings)
                }
                .padding(14)
            }

            Card("Finder", footer: "These work while Finder is in front and a file is selected. In a name or a search box the keys type as usual. F2 needs the fn key held unless “Use F1, F2, etc. keys as standard function keys” is on.") {
                SettingRow("Cut and paste files", "⌘X, then ⌘V in another folder moves the files") {
                    SwitchControl("Cut and paste files", isOn: $settings.finderCut)
                }
                Divider()
                SettingRow("Return opens", "Like Enter in Explorer. Rename stays on F2") {
                    SwitchControl("Return opens", isOn: $settings.finderReturn)
                }
                Divider()
                SettingRow("F2 renames", "Rename the selected file") {
                    SwitchControl("F2 renames", isOn: $settings.finderF2)
                }
                Divider()
                SettingRow("Delete moves to Trash", "No need for ⌘ with it. ⌘Z brings the file back") {
                    SwitchControl("Delete moves to Trash", isOn: $settings.finderDelete)
                }
            }

            Card("Quit Guard", footer: "Quit goes through the app's own Quit command, so it still asks about unsaved work. Passwords typed into a secure field hide keys from every utility, and ⌘Q is not guarded there.") {
                SettingRow("Guard ⌘Q", "A slip of the finger no longer closes an app") {
                    SwitchControl("Guard ⌘Q", isOn: $settings.quitGuard)
                }
                Divider()
                SettingRow("To quit", "Hold the keys, or press them twice") {
                    Picker("To quit", selection: $settings.quitMode) {
                        ForEach(KeysRules.QuitMode.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow("Hold for", settings.quitMode == .hold ? "How long ⌘Q is held" : "Only used when holding") {
                    Picker("Hold for", selection: $settings.quitHold) {
                        ForEach(KeysSettings.Hold.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                    .disabled(settings.quitMode != .hold)
                }
            }
            ExcludedApps(ids: $settings.quitExcluded, detail: "⌘Q quits these at once")
        }
        .onChange(of: settings.finderCut) { toast.show($0 ? "Cut and paste on" : "Cut and paste off") }
        .onChange(of: settings.finderReturn) { toast.show($0 ? "Return opens files" : "Return renames, as on a Mac") }
        .onChange(of: settings.finderF2) { toast.show($0 ? "F2 renames files" : "F2 left alone") }
        .onChange(of: settings.finderDelete) { toast.show($0 ? "Delete moves files to the Trash" : "Delete left alone") }
        .onChange(of: settings.quitGuard) { toast.show($0 ? "⌘Q is guarded" : "⌘Q quits at once") }
        .onChange(of: settings.quitMode) { toast.show("To quit: \($0.label.lowercased())") }
        .onChange(of: settings.quitHold) { toast.show("Hold for \($0.label)") }
    }
}

/// Cut a file, then paste it in the other folder: click the file, then the folder.
private struct FinderDemo: View {
    private enum Stage { case ready, cut, moved }
    @State private var stage = Stage.ready
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 36) {
                folder("Downloads", holdsFile: stage != .moved)
                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                folder("Documents", holdsFile: stage == .moved)
            }
            HStack(spacing: 6) {
                KeyCap(text: stage == .cut ? "⌘" : "⌘")
                KeyCap(text: stage == .cut ? "V" : "X")
                Text(caption).font(.callout).foregroundStyle(.secondary)
            }
            .frame(minHeight: 24)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { advance() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cut and paste demo")
        .accessibilityHint("Activate to step through cutting a file and pasting it in another folder")
        .accessibilityAddTraits(.isButton)
    }

    private var caption: String {
        switch stage {
        case .ready: return "Click to cut the file"
        case .cut: return "Cut. Click to paste it in Documents"
        case .moved: return "Moved. Click to start again"
        }
    }

    private func advance() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8)) {
            switch stage {
            case .ready: stage = .cut
            case .cut: stage = .moved
            case .moved: stage = .ready
            }
        }
    }

    private func folder(_ name: String, holdsFile: Bool) -> some View {
        VStack(spacing: 4) {
            ZStack {
                Image(systemName: "folder.fill").font(.system(size: 40)).foregroundStyle(Theme.accent.opacity(0.85))
                if holdsFile {
                    Image(systemName: "doc.fill").font(.system(size: 17)).foregroundStyle(.white)
                        .opacity(stage == .cut ? 0.4 : 1).offset(y: 2).transition(.scale.combined(with: .opacity))
                }
            }
            .frame(height: 48)
            Text(name).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Hold the keys (or press them twice) to see what Quit Guard asks for. Nothing is ever quit.
private struct QuitDemo: View {
    @ObservedObject var settings: KeysSettings
    @State private var progress: CGFloat = 0
    @State private var message = ""
    @State private var lastTap = Date.distantPast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                KeyCap(text: "⌘")
                KeyCap(text: "Q")
            }
            .padding(8)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if settings.quitMode == .hold { press() } }
                .onEnded { _ in settings.quitMode == .hold ? release() : tapped() })
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.hover).frame(width: 160, height: 5)
                Capsule().fill(Theme.accent).frame(width: 160 * progress, height: 5)
            }
            .opacity(settings.quitMode == .hold ? 1 : 0.35)
            Text(message.isEmpty ? (settings.quitMode == .hold ? "Press and hold ⌘Q to try it" : "Click ⌘Q twice to try it") : message)
                .font(.callout).foregroundStyle(.secondary).frame(minHeight: 20)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Quit Guard demo. Nothing is quit.")
    }

    @State private var pressing = false
    @State private var token = 0

    private func press() {
        guard !pressing else { return }
        pressing = true
        token += 1
        let current = token
        message = "Keep holding…"
        withAnimation(reduceMotion ? nil : .linear(duration: settings.quitHold.rawValue)) { progress = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + settings.quitHold.rawValue) {
            if pressing, token == current { message = "That would quit the app" }
        }
    }

    private func release() {
        pressing = false
        if message != "That would quit the app" { message = "Too soon. Nothing quits" }
        withAnimation(.easeOut(duration: 0.15)) { progress = 0 }
    }

    private func tapped() {
        let now = Date()
        if now.timeIntervalSince(lastTap) <= KeysRules.QuitGuard.window {
            message = "That would quit the app"
            lastTap = .distantPast
        } else {
            message = "Press ⌘Q again to quit"
            lastTap = now
        }
    }
}
