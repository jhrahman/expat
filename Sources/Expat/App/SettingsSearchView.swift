import SwiftUI

/// The search box. ↑ and ↓ move through the results, Return opens one and Esc clears the box. The arrow keys
/// are heard through a local monitor that only exists while the box has focus, because a text field keeps them.
struct SearchField: View {
    @ObservedObject var model: SearchModel
    var focus: FocusState<Bool>.Binding
    let open: () -> Void
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 12))
            TextField("Search settings", text: $model.query)
                .textFieldStyle(.plain)
                .focused(focus)
                .onSubmit(open)
                .accessibilityLabel("Search settings")
            if model.isSearching {
                Button { model.clear() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8)
            .strokeBorder(focus.wrappedValue ? Theme.accent : Theme.hairline, lineWidth: focus.wrappedValue ? 1.5 : 1))
        .onChange(of: focus.wrappedValue) { focused in focused ? listen() : stopListening() }
        .onDisappear(perform: stopListening)
    }

    private func listen() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [model] event in
            guard model.isSearching else { return event }
            switch event.keyCode {
            case 125: model.move(1); return nil
            case 126: model.move(-1); return nil
            case 53: model.clear(); return nil
            default: return event
            }
        }
    }

    private func stopListening() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

/// The matches, best first. Built lazily, and capped by the search itself.
struct SearchResults: View {
    @ObservedObject var model: SearchModel
    let open: (SearchEntry) -> Void

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    Text(model.hits.isEmpty ? "No settings match “\(model.query)”"
                                            : "\(model.hits.count) result\(model.hits.count == 1 ? "" : "s")")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 8).padding(.bottom, 6)
                    ForEach(Array(model.hits.enumerated()), id: \.offset) { position, hit in
                        ResultRow(entry: model.index.entries[hit.entry], marks: hit.marks, selected: position == model.selected) {
                            open(model.index.entries[hit.entry])
                        }
                        .id(position)
                    }
                }
                .padding(20)
            }
            .onChange(of: model.selected) { reader.scrollTo($0) }
        }
    }
}

private struct ResultRow: View {
    let entry: SearchEntry
    let marks: [Range<Int>]
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    private var utility: Utility? { Registry.utilities.first { $0.id == entry.page } }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(nsImage: Theme.image(utility?.icon ?? "utility-general")).resizable().frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(Self.highlighted(entry.title, marks))
                    if !entry.detail.isEmpty { Text(entry.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 8)
                Text(utility?.name ?? "General").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(selected ? Theme.hover : hovering ? Theme.hover.opacity(0.5) : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(entry.title), \(utility?.name ?? "General")")
    }

    /// The title with the characters the search matched in the accent color.
    static func highlighted(_ title: String, _ marks: [Range<Int>]) -> AttributedString {
        var result = AttributedString()
        let characters = Array(title)
        var cursor = 0
        func piece(_ range: Range<Int>, marked: Bool) {
            guard range.lowerBound < range.upperBound else { return }
            var text = AttributedString(String(characters[range]))
            if marked {
                text.foregroundColor = Theme.accent
                text.font = .body.weight(.semibold)
            }
            result += text
        }
        for mark in marks where mark.lowerBound >= cursor && mark.upperBound <= characters.count {
            piece(cursor..<mark.lowerBound, marked: false)
            piece(mark, marked: true)
            cursor = mark.upperBound
        }
        piece(cursor..<characters.count, marked: false)
        return result
    }
}
