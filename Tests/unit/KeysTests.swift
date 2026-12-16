import Foundation

func keysTests() {
    let all = KeysRules.FinderOptions(cut: true, returnOpens: true, f2Renames: true, deleteTrashes: true)
    func action(_ key: Int, _ character: String, _ mods: KeysRules.Mods = [], _ options: KeysRules.FinderOptions = all) -> KeysRules.Finder? {
        KeysRules.finderAction(keyCode: key, character: character, mods: mods, options: options)
    }
    check(action(7, "x", [.command]) == .cut && action(9, "v", [.command]) == .paste, "⌘X and ⌘V are cut and paste")
    check(action(7, "x", [.command, .shift]) == nil && action(7, "x", [.command, .option]) == nil, "extra modifiers leave the key alone")
    check(action(0, "x", [.command], KeysRules.FinderOptions(cut: false)) == nil, "with cut off, ⌘X is left alone")
    check(action(7, "ч", [.command]) == nil, "another letter is left alone")
    check(action(36, "\r") == .open && action(76, "\r") == .open, "Return and Enter open when asked to")
    check(action(36, "\r", [], KeysRules.FinderOptions(cut: true)) == nil, "Return is left alone by default")
    check(action(120, "") == .rename && action(51, "") == .trash, "F2 renames and Delete trashes when asked to")
    check(action(36, "\r", [.shift]) == nil && action(51, "", [.command]) == nil, "Return and Delete with modifiers are left alone")
    check(!KeysRules.FinderOptions(cut: false).any && KeysRules.FinderOptions().any, "the options say whether anything is on")

    check(KeysRules.isTextRole(role: "AXTextField", subrole: nil) && KeysRules.isTextRole(role: "AXGroup", subrole: "AXSearchField"), "text fields are text")
    check(!KeysRules.isTextRole(role: "AXList", subrole: nil) && !KeysRules.isTextRole(role: nil, subrole: nil), "a file list is not text")
    check(KeysRules.cutIsPending(mark: 41, pasteboardCount: 41) && !KeysRules.cutIsPending(mark: 41, pasteboardCount: 42) && !KeysRules.cutIsPending(mark: nil, pasteboardCount: 0),
          "a cut lasts until something else is copied")

    check(KeysRules.isQuit(character: "q", mods: [.command]) && !KeysRules.isQuit(character: "q", mods: [.command, .option]) && !KeysRules.isQuit(character: "w", mods: [.command]),
          "only a plain ⌘Q is a quit")

    var hold = KeysRules.QuitGuard()
    check(hold.press(pid: 7, now: 0, mode: .hold, isRepeat: false) == .startHold && hold.holding, "a hold starts on the first press")
    check(hold.press(pid: 7, now: 0.1, mode: .hold, isRepeat: true) == .swallow && hold.press(pid: 7, now: 0.2, mode: .hold, isRepeat: false) == .swallow, "repeats do not start another")
    check(hold.release() == .cancelHold && !hold.holding, "letting go early cancels")
    check(hold.holdElapsed() == .pass, "a timer from a cancelled hold does nothing")
    _ = hold.press(pid: 7, now: 5, mode: .hold, isRepeat: false)
    check(hold.holdElapsed() == .quit && !hold.holding, "holding long enough quits")
    check(hold.release() == .pass, "letting go after the quit is nothing")

    var twice = KeysRules.QuitGuard()
    check(twice.press(pid: 7, now: 0, mode: .twice, isRepeat: false) == .askAgain, "the first press asks to be repeated")
    check(twice.press(pid: 7, now: 0.5, mode: .twice, isRepeat: false) == .pass, "a second press in time goes through")
    check(twice.press(pid: 7, now: 0.8, mode: .twice, isRepeat: false) == .askAgain, "and the count starts over")
    check(twice.press(pid: 7, now: 2.5, mode: .twice, isRepeat: false) == .askAgain, "too late counts as a first press")
    check(twice.press(pid: 8, now: 2.8, mode: .twice, isRepeat: false) == .askAgain, "another app's press does not count")
    _ = twice.press(pid: 8, now: 3.0, mode: .twice, isRepeat: false)
    twice.reset()
    check(twice.press(pid: 8, now: 3.1, mode: .twice, isRepeat: false) == .askAgain, "switching app starts over")
}
