import Foundation

func searchTests() {
    let index = SettingsSearch.makeIndex()
    func top(_ text: String) -> SearchEntry? { index.query(text).first.map { index.entries[$0.entry] } }

    check(top("snap")?.page == "snap", "searching 'snap' finds Window Snap first")
    check(top("SNAP")?.page == "snap", "search ignores case")
    check(top("dark mode")?.title == "Appearance", "'dark mode' finds Appearance by its other name")
    let login = index.query("login").prefix(3).map { index.entries[$0.entry].title }
    check(login.first == "Login item needs approval" && login.contains("Launch at Login"), "a title that starts with the word comes first")
    check(top("scrol")?.page == "scroll", "a prefix is enough")
    check(index.query("zzzzqq").isEmpty, "nothing matches nonsense")
    check(index.query("   ").isEmpty, "an empty query matches nothing")
    check(!index.query("window preview").isEmpty, "every word may match a different field")
    check(index.query("a", limit: 5).count <= 5, "results are capped")

    let marks = index.query("pre").first.map(\.marks) ?? []
    check(!marks.isEmpty && marks.allSatisfy { $0.lowerBound >= 0 }, "matches carry the characters to highlight")
    check(SearchRules.merged([2..<4, 3..<6, 8..<9]) == [2..<6, 8..<9], "overlapping highlights merge")
    check(SearchRules.find(SearchRules.fold("tab"), in: SearchRules.fold("alt tab"))?.wordStart == true, "a word start is preferred")
    check(SearchRules.fold("Ünï").count == 3, "folding keeps one unit per character")

    let pages = Set(index.entries.map(\.page))
    check(Set(SearchIndex.pageNames.keys).isSubset(of: pages), "every page has something to find")
    check(pages.isSubset(of: Set(SearchIndex.pageNames.keys)), "every entry belongs to a page")
    check(index.entries.count > 100, "the index covers the settings (\(index.entries.count) entries)")

    // A keystroke has to cost next to nothing: there is no debounce.
    let queries = ["s", "sn", "snap", "scroll", "dark", "window pre", "keep awa", "net", "ac", "zz"]
    let start = Date()
    var found = 0
    for i in 0..<1000 { found += index.query(queries[i % queries.count]).count }
    let each = Date().timeIntervalSince(start) * 1000 / 1000
    check(each < 2, String(format: "a search takes %.3f ms (found %d)", each, found))

    check(SettingsSize.of(width: 600) == .compact && SettingsSize.of(width: 759) == .compact, "narrow windows use the icon rail")
    check(SettingsSize.of(width: 760) == .regular && SettingsSize.of(width: 1099) == .regular, "medium windows use the sidebar")
    check(SettingsSize.of(width: 1100) == .wide, "wide windows hold the page to a column")
    check(SettingsSize.pageWidth(window: 1600) == SettingsSize.columnWidth, "the column never grows past its width")
    check(SettingsSize.pageWidth(window: 600) < SettingsSize.stackBelow + 100, "a narrow window stacks its rows")
}
