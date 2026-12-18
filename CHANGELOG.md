# Changelog

All notable changes to Expat are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [0.4.5] - 2026-12-18

A Window Snap fix for browser tabs.

### Fixed

- Window Snap: dragging a tab out of a window that sits against the top of the screen could move and fill that window instead. With a maximized browser on one display, taking a tab to the top of the other display dragged the whole original window along. Only the window you drag by its title bar is snapped now.

## [0.4.4] - 2026-12-16

Window previews in the Switcher, update notices with a progress bar, the version in plain sight, and smoother scrolling in Expat's own windows.

### Added

- Switcher: tiles show a picture of each window, with the app icon on its corner. It needs Screen Recording, which Expat asks for from the new **Show window previews** setting; without it you get icons, as before. Pictures are taken only while the switcher is open and forgotten soon after.
- Updates: Expat checks twice a day and, when there is a new version, tells you once from under the menu bar icon, with **Update** and **Later**. A blue dot sits on the icon until you update. **Skip this version** on the General page stops the pop-up for it.
- Updates: a progress bar with a percentage while the new version downloads, then steps for checking and installing. You can cancel the download.
- The version shows next to Expat in the panel and in the settings sidebar. It turns blue when an update is waiting, shows the percentage while one installs, and a click opens the update details.

### Fixed

- Scrolling: with the wheel glide on, the rest of a glide could carry on in another part of the same window. Scroll a page to the bottom, move onto the sidebar, and the sidebar scrolled by itself. A glide now stops when the pointer moves away.
- Scrolling: the glide no longer asks the window server which window is under the pointer on every notch and every frame, which made it stutter.
- Settings: the Network and System pages redrew all their controls every second to update the preview, which made scrolling feel choppy. Only the preview updates now.

## [0.4.3] - 2026-12-16

Full Window Snap, a window switcher, Windows-style keys, settings export and import, and a new settings window.

### Added

- Window Snap: drag to the left or right edge for a half, or to a corner for a quarter, besides the top for the whole display. On two displays the edge where they meet is wider, so crossing it with a window never snaps by mistake. A soft glow shows the zone you have reached, and the outline moves between layouts as you move the pointer.
- Window Snap: arrow shortcuts like Windows. With ⌃⌥ (or ⌃⌘, ⌥⌘) held, left and right make halves, up fills, down gives the old size back or minimizes. Press a half again to carry the window to the next display; add ⇧ to move a window to the next display and keep its layout. The outline flashes where the window went.
- Window Snap: the green button fills the display in place of macOS full screen. Hold ⌥ for macOS full screen. A second click gives the old size back.
- Window Snap settings show a map of your own displays. Hover a zone to see its layout and shortcut, click it to watch a sample window take that place.
- Switcher (new): ⌥ Tab (or ⌃ Tab) switches between windows, not just apps, in the order you used them. A quick tap goes to the last window you used. Hold to see every window; Tab, ⇧ Tab, the arrows or the pointer choose, and letting go switches. Choose which displays it lists, whether minimized windows are listed, and which apps are left out. No Screen Recording needed.
- Keyboard (new): ⌘X and ⌘V cut and move files in Finder, with optional Return to open, F2 to rename and Delete to move to the Trash. Quit Guard asks you to hold ⌘Q or press it twice before an app quits, with exceptions for apps you choose.
- General: Export settings and Import settings, for moving to a new Mac. The file holds your choices and nothing about what Expat has seen.
- Settings: a search box (⌘F) that finds every setting and opens it, highlighted. It answers as you type.

### Changed

- Settings window: it can be resized, remembers its size, and fits narrow windows with an icon rail and wide ones with a centered column. Each utility shows a dot for on or off, pages open with their icon, and a utility that is off shows its settings quieter, ready to set up. Cards have headings and notes. The light theme is a neutral grey instead of warm paper.
- Window Snap now also snaps to sides and corners, and its shortcuts and green button are on once you turn the utility on. Switch each off in its settings.

### Fixed

- Displays: choosing Generic Gray Profile (or any gray profile) for a display crashed the app, because macOS aborts when a display is given one. Only RGB profiles are offered now, and a gray one is never applied.
- Window Snap: the zones where two displays meet are 48 pt deep instead of 30, so the half and quarter layouts along that seam are much easier to reach before the pointer crosses over.
- Displays: a brightness or volume key that Expat handled also reached macOS, so both acted. Expat now takes the key.
- Window Snap: a window that sat against the top of the screen, such as one in a top quarter, could not be dragged to the top edge to fill. It can now.
- Displays: HiDPI, text contrast, brightness and names come back after a logout or restart even when the monitor reports a different identity. Settings follow a monitor of the same panel size when it is the only candidate. HiDPI is tried again on the next screen change if macOS had not listed its sharp modes yet.

