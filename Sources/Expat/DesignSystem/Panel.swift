import SwiftUI

extension Theme {
    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, selection], startPoint: .top, endPoint: .bottom)
    }
}

extension View {
    /// A raised surface in the menu bar panel: lit from above, with a soft shadow.
    func panelSurface(highlighted: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        return padding(10)
            .background {
                shape.fill(Theme.card.opacity(0.85))
                    .overlay(shape.fill(LinearGradient(colors: [Theme.accent.opacity(highlighted ? 0.20 : 0), .clear],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing)))
                    .shadow(color: .black.opacity(0.22), radius: 3, y: 2)
            }
            .overlay(shape.strokeBorder(LinearGradient(
                colors: [highlighted ? Theme.accent.opacity(0.65) : Color.white.opacity(0.16), Color.primary.opacity(0.06)],
                startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

/// A small round icon button.
struct PanelButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
                .background(Color.primary.opacity(0.08), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}
