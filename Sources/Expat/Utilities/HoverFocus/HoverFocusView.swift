import SwiftUI

struct HoverFocusView: View {
    @ObservedObject var settings = HoverFocusSettings.shared
    @EnvironmentObject var toast: Toast
    @State private var showFrontHelp = false

    var body: some View {
        VStack(spacing: 12) {
            Card { HoverDemo(delay: settings.delay, raise: settings.raiseOnFocus).padding(16) }
            Card {
                SettingRow("Hover delay", "How long the pointer has to rest") {
                    Picker("Hover delay", selection: $settings.delay) {
                        ForEach(HoverFocusSettings.Delay.allCases) {
                            Text($0 == .instant ? "Instant" : $0 == .ms1000 ? "1000 ms" : "\($0.rawValue)").tag($0)
                        }
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                Divider()
                SettingRow("Wait until the pointer stops", "Passing over a window won't focus it") {
                    SwitchControl("Wait until the pointer stops", isOn: $settings.waitForRest)
                        .disabled(settings.delay == .instant)
                }
                Divider()
                SettingRow("Bring hovered window to front", frontSummary) {
                    Button { showFrontHelp.toggle() } label: { Image(systemName: "questionmark.circle") }
                        .buttonStyle(.borderless)
                        .help("What does this do?")
                        .popover(isPresented: $showFrontHelp, arrowEdge: .bottom) { frontHelp }
                    SwitchControl("Bring hovered window to front", isOn: $settings.raiseOnFocus)
                        .disabled(!SkyLight.isAvailable)
                }
            }
        }
        .onChange(of: settings.delay) { toast.show("Hover delay set to \($0.label)") }
        .onChange(of: settings.waitForRest) { toast.show($0 ? "Focus waits for the pointer to stop" : "Focus counts from entering a window") }
        .onChange(of: settings.raiseOnFocus) { toast.show($0 ? "Hovered windows come to front" : "Hovered windows stay in place") }
    }

    private var frontSummary: String {
        if !SkyLight.isAvailable { return "This macOS can't focus a window without moving it" }
        return settings.raiseOnFocus ? "On brings it in front of the others" : "Off keeps windows where they are"
    }

    private var frontHelp: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Bring hovered window to front").font(.headline)
            Text("When you rest the mouse on a window, Expat makes it the active one so your first click works. This setting decides whether that window also moves on top of the others.")
            Group {
                Label {
                    Text("**Off (default).** Works like Windows. A window half-hidden behind another stays hidden until you click it. Nothing jumps around while you move the mouse.")
                } icon: { Image(systemName: "rectangle.stack") }
                Label {
                    Text("**On.** Hovering a covered window pulls it to the front, like clicking it would. Handy if you want to see what you're pointing at; but windows can pop in front of each other as the mouse passes.")
                } icon: { Image(systemName: "rectangle.on.rectangle") }
            }
            Text("Example: your video is partly behind a Terminal window. With this off, hovering the video lets you click play right away without the video covering the Terminal.")
                .foregroundStyle(.secondary)
            Text("Some apps, like IntelliJ, always move themselves forward when they receive focus, so Expat only activates them. Click inside them to start typing.")
                .foregroundStyle(.secondary)
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(width: 340)
    }
}

/// Two overlapping windows on the page: rest the pointer on one and, after the delay you have set, it takes
/// focus. The windows keep their stacking unless "Bring hovered window to front" is on. Nothing is ever focused
/// for real.
private struct HoverDemo: View {
    let delay: HoverFocusSettings.Delay
    let raise: Bool
    @State private var focused = 1
    @State private var pending: DispatchWorkItem?
    @State private var front = 1
    @State private var caption = "Rest the pointer on a window"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                // Drawn back to front: the one named `front` is on top.
                ForEach([0, 1].sorted { $0 == front ? false : $1 == front ? true : $0 < $1 }, id: \.self) { index in
                    window(index)
                }
            }
            .frame(width: 230, height: 96)
            Text(caption).font(.callout).foregroundStyle(.secondary).frame(minHeight: 20)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hover Focus demo: rest the pointer on a window to focus it")
    }

    private func window(_ index: Int) -> some View {
        let isFocused = focused == index
        return RoundedRectangle(cornerRadius: 9)
            .fill(isFocused ? Theme.accent.opacity(0.2) : Theme.window)
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(isFocused ? Theme.accent : Color.secondary.opacity(0.6), lineWidth: isFocused ? 2 : 1.5))
            .overlay(alignment: .top) {
                Capsule().fill(isFocused ? Theme.accent : Color.secondary.opacity(0.45)).frame(height: 4).padding(.horizontal, 10).padding(.top, 7)
            }
            .frame(width: 130, height: 72)
            .offset(x: index == 0 ? -42 : 42, y: index == 0 ? -8 : 8)
            .contentShape(Rectangle())
            .onHover { inside in inside ? enter(index) : leave(index) }
    }

    private func enter(_ index: Int) {
        pending?.cancel()
        guard focused != index else { return }
        caption = delay == .instant ? "" : "Waiting \(delay.label)…"
        let item = DispatchWorkItem {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                focused = index
                if raise { front = index }
            }
            caption = raise ? "Focused, and brought to the front" : "Focused. The stacking did not change"
        }
        pending = item
        if delay == .instant { item.perform() } else { DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay.rawValue), execute: item) }
    }

    private func leave(_ index: Int) {
        pending?.cancel()
        if focused != index { caption = "Rest the pointer on a window" }
    }
}
