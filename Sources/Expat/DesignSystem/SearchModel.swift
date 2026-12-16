import SwiftUI

/// The state of the settings search. Only the field and the result list observe it, so typing never redraws
/// the sidebar or the page that is open.
final class SearchModel: ObservableObject {
    @Published var query = "" { didSet { if query != oldValue { run() } } }
    @Published private(set) var hits: [SearchHit] = []
    @Published var selected = 0

    private(set) var index: SearchRules.Index

    init(index: SearchRules.Index) { self.index = index }

    var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var current: SearchEntry? {
        hits.indices.contains(selected) ? index.entries[hits[selected].entry] : nil
    }

    func move(_ step: Int) {
        guard !hits.isEmpty else { return }
        selected = min(max(selected + step, 0), hits.count - 1)
    }

    func clear() { query = "" }

    private func run() {
        hits = isSearching ? index.query(query) : []
        selected = 0
    }
}
