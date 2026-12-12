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
                Text(title)
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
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

    var body: some View {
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
