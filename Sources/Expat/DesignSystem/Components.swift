import SwiftUI

struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct SettingRow<Control: View>: View {
    private let title: String
    private let detail: String
    private let control: Control

    init(_ title: String, _ detail: String, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                // Never squeezed to a letter a line by a wide control beside it.
                Text(title).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            control
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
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
