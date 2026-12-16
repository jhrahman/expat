import Foundation

/// One searchable setting, page or tool. `page` is a utility id, or "general".
struct SearchEntry: Equatable {
    let page: String
    let title: String
    let detail: String
    /// Other words people use for it ("alt tab", "maximize").
    let keywords: String

    init(page: String, title: String, detail: String = "", keywords: String = "") {
        self.page = page
        self.title = title
        self.detail = detail
        self.keywords = keywords
    }
}

/// A match, with the characters of the title to highlight (offsets into `title`).
struct SearchHit: Equatable {
    let entry: Int
    let score: Int
    let marks: [Range<Int>]
}

/// The decisions behind the settings search, free of SwiftUI so they can be tested and timed.
/// Text is folded once (lowercase, no accents) into arrays of UTF-16 units, so a keystroke is a few thousand
/// integer comparisons: far below a millisecond for every setting in the app.
enum SearchRules {
    /// One folded unit per Character, so offsets still line up with the original text for highlighting.
    /// Plain ASCII, which is nearly everything, is lowercased by hand: Foundation's accent folding loads
    /// Unicode tables that cost megabytes, so it is left for the rare character that needs it.
    static func fold(_ text: String) -> [UInt16] {
        text.map { character in
            if let ascii = character.asciiValue { return UInt16(ascii >= 0x41 && ascii <= 0x5A ? ascii + 0x20 : ascii) }
            let folded = String(character).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            return folded.utf16.first ?? 0x20
        }
    }

    static func words(_ query: String) -> [[UInt16]] {
        query.split(whereSeparator: { $0.isWhitespace }).map { fold(String($0)) }
    }

    private static func isLetter(_ unit: UInt16) -> Bool {
        (unit >= 0x30 && unit <= 0x39) || (unit >= 0x61 && unit <= 0x7A) || unit > 0x7F
    }

    /// Where `needle` occurs in `hay`: a word start if there is one, else the first place.
    static func find(_ needle: [UInt16], in hay: [UInt16]) -> (at: Int, wordStart: Bool)? {
        let n = needle.count
        guard n > 0, hay.count >= n else { return nil }
        var first: Int?
        var i = 0
        while i <= hay.count - n {
            if hay[i] == needle[0] {
                var j = 1
                while j < n, hay[i + j] == needle[j] { j += 1 }
                if j == n {
                    if i == 0 || !isLetter(hay[i - 1]) { return (i, true) }
                    if first == nil { first = i }
                }
            }
            i += 1
        }
        return first.map { ($0, false) }
    }

    struct Index {
        fileprivate struct Folded {
            let title: [UInt16], detail: [UInt16], keywords: [UInt16], page: [UInt16]
            /// The entry for a whole page, which ranks a little below a setting that matches as well.
            let isPage: Bool
        }
        let entries: [SearchEntry]
        private let folded: [Folded]

        /// `pageNames` turns a page id into the name people see, so "Window Snap" finds its settings.
        init(_ entries: [SearchEntry], pageNames: [String: String] = [:]) {
            self.entries = entries
            folded = entries.map {
                Folded(title: SearchRules.fold($0.title), detail: SearchRules.fold($0.detail),
                       keywords: SearchRules.fold($0.keywords), page: SearchRules.fold(pageNames[$0.page] ?? $0.page),
                       isPage: pageNames[$0.page] == $0.title)
            }
        }

        /// Best first, at most `limit`. Every word of the query has to match something.
        func query(_ text: String, limit: Int = 40) -> [SearchHit] {
            let tokens = SearchRules.words(text)
            guard !tokens.isEmpty else { return [] }
            var hits: [SearchHit] = []
            for (index, f) in folded.enumerated() {
                var score = 0
                var marks: [Range<Int>] = []
                var ok = true
                for token in tokens {
                    var best = 0
                    if let m = SearchRules.find(token, in: f.title) {
                        best = m.at == 0 ? 100 : m.wordStart ? 80 : 50
                        marks.append(m.at..<(m.at + token.count))
                    }
                    if let m = SearchRules.find(token, in: f.keywords) {
                        best = max(best, f.isPage ? (m.wordStart ? 45 : 25) : (m.wordStart ? 60 : 30))
                    }
                    if let m = SearchRules.find(token, in: f.detail) { best = max(best, m.wordStart ? 25 : 10) }
                    if let m = SearchRules.find(token, in: f.page) { best = max(best, m.wordStart ? 20 : 8) }
                    if best == 0 { ok = false; break }
                    score += best
                }
                if ok { hits.append(SearchHit(entry: index, score: score, marks: SearchRules.merged(marks))) }
            }
            // Equal scores: the shorter title is the more specific one, then the order of the pages.
            let ranked = hits.enumerated().sorted { a, b in
                if a.element.score != b.element.score { return a.element.score > b.element.score }
                let (x, y) = (folded[a.element.entry].title.count, folded[b.element.entry].title.count)
                return x != y ? x < y : a.offset < b.offset
            }
            return ranked.prefix(limit).map(\.element)
        }
    }

    static func merged(_ ranges: [Range<Int>]) -> [Range<Int>] {
        var out: [Range<Int>] = []
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = out.last, range.lowerBound <= last.upperBound {
                out[out.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                out.append(range)
            }
        }
        return out
    }
}
