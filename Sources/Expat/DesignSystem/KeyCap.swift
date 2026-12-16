import SwiftUI

/// A key as it looks on a keyboard, for the table of shortcuts.
struct KeyCap: View {
    let text: String

    var body: some View {
        Text(text).font(.system(size: 12, weight: .medium, design: .rounded))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Theme.hover)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.hairline, lineWidth: 1))
    }
}