## [0.4.2] - 2026-12-15

Better Displays, data usage history and a configurable speed test.

### Added

- Network: daily, monthly and yearly data use, with a history chart in the settings (filters for download, upload and interface, Export as CSV, Clear history), and today and this month in the panel. Counted while Expat runs, from the kernel's counters, with no extra timer. Switch it off with Count data usage.
- Speed test: runs in Expat against Cloudflare's test servers, with a time limit (5 to 60 s), automatic or fixed data up to 1000 MB each way, and 1, 4 or 6 connections. Shows live speed and progress, the server (city and code), your network provider, latency and jitter, and keeps the last ten results. Apple's test is still available.
- Network menu bar item: a background of its own (transparent, black, white, graphite, colors or a custom color) with a shape and opacity. Lettering follows the color.
- Displays: sizes marked under the resolution slider, with the size in use and the screen's own named, a "Let go to use" hint while dragging and a link back to the native size.
- Displays: your Mac's screen and each monitor are in their own section with a tile, a chip for External and Main, and a colored edge.
- Displays: HiDPI is remembered for a monitor and brought back when it is reconnected.
- Appearance, in General: System, Light or Dark for Expat's window and panel. Light is a warmer paper tone and dark a darker ash.
- Menu bar panel: a tile with an on/off switch for every utility, including Color Picker, Cleaner and Uninstaller, and a button in the header that cycles System, Light and Dark.
- Uninstaller: an "All apps" back arrow (also Command and [) on the review and result pages.

### Fixed

- Displays: a long color profile name no longer squeezes "Color profile" into one letter per line. Names made for a screen lose their identifier, and profiles named after the screen are listed first.
- Displays: changing the color profile no longer freezes the window, and the screen fades through the change. Dimming and text contrast kept the old profile's curve after a change; they now follow the new one.
- Displays: GPU dithering is read back from the chip. The switch shows what the chip does, is one setting for every monitor, and says so if the Mac does not allow the change. It is applied again after sleep.
- Displays: the Name field no longer takes the keyboard when the page opens.
- Displays and Network pages stutter less: the color profiles, rotation, running tools and network interfaces are read when screens or networks change, not on every redraw while a slider moves.
- Wide controls no longer squeeze the title of a settings row.

## [0.4.1] - 2026-12-12

Adds ten features and a new menu bar panel. Coming from 0.4.0, install this version by hand once and allow Accessibility again. After that Expat can update itself and keeps the permission.

### Added

- Quit on Close (off by default): closing an app's last window quits it. For chosen apps, or for all apps except chosen ones. Minimized windows, windows on other desktops and hidden apps keep an app running, and apps can still ask about unsaved work.
- Uninstaller: remove an app with its caches, preferences and helpers. Everything is listed for review first and moved to the Trash, never deleted.
- Network: live download and upload with graphs, session totals, your local IP address and a speed test using Apple's `networkQuality`.
- System: processor, graphics, memory, temperatures, power, battery health, history graphs and the apps using the most energy.
- Optional separate menu bar items for Network and System, with a choice of styles, icons, colors, size, font, weight and italic.
- Displays: brightness for every screen (over the cable where a monitor supports it, by darkening the picture otherwise), extra dimming, brightness keys in whole, half or quarter steps, monitor speaker volume and mute, resolution and refresh rate, main display, mirroring, arrangement, rotation, color profile and input. Changes go back by themselves unless kept.
- HiDPI, in Displays: a switch that draws a low resolution monitor with twice the pixels for smoother text, and a resolution slider whose sizes are all sharp. Uses the screen's own sharp modes, with no virtual screen or mirroring.
- Clearer text, in Displays: a text contrast slider, a GPU dithering switch and a one-click recommended setting.
- Keep Awake (off by default): stops your Mac sleeping until switched off, for a set time, or while chosen apps are open, on power or with an external display. Optionally with the lid closed, which asks for an administrator password.
- Color Picker: pick any color on screen and copy it as HEX, RGB, HSL or SwiftUI code, with recent colors.
- Cleaner: clear app caches, logs, developer caches and what removed apps left behind, after review or on a schedule.
- Volume Mixer (off by default, macOS 14.2 or newer): a volume for each app, up to 400% with a look-ahead limiter and optional loudness, with mute and favorites. No audio driver. Needs System Audio Recording permission.
- Updates: a daily check of GitHub for a newer version, which can be switched off, and installing it from Expat after verifying the download.

### Changed

- The menu bar dropdown is now a panel with switches for each feature and tabs for Network and System. A right click on the icon gives a short menu.
- The settings sidebar separates utilities from tools.
- Expat now uses the network, for the update check and for speed tests you start. Nothing about you or your Mac is sent.
- Releases are signed with a certificate that stays the same from one version to the next.

## [0.4.0] - 2026-12-11

Adds the Taskbar. This release also includes everything listed under 0.3.0 and 0.2.1, which were not released on their own.

### Added

- Taskbar (off by default): a bar of open windows on each screen without the Dock. A click focuses that window, minimizes it if it already has focus, or brings it back. Buttons show the same icon as the Dock, a name or both. The bar can hide itself, windows reaching under it are shortened, and apps can be left off.
- Taskbar looks: floating like the Dock or full width, on the left, center or right, with a glass, clear or any color background. Icons magnify under the pointer, hop when clicked, and the bar moves smoothly.
- Dock Click setting for which windows a click minimizes: this screen only, or every screen.

### Changed

- Dock Click now acts only on windows on the Dock's own screen by default. With one screen nothing changes.
- Window Snap stops above the Taskbar when there is one.

### Fixed

- Minimizing a window from the Dock could pull the app's other window in front of what you were using, on another screen. You now go back to what you were using, and other screens stay as they were.

## 0.3.0 - 2026-12-11

### Added

- Scrolling (off by default): smooth mouse wheel scrolling, with separate direction settings for the mouse wheel, horizontal wheel and trackpad. Step, Speed and Duration are adjustable, held keys scroll faster, sideways or without smoothing, and apps can be excluded.
- A warning in the Scrolling tab when Mos or a similar tool is also running.

### Fixed

- Clicking a Dock icon again while windows were still minimizing or coming back could restore only some of them, or do nothing.
- The settings window forgot where you had put it.
- Close, Minimize, Quit and Settings keyboard shortcuts did nothing.

### Changed

- The settings window is taller and can be resized.
- When Accessibility access is missing, the menu offers to fix it and the window explains what to do after an update.
- Utilities stop completely if Accessibility access is taken away.
- Dock Click and Scrolling share one excluded apps list design.

## 0.2.1 - 2026-12-11

### Fixed

- Dock Click now works with apps opened straight from Downloads, such as Sublime Text.

### Changed

- New app icon, menu bar icon and tab icons, with a matching blue accent.
- Dock Click reacts much sooner: the window you are looking at now starts to minimize first.
- Window Snap's preview grows out of the window and fades away, and dragging inside apps no longer queries them.

## [0.2.0] - 2026-12-11

HoverFocus is now Expat, with two new utilities. Settings from 0.1.0 carry over. Because the app has a new name, it needs Accessibility access again.

### Added

- Window Snap (off by default): drag a window to the top of any display to fill it, keeping the menu bar and Dock. Dragging it away restores its previous size.
- Dock Click (off by default): click the Dock icon of the active app to minimize its windows, and click again to bring them back. It can minimize only the front window, and apps can be excluded.
- Hover Focus setting to wait until the pointer stops (off by default).
- A user guide.

### Changed

- New name and app icon. The download is now `Expat.dmg`, and the log is `~/Library/Logs/Expat.log`.
- New settings window with a sidebar: General, then one tab per utility, each with its own on/off switch.
- New menu bar icon, with a switch for each utility in the menu.
- Smaller app.

### Fixed

- Hover focus sometimes did nothing after the pointer moved to another display, until the mouse moved again.

## [0.1.0] - 2026-10-31

First public release.

### Added
- Focus follows the mouse on every display and in every app
- Focus without raising: the hovered window gets focus but keeps its place in the window stack
- Optional "Bring hovered window to front" setting, with an in-app explanation
- Hover delay: Instant, 100, 250 (default), 500 or 1000 ms
- Launch at Login and "Start hidden at login"
- Menu bar icon and optional Dock icon
- Settings window with Accessibility status, version, and a confirmation message for every change
- Offer to move the app into the Applications folder on first launch
- Universal build for Apple silicon and Intel, packaged as a DMG
- Opt-in diagnostic log at `~/Library/Logs/HoverFocus.log`

### Fixed
- Chrome's extensions menu and download bubble no longer close when the mouse enters them. Popups, bubbles and tooltips are ignored, and focus only moves to regular windows
- Hover focus works on the display that holds the Dock's full-screen overlay, so main and extended displays behave the same
- Hovering between windows of the same app, such as two Chrome windows on different displays, lets the first click through
- Apps that move themselves to the front when focused (Java apps such as IntelliJ IDEA) no longer bury other windows. They are only activated

[0.4.1]: https://github.com/jhrahman/expat/releases/tag/v0.4.1
[0.4.0]: https://github.com/jhrahman/expat/releases/tag/v0.4.0
[0.2.0]: https://github.com/jhrahman/expat/releases/tag/v0.2.0
[0.1.0]: https://github.com/jhrahman/expat/releases/tag/v0.1.0
