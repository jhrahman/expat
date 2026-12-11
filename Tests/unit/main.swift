import Cocoa

var failures = 0
func check(_ condition: Bool, _ what: String) {
    print("\(condition ? "PASS" : "FAIL")  \(what)")
    if !condition { failures += 1 }
}

// The dev build's domain, which tests are free to reset.
let domain = "com.hoverfocus.app.dev"
let defaults = UserDefaults(suiteName: domain)!
defaults.removePersistentDomain(forName: domain)

let fresh = HoverFocusSettings(defaults: defaults)
let freshApp = AppSettings(defaults: defaults)
check(fresh.power.isOn && fresh.delay == .ms250 && !fresh.raiseOnFocus && !fresh.waitForRest, "hover focus defaults match 0.1.0")
check(freshApp.startHiddenAtLogin && freshApp.showMenuBarIcon && freshApp.showDockIcon, "app defaults match 0.1.0")

// Values written by 0.1.0 under its key names must still be read.
defaults.removePersistentDomain(forName: domain)
for (key, value) in ["enabled": false, "startHidden": false, "showMenuIcon": false, "showDockIcon": false, "raiseOnFocus": true] {
    defaults.set(value, forKey: key)
}
defaults.set(1000, forKey: "delayMs")
let old = HoverFocusSettings(defaults: defaults)
let oldApp = AppSettings(defaults: defaults)
check(!old.power.isOn && old.delay == .ms1000 && old.raiseOnFocus, "0.1.0 hover focus settings survive")
check(!oldApp.startHiddenAtLogin && !oldApp.showMenuBarIcon && !oldApp.showDockIcon, "0.1.0 app settings survive")

old.power.isOn = true
old.delay = .instant
check(defaults.bool(forKey: "enabled") && defaults.integer(forKey: "delayMs") == 0, "changes are saved under the same keys")

// Window Snap preferences
defaults.removePersistentDomain(forName: domain)
let snap = WindowSnapSettings(defaults: defaults)
check(!snap.power.isOn && snap.dwell == .ms100 && snap.showPreview && snap.restoreSize, "Window Snap is off by default")

// Coordinate conversion: a display to the left, and one above the primary
let primaryHeight: CGFloat = 1080
let left = CGRect(x: -1470, y: 124, width: 1470, height: 956)
check(ScreenGeometry.flipped(left, primaryHeight: primaryHeight) == CGRect(x: -1470, y: 0, width: 1470, height: 956),
      "display with negative x converts")
let above = CGRect(x: 0, y: 1080, width: 1920, height: 1080)
check(ScreenGeometry.flipped(above, primaryHeight: primaryHeight) == CGRect(x: 0, y: -1080, width: 1920, height: 1080),
      "display above the primary gets negative y")
check(ScreenGeometry.flipped(ScreenGeometry.flipped(left, primaryHeight: primaryHeight), primaryHeight: primaryHeight) == left,
      "conversion round-trips")

// Move, resize or neither
let window = CGRect(x: 100, y: 100, width: 600, height: 400)
check(SnapRules.change(from: window, to: window) == .none, "unchanged window (text selection, file drag)")
check(SnapRules.change(from: window, to: window.offsetBy(dx: 40, dy: -30)) == .moved, "title bar drag is a move")
check(SnapRules.change(from: window, to: CGRect(x: 100, y: 60, width: 600, height: 440)) == .resized, "top edge drag is a resize")

