# CLAUDE.md

Guidance for Claude Code when working in this repository.

## Project

Expat (called HoverFocus in 0.1.0) is a macOS menu bar utility that adds Windows behaviours: Hover Focus (focus follows the mouse without changing the stacking order), Window Snap (drag to the top to fill a display), Dock Click (click the active app's Dock icon to minimize), Scrolling (smooth wheel scrolling and reverse direction) Taskbar (a window bar on each screen without the Dock), Quit on Close and Keep Awake, plus seven tools: Network, System, Volume Mixer, Displays, Color Picker, Cleaner and Uninstaller, and in-app updates. Swift, SwiftUI for the settings window and menu bar panel, AppKit and the Accessibility API for window control. No third-party dependencies. Network access only for the update check (GitHub) and speed tests the user starts (Cloudflare's speed.cloudflare.com, or Apple's `networkQuality`).

- Repo: https://github.com/jhrahman/expat (branch `main`)
- Bundle ID: `com.hoverfocus.app` (kept from HoverFocus so settings survive; never change it or the existing preference keys)
- Version: 0.4.5 (see `CHANGELOG.md`). Never touch the folders of earlier versions in `App Versions/`.
- Minimum macOS: 13 (needed for `SMAppService`). Universal binary: arm64 and x86_64.
- License: MIT

## Commands

```sh
./build.sh                 # builds build/Expat.app (universal, ad-hoc signed), build/Expat.dmg,
                           # plus a versioned copy in "App Versions/Expat vX.Y.Z/"
./build.sh dev             # only build/dev/Expat Dev.app (com.hoverfocus.app.dev), for testing
./test.sh                  # unit tests and offscreen drawing of the Taskbar and menu bar items; no permissions or mouse needed
./headless.sh              # services against fixtures and probes, UI rendered offscreen, smoke test; run after every change
./displays-live.sh         # live checks on the external monitor; records and restores the screens
./Tools/gen_search.sh      # writes build/gen/SearchIndex.swift for the settings search; build.sh, test.sh and headless.sh run it
./Tools/make_signing_cert.sh  # once: the release certificate, in its own keychain in .signing/ (ignored, back it up)
./e2e.sh                   # end-to-end tests against the dev build; ask the user before running
# Icon masters are in Expat-icons/ (local, ignored). The app carries 64 px copies of the tab icons.
./Tools/make_icns.sh       # regenerates Resources/AppIcon.icns and AppIcon.png from Tools/make_icon.swift
```

There is no Xcode project or SwiftPM package. `build.sh` calls `swiftc` once per architecture, then `lipo`.

Install a build for manual testing:

```sh
pkill -x Expat; rm -rf /Applications/Expat.app && cp -R build/Expat.app /Applications/ && open /Applications/Expat.app
```

Every rebuild changes the ad-hoc signature, so macOS drops the Accessibility grant. The user has to remove and re-add the app under Privacy & Security, Accessibility. Say so after each install.

`App Versions/` keeps one folder per version, each with `Expat vX.Y.Z.app`, `.dmg` and `.zip`. Rebuilding replaces only the current version's files, so bump `VERSION` before building a new release. Never delete older version folders.

## Architecture

All source is under `Sources/Expat/` (file names must be unique across folders):

| Folder | Contents |
| --- | --- |
| `App/` | `main`, `AppDelegate` (menu bar, settings window, Dock and menu bar visibility), `MenuPanel` and `PanelView`, `SettingsView` (shell, page header, size classes), `SettingsNavigation` (sidebar and icon rail), `SettingsSearchView` (field and results), `SettingsSearch` and `SearchExtras` (index assembly and hand-written keywords), `SettingsTransfer` and `SettingsTransferRules` (export and import), `GeneralView`, `LoginItem`, `MoveToApplications`, `RenderMode` (dev only) |
| `App/Updates/` | `UpdateRules` (pure), `UpdateInstaller` (verify and swap), `Updater` (daily check), `UpdatesView` |
| `Core/` | `Utility` protocol and `UtilitySwitch`, `Registry`, `EventHub` (the one global mouse monitor), `EventTap` (a modifying tap on its own thread, for utilities that must change events), `AppSettings`, `AccessibilityPermission`, `WindowTracker` (all app windows, event driven, only while subscribed), `ReservedSpace` (strips of a display that window filling stays clear of), `RecentFocus` (what still counts as focused after the pointer travelled), `FocusHandoff` (keeps minimizing from rearranging other windows), `AXWindow` (move and resize other apps' windows), `ScreenGeometry` (display frames in CG coordinates), `WindowDetector` (window under the cursor, ignores system UI), `SkyLight` (private calls loaded with `dlsym`), `SettingsRouter` (open a settings tab or the panel), `HotKey` (Carbon global shortcuts, no permission), `WindowFocus` (bring one window forward, shared by the Taskbar and the switcher), `AudioTap`, `AudioDSP` (look-ahead limiter), `AudioSystem`, `AudioPermission`, `AudioOutput`, `OutputGain`, `Log` (opt-in) |
| `DesignSystem/` | `Theme` (brand colors, image loading), `Components` (card, row, switch, toast), `SizeClass` (settings window size classes and environment values), `SearchRules` (pure, timed in unit tests), `SearchModel`, `KeyHint` (a message that never takes focus), `KeyCap`, `Panel`, `Graphs`, `MenuBarReadout` (a utility's own menu bar item), `OnScreen` (run only while visible), brand icons |
| `Utilities/WindowSnap/` | `SnapRules` (drag decisions) and `SnapLayout` (layouts, zones across displays, the arrow table; both pure and unit tested), `WindowSnapper` (drag tracking, shortcuts and the shared "previous frame" memory on the `hoverfocus.snap` queue), `GreenButton` (its own tap), `SnapPreview`, `SnapGlow`, `SnapMap` (the page's map of the displays), settings and view |
| `Utilities/WindowSwitcher/` (shown as "Switcher") | `SwitcherRules` (pure: order, filter, the session state machine), `WindowSwitcher` (key tap, session, commits through `WindowFocus`), `SwitcherPanel` (AppKit tiles, drawn offscreen by `Tests/render`), settings and view |
| `Utilities/Keys/` | `KeysRules` (pure: Finder keys, Quit Guard), `KeyHandler` (one key tap), settings and view |
| `Utilities/DockClick/` | `DockRules` (pure decisions, unit tested), `DockItem` (which Dock icon is at a point), `DockClicker` (on the `hoverfocus.dock` queue), settings and view |
| `Utilities/Scrolling/` | `ScrollRules` (pure decisions and the glide, unit tested), `Scroller` (event tap handling and `CVDisplayLink` animation), settings and view |
| `Utilities/Taskbar/` | `TaskbarRules` (pure, unit tested), `TaskbarController`, `TaskbarPanel`, `TaskbarBarView` (plain AppKit, drawn offscreen by `Tests/render`), settings and view |
| `Utilities/QuitOnClose/` | `QuitRules` (pure), `QuitWatcher` (on the `expat.quit` queue), settings and view |
| `Utilities/NetworkMonitor/` | `NetworkRules` (pure), `NetworkReader`, `NetworkModel`, `NetworkBarImage`, panel, settings and view |
| `Utilities/SystemMonitor/` | `SystemRules` (pure), `SMC`, `SystemReader`, `SystemModel`, `SystemBarImage`, panel, settings and view |
| `Utilities/Displays/` | `DisplayRules` (pure: DDC, keys, dimming, modes), `DisplayHardware` (protocol; tests fake it), `SystemDisplays`, `DisplayModel` (HiDPI, confirm or revert), keys, overlays, `MonitorSound`, `TextWeight`, views |
| `Utilities/KeepAwake/` | `KeepAwakeRules` (pure), `KeepAwake` (power assertions), `LidGuard` (`pmset` as administrator with a watcher that restores it), settings and views |
| `Utilities/VolumeMixer/` | `MixerRules` (pure), `AudioSystem`, `AudioPermission`, `AudioTap` (process tap plus private aggregate device), `MixerModel`, views. Needs macOS 14.2 |
| `Utilities/ColorPicker/` | `ColorRules` (pure), `ColorPickerModel` (`NSColorSampler`), settings and views |
| `Utilities/Cleaner/` | `CleanerRules` (pure), `Cleaner` (folders injectable), `CleanerModel` (schedule), settings and view |
| `Utilities/Uninstaller/` | `UninstallRules` (pure), `Uninstaller` (scan and move to Trash, folders injectable), `UninstallerModel`, view |
| `Utilities/HoverFocus/` | `HoverFocusUtility`, its settings and view, `HoverMonitor` (30 ms throttle plus trailing evaluation, delay timer), `WindowFocuser` (stale-request cancellation, key-window tracking, AX fallback), `SelfRaisingApps` |

**Every utility is independent, including future ones.** Each works the same whether the others are on or off, and turning one on must never break another. Utilities never use each other's code, settings or state; anything two of them need goes in `Core/`. If one utility's effect on the system (such as moving focus) confuses another, fix it inside the confused utility, by reading what macOS reports, not by asking about the other utility or requiring one of its settings. `./test.sh` fails if a utility does not compile without the others.

### How to add a utility

1. Create `Sources/Expat/Utilities/<Name>/` with a class conforming to `Utility`, its settings view, and its icon as a 64 px PNG (dark rounded tile, frosted grey shapes, one glowing blue accent; `build.sh` copies it into the app).
2. Add one line to `Core/Registry.swift`.

The sidebar, page header and on/off switch, panel tile (or `panelRow`, `panelTab`), start/stop and reset are generated from the registry. Do not edit `AppDelegate`, the sidebar or the menu for it. Prefix new preference keys with the utility `id`, subscribe to mouse events through `EventHub`, make `start()` safe to call twice, add a headless suite in `Tests/headless/` (and its sources in `headless.sh` and `test.sh`), and add an end-to-end case for it running together with the others.

The two monitors read only while something shows the figures (`onScreen`) or their menu bar item or background history is on. Their timers are the one exception to the no-polling rule.

Performance rule: the app must stay super lightweight (about 8 MB in the background, around 1 MB per architecture) and use no CPU while the mouse is idle. Use event-driven code and one-shot timers. Do not add polling. Do Accessibility work only when it can matter (not on every click or move), and free what is rarely used, such as the settings window.

## Behaviours verified on macOS 26

These came out of experiments, not documentation. Check them again before building on them.

- `AXRaise` on a background app's window returns success and does nothing. Any design that tries to restore stacking order by re-raising windows will fail.
- Activating an app with `AXFrontmost` raises all of its windows. That is why the hover path avoids it.
- Focus without raise needs `_SLPSSetFrontProcessWithOptions` plus a synthetic make-key event record (`SLPSPostEventRecordTo`). Without the make-key record, AppKit apps swallow the first click.
- When switching between two windows of the same app, a resign-key record must be sent to the old window, then about 10 ms later a become-key record to the new one. Chromium needs the gap.
- Chromium and Electron apps report the focused window late through AX, so `WindowFocuser` tracks the key window itself (last focused or clicked window).
- Java apps (IntelliJ and other JetBrains IDEs) raise their window when made key, but accept the first click on an inactive window anyway. They are only activated, never made key.
- Popups (Chrome's extensions menu and download bubble, tooltips) are separate layer-0 windows of the same app, but are not in the app's AX window list as `AXStandardWindow`. Moving focus to one, or away from the window that owns it, makes the app close the popup. `WindowFocuser` only focuses windows found by exact window ID with a standard, dialog or floating subrole, and does nothing while a popup of the active app holds focus.
- macOS menu bar tiling is `EnableTopTilingByEdgeDrag` in `com.apple.WindowManager`, and takes effect without a logout. Window Snap still fills correctly with it on.
- The pointer sometimes appears in the window list as a Window Server window at the cursor level, often just after crossing displays. `WindowDetector` must skip that level.
- The Dock keeps an invisible window covering each display at layer 20. `WindowDetector` must skip full-display overlays, or hover focus never fires on that display.
- `AppKit` calls such as raising our own windows must happen on the main thread. Never send AX actions to the app's own windows from the focus queue.
- While a window is dragged by its title bar, AX reports its new position quickly enough to tell a move (position changes) from a resize or an in-window drag, using global left down, dragged and up monitors. No event tap is needed.
- `AXSize` can be set while the user is still dragging a window, which is how Window Snap restores the old size.
- Global mouse monitors see clicks on the Dock, and `AXUIElementCopyElementAtPosition` on the Dock process gives the `AXApplicationDockItem` and its `AXURL`, also with magnification on.
- Setting `AXMinimized` on mouse up was not undone by the Dock's handling of the same click, tested with an AppKit app at 0, 50 and 150 ms after. `DockClicker` waits 20 ms, then checks once after 400 ms that nothing brought a window back.
- A downloaded app that was never moved runs from an `AppTranslocation` path while its Dock item keeps the original one, so match by folder name there (`DockRules.isSameApp`).
- While an app is animating a minimize or restore it does not answer Accessibility queries (the window list comes back empty), and a request made then can be dropped. `DockClicker` remembers what was asked and checks again afterwards.
- Never re-enable an event tap after Accessibility access is revoked: it can freeze input.
- macOS plays minimize animations one at a time (about 250 ms each, with `AXMinimized` turning true only at the end), so minimize the front window first.
- A minimized window no longer reports the `AXStandardWindow` subrole, so `AXWindow.standardWindows` keeps minimized ones by `AXMinimized`.
- A notched wheel sends `scrollWheelEventIsContinuous` 0 with no phase; trackpads and Magic Mouse always carry a scroll or momentum phase. Brand makes no difference.
- Posted pixel-unit scroll events are honoured by AppKit, Chrome and Java (the JetBrains Runtime accumulates them).
- A glide needs at least one point per frame, or its tail emits events several frames apart and the stop stutters.
- Mos and similar tools rewrite the same events. Never copy code from Mos: it is CC BY-NC.
- With "Prefer tabs: Always" in System Settings (the user has it), an app's windows merge into tab groups. Probe apps set `NSWindow.allowsAutomaticWindowTabbing = false`.
- A cached "focused window" goes stale: apps do not answer while animating, and Electron apps report late. Anything that acts on focus (the Taskbar's click) must ask at that moment.
- Icon files can carry different artwork for small sizes (Postman's is a grey head on black). Draw app icons from the large representation, as the Dock does (`DockIcon`).
- An animation that retargets a window must also carry its fade to the end, or it stays see-through.
- Minimizing a window of the active app makes macOS focus and raise another of its windows, on any screen. Hand focus (without raising) to the next window first (`FocusHandoff.beforeMinimizing`).
- A Dock click makes macOS raise all of the app's windows on every screen before Expat acts. Record the order at mouse down and put the other screens back (`FocusHandoff.putBack`).
- A side Dock goes to the outermost display on that side, not the main one.

The private calls are looked up at runtime. If a symbol is missing, `SkyLight.isAvailable` is false and the app falls back to the public AX path. Keep that fallback working.

## Testing

Display changes: the MacBook's own screen is only ever read. Live changes go to the external monitor through `./displays-live.sh`, only while the Mac is idle. Never send input switching, power or reset commands to it.

After every change run `./test.sh` and `./headless.sh`, and look at the renders in `build/headless/render` and `build/render`. Do not move the pointer, type or take focus while the owner is using the Mac. Run `./e2e.sh` only when the owner says they are away. Report what the headless tests cannot cover (real clicks and the pointer behaviours) as untested.

Test on the real machine, which has an external 1920x1080 main display and a MacBook display to its left.

`./e2e.sh` runs the end-to-end suite (`Tests/e2e/`) against the dev build, using its own probe apps. It takes over the mouse, and closes the installed Expat (and Mos, agreed with the user) until it finishes, so ask before starting a test session. Once approved, fix and rerun failed cases (and the final regression run) without asking again. It aborts if the user moves the mouse. A SKIP line means untested, so report it as such. Failure screenshots and logs are in `build/e2e/`. Add a case for every new behaviour. `./e2e.sh matrix` (Dock side, auto-hide, magnification, native tiling, stacked displays) only runs when asked for; it saves settings first, and `./e2e.sh restore` recovers them after a crash.

Anything in Expat that changes windows on its own, without the user acting on that window (like the Taskbar keeping windows above it), must be limited to probe apps in the dev build (`#if DEV`). Otherwise a test run rearranges the user's windows.

Never run a copy of an installed app in a test. Self-updating apps register the copy with their updater (a copied Chrome and VS Code did exactly that). Start the installed executable with a temporary profile, and do not click its Dock icon.

The dev build (`#if DEV`) skips the Move to Applications prompt, logs to `~/Library/Logs/ExpatDev.log`, and does not need its own Accessibility grant when run from the VS Code terminal. That also means it inherits Input Monitoring and Screen Recording, so it cannot prove that Accessibility is the only permission needed. Check that on the installed release before shipping.

For manual investigation:

1. Build and install into `/Applications`, then run that binary directly from a shell that already has Accessibility permission (the VS Code integrated terminal does). It inherits that permission, so no re-grant is needed.
2. Drive the mouse with `CGEvent` posts and read window order with `CGWindowListCopyWindowInfo`.
3. For first-click behaviour, write a small probe app whose view logs every `mouseDown`. A click that only activates the window is not logged, so a missing line means the click was lost. Test the same app across two displays, different apps, and a Java app using the JBR `java` binary.
4. Enable the log: `defaults write com.hoverfocus.app debug -bool true`, then read `~/Library/Logs/Expat.log`.
5. Crash reports are in `~/Library/Logs/DiagnosticReports/Expat-*.ips`.

Run the installed copy, not `build/Expat.app`: outside Applications the app blocks on its "Move to Applications" prompt and never starts monitoring, which makes tests look like they pass. In zsh, quote or use `${=var}` when passing "x y" coordinate pairs to the harness.

Do not click inside the user's real apps. The only exception is a click the user has asked for as part of a test (for example opening a Chrome popup). Use probe windows for clicks.

## Behaviours verified for 0.4.1

- A DDC read (`IOAVServiceReadI2C`) can block for ever. Every call runs through `DisplayRules.within`.
- The owner's monitor (about 22 inch, 1920x1080) answers no DDC reads, with or without BetterDisplay, and reports the wrong physical size (60 x 34 cm). Displays code must work for any monitor and never rely on the reported size.
- The public calls cannot select a hidden sharp mode again (error 1000); the window server's call can. Provisional changes are `.forAppOnly` and undone with `CGRestorePermanentDisplayConfiguration`. Never use `.forSession` in tests or diagnostics.
- HiDPI uses the window server's own mode list (`CGSGetNumberOfDisplayModes`, `CGSGetDisplayModeDescriptionOfLength`, `CGSConfigureDisplayMode`), which holds sharp modes the public list hides. Switching keeps the monitor's signal (`DPTimingModeId`) unchanged.
- Do not use a virtual display mirrored by the monitor for HiDPI: it was tried, and the owner could not use the mouse normally with it.
- After a resolution change the menu bar and anything hung from it move; `MenuPanel.follow` puts the panel back and keeps the pointer on it.
- `BetterDisplay set -displayID=N -hiDPI=on|off` and `-resolution=WxH` work from the command line, and are the guard's last resort.
- `IFMIB_IFDATA` gives full 64-bit interface counters to an ordinary process.
- IOReport "Energy Model" and performance states read without root; cores are listed efficiency first.

- Interface byte counters read by an ordinary process (`NET_RT_IFLIST2`) are cut to 32 bits and rounded; `netstat -ib` has the full ones.
- `networkQuality -c` can report `error_code` -1200 next to good figures.
- SMC temperatures (`Tp`/`Te`, `Tg`, `TB`) and power (`PSTR`) read without root on an M5.
- `AppleSmartBattery` `Temperature` is in tenths of a kelvin.
- Mouse movement goes to the active app only, so a global monitor hears nothing while Expat is active. The menu bar panel is a non-activating `NSPanel` for that reason; never call `NSApp.activate` for it.
- Memory (dev build): about 14 MB idle, 16 MB with both menu bar items, about 30 to 36 MB after the panel or settings window has been used (0.4.0: 11 MB idle, 28 MB after its settings window). Both monitor items together cost 1 to 2% of one core. Views load other apps' icons through `AppIconImage`.
- While the screen is locked, `AXWindows` returns the application element instead of windows. `AXWindow.listed` reports that as not answering.
- `kAudioProcessPropertyIsRunningOutput` sends no change notifications; `IsRunning` does.
- Process taps need "System Audio Recording". `AudioDeviceStart` on a tapped device blocks until macOS's prompt is answered, so build taps off the main thread. A tool run from the terminal is attributed to VS Code and raises that prompt for it: do not create taps in tests unless the permission is already granted.
- Offscreen `cacheDisplay` of a hosting view renders SwiftUI well enough to review (switches look inactive).

## Behaviours verified for 0.4.2

- `enableDither` on the `IOMobileFramebufferShim` of the active DisplayPort monitor reads and writes; the filter (`external` and a non-empty `Transport`) skips the spare external port. Expat's switch reaches the chip, and `setDithering` reads the value back (`DitherResult`).
- The monitor's signal is 8 bit RGB at full range here (`ColorElements`: `PixelEncoding` 0, `DynamicRange` 0), so no signal format check is offered.
- Views must not call ColorSync, MonitorPanel or `NSWorkspace` in `body`: `DisplayModel` caches profiles, the active profile, rotation and rival tools, refreshed on screen changes. Network interface names are cached the same way.
- A profile change replaces the display's color curve, so `SystemDisplays.originals` is dropped (`profileApplied`) and tone is applied again. ColorSync calls run on the `expat.profile` queue.
- Data usage comes from the kernel's 64 bit counters read at checkpoints (ticks that already run, sleep, network change, quit, midnight, hourly), never a timer of its own; `NetworkUsage.delta` counts a counter that went backwards from zero and a new interface from its second reading. The ledger is `~/Library/Application Support/Expat/network-usage.json` (`Expat Dev` for the dev build).
- `./e2e.sh tools` opens the Network, Displays and Uninstaller pages with the other utilities on. The 0.4.2 headed run (all suites): 143 passed, 8 skipped (cases not written yet).
- The Cloudflare test uses `/meta`, `/__down?bytes=` and `/__up`. Tests run it against a `URLProtocol` stub (`SpeedStub`), never the internet, except Apple's test in `NetworkSuite`.

## Behaviours verified for 0.4.3

The 0.4.3 headed run (every suite except the matrix): 167 passed, 12 skipped (cases not written yet, or needing a real Finder, Chrome or a person).

- An `EventTap` handler swallows an event by returning nil. A closure written `self?.handle(type, event) ?? event` turns that nil back into the event, so nothing is ever swallowed. Write `guard let self else { return event }; return self.handle(...)`. This hid in the Displays keys, the green button, the Switcher and Keyboard until the e2e run showed ⌘Q still quitting.
- Swallowing the down and the up of a click on a window's green button in a session tap stops macOS going full screen, also when the tap asks Accessibility what is under the pointer first. It takes about 20 ms. Option is let through.
- A global hot key (Carbon `RegisterEventHotKey`) only fires for a synthetic arrow key if the event carries the function and numeric pad flags a real arrow key has. The e2e driver adds them (`KeyDriver`).
- macOS 26 has its own edge tiling (`EnableTilingByEdgeDrag`, on by default here) that acts on the same drags as Window Snap. `e2e.sh` switches it and the menu bar one off for a run and restores them through `.e2e-restore.sh`. The Window Snap page warns about both.
- A window against the top of its display cannot follow the pointer up, so it reports no move and a drag of it never snapped. A drag that began in its title bar and went 8 pt counts as a move (`SnapRules.isPinnedToTop`).
- Expat's own outline and glow panels (levels floating and floating + 1) never take the mouse. `WindowDetector.window(at:clickThroughOutlines:)` looks through them: otherwise a click in the half second after a snap was taken for a click on Expat.
- Window Snap zones: 6 pt deep where the pointer stops, 48 pt where another display touches that edge (a swipe carries the pointer across, so 30 was too thin) (checked per edge, over the range the displays share), corners 36 pt along the top and `max(60, 12% of height)` along the sides. Top corners win over top fill. Checked on the owner's two displays.
- Arrow shortcuts (halves, fill, restore, quarters, next display with and without shift) and the green button (fill, restore, Option for macOS) work on probe windows.
- Window Switcher: a quick tap goes to the last window, holding shows the panel, Esc cancels, and it is inert when off. Keyboard: a short ⌘Q does not quit, a held one quits through `NSRunningApplication.terminate()`, letting go early cancels.
- `./headless.sh` idle: about 0 s of processor time in 20 s, 14 MB (15 MB with both menu bar items). The settings window costs about 4 MB more than in 0.4.2 on its first layout (`ExpatDev --measure`; the page by page totals there are inflated in both). The release arm64 binary grew by about 317 KB, and `build.sh` now compiles with `-wmo`, which makes it smaller than 0.4.2's.

Not checked: Finder cut and paste, Return, F2 and Delete in a real Finder; ⌃ Tab; the Switcher with windows on two displays or minimized; press twice for ⌘Q; ⌘ Tab is not offered because whether a session tap can take it from macOS has not been tried. The settings window memory with the installed release was not measured.

## Behaviours verified for 0.4.4

The 0.4.4 headed run (every suite except the matrix): 169 passed, 12 skipped (same cases as 0.4.3).

- A wheel glide must end when the pointer moves, not only when it reaches another window: the settings sidebar and page are one window. `ScrollRules.shouldCancel` (12 pt drift). Asking the window server for the window under the pointer on every notch and frame made the glide stutter.
- A settings page must not observe a model that changes every tick: it redraws every control. Network and System pages keep the model unobserved and only their preview and interface list watch it.
- Switcher previews need Screen Recording (`CGPreflightScreenCaptureAccess`). macOS 14+ uses ScreenCaptureKit one window at a time; macOS 13 looks up `CGWindowListCreateImage` with `dlsym`. Not verified with real permission: the dev build inherits it from the terminal.
- Updates: checks every 12 h, a notice at most every 11 h (`UpdateRules.noticeGap`), progress from `URLSessionDownloadDelegate`, the file is moved out of the delegate before the installer runs.
- Not measured: how the wheel feels in the settings window (no hitch measurement was built).

## Behaviours verified for 0.4.5

The 0.4.5 headed run (every suite except the matrix): 172 passed, 12 skipped (same cases as 0.4.3).

- A window flush with the menu bar is taken as dragged on an upward push (`SnapRules.pinnedDrag`), but that is only a guess until it moves: nothing is resized before then, and a pointer more than 64 pt sideways or down with the window still in place gets no outline and no snap. Without this, pulling a browser tab to another display snapped the window it came from.
- macOS holds a window at a screen edge until the pointer has gone about 33 to 40 pt, sideways or down (a half-width window flush left). Never read a small drag with no movement as "not a window drag".
- A real browser tab drag has not been run: the e2e probe (`tabs` kind) stands in for the tab strip.

## Conventions

- Swift 5 language mode (`-swift-version 5`), deployment target `macos13.0`.
- Match the surrounding code: small files, short comments that explain why, no unused abstractions.
- Keep AX and SkyLight work off the main thread, on the `hoverfocus.focus` queue in `WindowFocuser`.
- New user-facing settings go through `AppSettings` or the utility's own settings class, get a `SettingRow` in its view, and flash a confirmation with `Toast`. Existing preference keys must not be renamed.
- Documentation, comments and UI copy: plain, natural wording. No em dashes or en dashes, no marketing filler.
- Update `README.md` and `user-guide.md` when behaviour, requirements or settings change, and add every user-visible change to `CHANGELOG.md`.

## Git

- Work on `main` unless told otherwise. Commit only when asked. Every commit is authored as jhrahman, with no co-author or tool attribution lines.
- `build/`, `App Versions/`, `Expat-handoff/`, `.DS_Store` and editor folders are ignored. Never commit the DMG or the built app. Publish `Expat.dmg` as a GitHub Release asset with exactly that name (the README links to it). Nothing else is attached: the old HoverFocus.dmg name was dropped in 0.4.2.
- Releasing: bump `VERSION` in `build.sh`, move the changelog entries under the new version, run `./build.sh`, then publish a GitHub Release tagged `vX.Y.Z` with `build/Expat.dmg` attached. The release asset must be named `Expat.dmg` and signed with the "Expat Release" certificate in `.signing/`, or the updater refuses it. Signing needs no password. Never recreate that certificate: everyone would have to grant Accessibility again.
- Do not commit personal data: home-folder paths, email addresses, tokens or certificates. Scan before committing.

## Website

`docs/index.html` is the product page, served by GitHub Pages from `main` at https://jhrahman.github.io/expat/. One static file with inline CSS, SVG and script, no build step, no third-party requests (fonts and images are in `docs/assets/`). Colors follow the app icon: neutral and graphite grounds with the icon's blue as the accent, in a light and a dark theme. The owner rejected both a blue-filled page and a warm red and brown one.

The story section is one simulated Mac (menu bar, Dock, windows, the Expat panel and settings window rebuilt in HTML and CSS) that sticks beside the text on wide screens and above it on phones. Each tool is one `<article class="chapter" data-scene data-name>` (text, facts, a Try it button and the screenshots as the no-script fallback), a `SC` entry in the script (`enter` shows the right place, `play` demonstrates with the on-screen cursor), a `PAGES` entry (its settings page), a `TOOLS` entry (tile) and a 64 px icon copied from `Sources` into `docs/assets/icons/`. One state object `S` drives everything: a utility switched off in a tile, the sidebar or a page stops its behavior, as in the app. Everything is simulated: no numbers are read from the visitor, nothing is requested outside the site. The Mac is drawn at 960 x 640 (520 x 540 below 700 px) and scaled to its room. The live figures tick only while it is on screen.

Check the page with headless Chrome: serve `docs/` (`python3 -m http.server`), open `/?selftest` and read the title (`SELFTEST pass=N fail=M`) and the `#selftest` list with `--dump-dom`; `/?scene=displays&stay&play[&light]` shows a chapter at once for screenshots. Chrome's minimum window is 500 px wide, so phones are checked in an iframe of the wanted width. Update the self-test when a chapter is added.

Retake the screenshots with `./build.sh dev`, then `"build/dev/Expat Dev.app/Contents/MacOS/ExpatDev" --shots <folder>` with `-<switch key> YES` for every utility, and scale them to 1000x901. They are drawn offscreen with demo data; a page that lists what is installed needs a `fill()` like the Uninstaller's, so no real apps are published.

The `impeccable` design skill is installed in `.claude/skills/` (ignored by git). Run its engine with `IMPECCABLE_HOME="$PWD/.claude/impeccable-home"`; its telemetry is off. `PRODUCT.md` and `DESIGN.md` are local notes for it.

## Safety guard: deleting and changing things

Never delete, move to Trash, or overwrite anything on this Mac outside this project, except:

- `/Applications/Expat.app` (replaced when installing a new build)
- the `com.hoverfocus.app.dev` defaults and `~/Library/Logs/ExpatDev.log` (reset by tests)
- `~/Library/Logs/Expat.log` (truncated while debugging)
- this session's scratchpad directory

This covers `rm`, `trashItem`, `mv` over existing files, `defaults delete` or `defaults write` for other apps, and quitting or closing the user's apps or windows. Do not change the user's Dock layout, login items or system settings without asking. The one standing exception, agreed with the user: during an approved test run, Dock settings (position, auto-hide, magnification), macOS window tiling options and display arrangement may be changed, provided the run saves the old values first, restores them on exit, failure or interrupt, and checks they match. Tests may click the Dock icons of probe apps only. When testing with synthetic mouse events, only move the cursor, and click only inside probe windows. Never type keystrokes into other apps.
