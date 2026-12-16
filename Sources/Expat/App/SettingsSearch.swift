import SwiftUI

/// Builds the settings search once per settings window, from the generated index and the hand-written extras.
enum SettingsSearch {
    static func makeIndex() -> SearchRules.Index {
        let generated = Set(SearchIndex.entries.map { $0.page + "|" + $0.title })
        let all = SearchIndex.entries + SearchExtras.rows.filter { !generated.contains($0.page + "|" + $0.title) }
        let entries = all.map { entry -> SearchEntry in
            var words = SearchExtras.rowKeywords[entry.page + "|" + entry.title] ?? ""
            // The entry named after the page itself also answers to the page's other names.
            if SearchIndex.pageNames[entry.page] == entry.title { words += " " + (SearchExtras.keywords[entry.page] ?? "") }
            return words.isEmpty ? entry
                : SearchEntry(page: entry.page, title: entry.title, detail: entry.detail, keywords: words)
        }
        return SearchRules.Index(entries, pageNames: SearchIndex.pageNames)
    }
}