// Top zone
func display(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Display {
    let frame = CGRect(x: x, y: y, width: w, height: h)
    return Display(frame: frame, visible: frame)
}
let main = display(0, 0, 1920, 1080), side = display(-1470, 0, 1470, 956), top = display(0, -1080, 1920, 1080)
func zone(_ x: CGFloat, _ y: CGFloat, _ displays: [Display]) -> Display? { SnapRules.snapDisplay(at: CGPoint(x: x, y: y), displays: displays) }
check(zone(900, 0, [main, side]) == main && zone(-700, 3, [main, side]) == side, "top edge of each display snaps to it")
check(zone(900, 20, [main, side]) == nil, "below the zone does nothing")
check(zone(900, 1079, [main, side]) == nil, "bottom edge does nothing")
check(zone(900, 20, [main, top]) == main, "stacked displays get a taller zone")
check(zone(900, -1080, [main, top]) == top, "upper display's own top edge snaps")
check(zone(900, -5, [main, top]) == nil, "just above the shared edge belongs to the upper display, not its zone")

// Restoring after dragging away
let filled = CGRect(x: 0, y: 30, width: 1920, height: 996)
let back = SnapRules.restored(size: window.size, dragged: filled, pointer: CGPoint(x: 1000, y: 500), grab: CGPoint(x: 1440, y: 12))
check(back == CGRect(x: 550, y: 488, width: 600, height: 400), "old size returns with the title bar under the pointer")

// Dock Click preferences
let dock = DockClickSettings(defaults: defaults)
check(!dock.power.isOn && dock.mode == .all && dock.excluded.isEmpty, "Dock Click is off by default")

// Dock click decisions
func action(front: Bool = true, excluded: Bool = false, visible: Int = 1, full: Bool = false, ours: Int = 0) -> DockRules.Action {
    DockRules.action(isFrontmost: front, isExcluded: excluded, visibleWindows: visible, hasFullScreen: full, minimizedByUs: ours)
}
check(action() == .minimize, "active app with a window minimizes")
check(action(front: false) == .nothing && action(front: false, visible: 0, ours: 2) == .nothing, "inactive apps are left to the Dock")
check(action(visible: 0, ours: 2) == .restore, "restores what we minimized")
check(action(visible: 0) == .nothing, "windows minimized by someone else are left alone")
check(action(excluded: true) == .nothing && action(full: true) == .nothing, "excluded and full screen apps are left alone")

let here = CGPoint(x: 100, y: 100)
func plain(_ modifiers: NSEvent.ModifierFlags = [], held: TimeInterval = 0.1, to: CGPoint = CGPoint(x: 101, y: 102)) -> Bool {
    DockRules.isPlainClick(modifiers: modifiers, duration: held, from: here, to: to)
}
// Matching a Dock icon to the running app
let downloads = "/Users/someone/Downloads/Sublime Text.app"
check(DockRules.isSameApp(dockItem: "/Applications/Safari.app", running: "/Applications/Safari.app"), "same path is the same app")
check(DockRules.isSameApp(dockItem: downloads, running: "/private/var/folders/x/T/AppTranslocation/ABC/d/Sublime Text.app"),
      "an app run from Downloads (translocated) is recognised")
check(!DockRules.isSameApp(dockItem: downloads, running: "/private/var/folders/x/T/AppTranslocation/ABC/d/Other.app")
      && !DockRules.isSameApp(dockItem: downloads, running: "/Applications/Sublime Text.app"), "other apps and other copies are not")

// Focus that moved on while the pointer was on its way to the Dock
func still(_ left: TimeInterval = 1, key: TimeInterval = 60, clicked: Bool = false, uncovered: Bool = true) -> Bool {
    DockRules.stillActive(leftAgo: left, lastKeyAgo: key, clickedElsewhere: clicked, uncovered: uncovered)
}
check(still(), "an app left behind a moment ago still counts as active")
check(!still(4), "not after a few seconds")
check(!still(key: 0.5), "not after a key press such as Command-Tab")
check(!still(clicked: true) && !still(uncovered: false), "not after clicking elsewhere, or once it is covered")
check(DockRules.wasInUse(frontFor: 10, clickedSince: false) && DockRules.wasInUse(frontFor: 0.4, clickedSince: true)
      && !DockRules.wasInUse(frontFor: 0.4, clickedSince: false), "a window only passed over is not remembered")

check(DockRules.mayBeInDock(CGPoint(x: 900, y: 1079), displays: [main, side]) && DockRules.mayBeInDock(CGPoint(x: 10, y: 500), displays: [main])
      && DockRules.mayBeInDock(CGPoint(x: 1919, y: 500), displays: [main]), "bottom and side clicks are checked against the Dock")
check(!DockRules.mayBeInDock(CGPoint(x: 900, y: 400), displays: [main, side]), "clicks in the middle cost nothing")
check(plain(), "an ordinary click counts")
check(!plain(.command) && !plain(.option) && !plain(.control) && !plain(.shift), "modified clicks are ignored")
check(!plain(held: 0.6), "long presses are ignored")
check(!plain(to: CGPoint(x: 140, y: 100)), "icon drags are ignored")

// Scrolling preferences
defaults.removePersistentDomain(forName: domain)
let scroll = ScrollSettings(defaults: defaults)
check(!scroll.power.isOn && scroll.config == ScrollConfig(), "Scrolling is off by default, with the stated defaults")
var seen: ScrollConfig?
scroll.onChange = { seen = $0 }
scroll.config.speed = 5
scroll.config.reverseVertical = true
scroll.config.fastKey = .control
check(seen == scroll.config && ScrollSettings(defaults: defaults).config == scroll.config, "changes apply at once and are saved")
scroll.resetFeel()
check(scroll.config.speed == 2.4 && scroll.config.reverseVertical && scroll.config.fastKey == .control,
      "reset restores Step, Speed and Duration only")
defaults.set(999.0, forKey: "scroll.speed")
check(ScrollSettings(defaults: defaults).config.speed == 10, "out of range values are clamped")

// Which device sent it
check(ScrollRules.device(isContinuous: false, scrollPhase: 0, momentumPhase: 0) == .wheel, "a notched wheel")
check(ScrollRules.device(isContinuous: true, scrollPhase: 0, momentumPhase: 0) == .smoothWheel, "a wheel driver that already smooths")
check(ScrollRules.device(isContinuous: true, scrollPhase: 2, momentumPhase: 0) == .trackpad
      && ScrollRules.device(isContinuous: true, scrollPhase: 0, momentumPhase: 2) == .trackpad, "trackpad gesture and momentum")

// Direction and keys
let down = CGVector(dx: 0, dy: -10)
check(ScrollRules.reversed(down, horizontal: false, vertical: true) == CGVector(dx: 0, dy: 10), "vertical reverse")
check(ScrollRules.reversed(down, horizontal: true, vertical: false) == down, "horizontal reverse leaves vertical alone")
check(ScrollRules.turned(down, horizontal: true) == CGVector(dx: -10, dy: 0), "sideways key turns the axis")
check(ScrollRules.turned(CGVector(dx: -10, dy: 0), horizontal: true) == CGVector(dx: -10, dy: 0), "already sideways stays")
check(ScrollRules.Key.option.isHeld([.maskAlternate, .maskShift]) && !ScrollRules.Key.command.isHeld(.maskShift)
      && !ScrollRules.Key.none.isHeld([.maskShift]), "keys are read from the event flags")

// Distance and glide
check(ScrollRules.distance(10, step: 20, speed: 2, fast: false) == 40, "a small notch is raised to the step")
check(ScrollRules.distance(-30, step: 20, speed: 2, fast: false) == -60, "a large one keeps its size and sign")
check(ScrollRules.distance(10, step: 20, speed: 2, fast: true) == 160 && ScrollRules.distance(0, step: 20, speed: 2, fast: true) == 0,
      "the faster key multiplies, and nothing stays nothing")

func run(_ distance: CGVector, duration: Double, fps: Double = 60) -> (total: Int, frames: Int, first: Int) {
    var glide = ScrollRules.Glide()
    glide.add(distance)
    var total = 0, frames = 0, first = 0
    while !glide.isFinished && frames < 1000 {
        let step = glide.frame(elapsed: 1 / fps, timeConstant: ScrollRules.timeConstant(duration: duration))
        total += step.y
        if frames == 0 { first = step.y }
        frames += 1
    }
    return (total, frames, first)
}
check(run(CGVector(dx: 0, dy: 48), duration: 3.4).total == 48 && run(CGVector(dx: 0, dy: -237), duration: 3.4).total == -237,
      "a glide covers exactly the distance asked")
check(run(CGVector(dx: 0, dy: 200), duration: 5).frames > run(CGVector(dx: 0, dy: 200), duration: 1).frames * 3, "duration lengthens the glide")
check(run(CGVector(dx: 0, dy: 200), duration: 3.4, fps: 120).total == 200, "the same distance on a 120 Hz display")
check(run(CGVector(dx: 0, dy: 3), duration: 5).total == 3, "tiny distances are not lost to rounding")
var tail = ScrollRules.Glide()
tail.add(CGVector(dx: 0, dy: 90))
var empty = 0, count = 0
while !tail.isFinished && count < 1000 {
    if tail.frame(elapsed: 1.0 / 120, timeConstant: ScrollRules.timeConstant(duration: 5)).y == 0 { empty += 1 }
    count += 1
}
check(empty == 0, "every frame of a glide moves, so the stop does not stutter")

var turning = ScrollRules.Glide()
turning.add(CGVector(dx: 0, dy: 100))
turning.add(CGVector(dx: 0, dy: -40))
check(turning.remaining.dy == -40, "turning round takes effect at once")

defaults.removePersistentDomain(forName: domain)
exit(failures == 0 ? 0 : 1)
