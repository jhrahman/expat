import SwiftUI

/// A group of rows on a rounded surface, with an optional heading above and a note below.
struct Card<Content: View>: View {
    private let title: String?
    private let footer: String?
    private let content: Content

    init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) { content }
                .background(Theme.card)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.hairline, lineWidth: 1))
            if let footer {
                Text(footer).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// One setting: its name and a line of explanation, with the control at the end. On a narrow page the control
/// moves under the text instead of squeezing it.
struct SettingRow<Control: View>: View {
    private let title: String
    private let detail: String
    private let control: Control
    @Environment(\.stackRows) private var stack
    @Environment(\.flashedSetting) private var flashed

    init(_ title: String, _ detail: String, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control()
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
            if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
        }
    }

    var body: some View {
        Group {
            if stack {
                VStack(alignment: .leading, spacing: 8) {
                    text.fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) { control }
                }
            } else {
                HStack(spacing: 8) {
                    // Never squeezed to a letter a line by a wide control beside it.
                    text.layoutPriority(1)
                    Spacer(minLength: 8)
                    control
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.accent.opacity(flashed == title ? 0.16 : 0))
        .animation(.easeOut(duration: 0.4), value: flashed == title)
        .background(Color.clear.id(settingAnchor(title)))
    }
}

/// A native switch in the brand color. The title is only read by VoiceOver.
struct SwitchControl: View {
    private let title: String
    @Binding private var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    #if DEV
    /// Screenshots are taken offscreen, where macOS draws every switch grey, so on and off look alike.
    static var drawnForShots = false
    #endif

    var body: some View {
        #if DEV
        if Self.drawnForShots {
            Capsule().fill(isOn ? Theme.accent : Color.secondary.opacity(0.3))
                .frame(width: 38, height: 22)
                .overlay(Circle().fill(.white).padding(2).shadow(radius: 1), alignment: isOn ? .trailing : .leading)
        } else {
            toggle
        }
        #else
        toggle
        #endif
    }

    private var toggle: some View {
        Toggle(title, isOn: $isOn).toggleStyle(.switch).labelsHidden().tint(Theme.accent)
    }
}

/// Brief confirmation that a setting was saved.
final class Toast: ObservableObject {
    @Published private(set) var message: String?
    private var token = 0

    func show(_ text: String) {
        token += 1
        let current = token
        withAnimation { message = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if current == self.token { withAnimation { self.message = nil } }
        }
    }
}
