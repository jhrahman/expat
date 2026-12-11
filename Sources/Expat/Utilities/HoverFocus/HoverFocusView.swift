import SwiftUI

struct HoverFocusView: View {
    @ObservedObject var settings = HoverFocusSettings.shared
    @EnvironmentObject var toast: Toast
    @State private var showFrontHelp = false

    var body: some View {
        VStack(spacing: 12) {
            Card { illustration.frame(maxWidth: .infinity).padding(16) }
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

    private var illustration: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8).stroke(Color.secondary, lineWidth: 1.5)
                .frame(width: 96, height: 60).offset(x: -30, y: -6)
            RoundedRectangle(cornerRadius: 8).fill(Theme.accent.opacity(0.18))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.accent, lineWidth: 2))
                .frame(width: 96, height: 56).offset(x: 30, y: 8)
            Image(systemName: "cursorarrow").font(.system(size: 26)).offset(x: 46, y: 14)
        }
        .frame(height: 74)
        .accessibilityHidden(true)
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
