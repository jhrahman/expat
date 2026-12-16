import Foundation

func switcherTests() {
    typealias Entry = SwitcherRules.Entry
    func entry(_ id: UInt32, app: String = "A", minimized: Bool = false, hidden: Bool = false, bundle: String? = nil,
               frame: CGRect = CGRect(x: 100, y: 100, width: 400, height: 300)) -> Entry {
        Entry(id: id, pid: 1, bundleID: bundle ?? app, appName: app, title: "w\(id)", frame: frame, minimized: minimized, appHidden: hidden)
    }
    let all = [entry(1), entry(2), entry(3), entry(4, minimized: true), entry(5, hidden: true), entry(6)]
    func ids(_ list: [Entry]) -> [UInt32] { list.map(\.id) }

    check(ids(SwitcherRules.ordered(all, recent: [3, 1], front: [6, 2])) == [3, 1, 6, 2, 4, 5],
          "recently used windows first, then the stacking order, minimized and hidden last")
    check(ids(SwitcherRules.ordered(all, recent: [], front: [])) == [1, 2, 3, 6, 4, 5], "with no history the order is kept")
    check(ids(SwitcherRules.ordered(all, recent: [4, 5, 2], front: [])).prefix(2) == [2, 1], "a recent minimized window still goes after the open ones")

    check(ids(SwitcherRules.offered(all, includeMinimized: false, excluded: [], display: nil)) == [1, 2, 3, 5, 6], "minimized windows can be left out")
    check(ids(SwitcherRules.offered(all, includeMinimized: true, excluded: ["A"], display: nil)).isEmpty, "left-out apps are never offered")
    let split = [entry(1, frame: CGRect(x: 100, y: 100, width: 400, height: 300)), entry(2, frame: CGRect(x: 2000, y: 100, width: 400, height: 300)),
                 entry(3, frame: CGRect(x: 1800, y: 100, width: 400, height: 300))]
    check(ids(SwitcherRules.offered(split, includeMinimized: true, excluded: [], display: CGRect(x: 0, y: 0, width: 1920, height: 1080))) == [1],
          "one display offers the windows mostly on it")

    check(SwitcherRules.touched([1, 2, 3], focused: 3, alive: [1, 2, 3]) == [3, 1, 2], "the focused window moves to the front")
    check(SwitcherRules.touched([1, 2, 3], focused: nil, alive: [1, 3]) == [1, 3], "closed windows are forgotten")
    check(SwitcherRules.touched(Array(1...100), focused: 5, alive: Set(1...100)).count == 60, "the list is capped")

    let one = CGRect(x: 0, y: 0, width: 1920, height: 1080), two = CGRect(x: -1512, y: 120, width: 1512, height: 982)
    let onOne = CGRect(x: 100, y: 100, width: 400, height: 300), onTwo = CGRect(x: -1000, y: 300, width: 400, height: 300)
    check(SwitcherRules.displayBadges([onOne, onTwo, onOne], displays: [one, two]) == [1, 2, 1], "windows spread over two displays are numbered")
    check(SwitcherRules.displayBadges([onOne, onOne], displays: [one, two]) == [nil, nil], "windows on one display get no badge")
    check(SwitcherRules.displayBadges([onOne], displays: [one]) == [nil], "a single display never shows badges")

    // Sessions
    var tap = SwitcherRules.Session()
    check(tap.handle(.start(count: 4, backwards: false)) == .none && tap.selection == 1, "starting picks the previous window")
    check(tap.handle(.release) == .commit(1) && tap.phase == .idle, "a quick tap switches with nothing shown")

    var held = SwitcherRules.Session()
    _ = held.handle(.start(count: 4, backwards: false))
    check(held.handle(.timer) == .show(1) && held.phase == .shown, "holding shows the panel")
    check(held.handle(.next) == .move(2) && held.handle(.next) == .move(3) && held.handle(.next) == .move(0), "tab wraps around")
    check(held.handle(.previous) == .move(3), "shift tab goes back")
    check(held.handle(.hover(2)) == .move(2) && held.handle(.hover(2)) == .none, "hovering selects, and only once")
    check(held.handle(.release) == .commit(2), "releasing the key switches to the selected window")

    var twice = SwitcherRules.Session()
    _ = twice.handle(.start(count: 3, backwards: false))
    check(twice.handle(.next) == .show(2), "a second tab shows the panel at once")
    check(twice.handle(.escape) == .cancel && twice.phase == .idle, "escape cancels")
    check(twice.handle(.release) == .none, "nothing happens after it ended")

    var back = SwitcherRules.Session()
    _ = back.handle(.start(count: 5, backwards: true))
    check(back.selection == 4, "shift with the key starts from the oldest window")
    var lone = SwitcherRules.Session()
    _ = lone.handle(.start(count: 1, backwards: false))
    check(lone.selection == 0 && lone.handle(.release) == .commit(0), "one window selects itself")
    var none = SwitcherRules.Session()
    check(none.handle(.start(count: 0, backwards: false)) == .none && none.phase == .idle, "no windows, no session")
    var clicked = SwitcherRules.Session()
    _ = clicked.handle(.start(count: 4, backwards: false)); _ = clicked.handle(.timer)
    check(clicked.handle(.click(3)) == .commit(3) && clicked.phase == .idle, "a click on a tile switches to it")
}
