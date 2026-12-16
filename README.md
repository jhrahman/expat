<div align="center">

<img src="Resources/AppIcon.png" alt="Expat app icon" width="128" height="128">

# Expat

**Your Windows habits, at home on Mac.**

[![Download](https://img.shields.io/badge/Download-Expat.dmg-2F7FEE?style=for-the-badge&logo=apple&logoColor=white&labelColor=17191C)](https://github.com/jhrahman/expat/releases/latest/download/Expat.dmg)

### [Visit the website](https://jhrahman.github.io/expat/) &nbsp;&nbsp; [Read the user guide](user-guide.md)

[![Release](https://img.shields.io/github/v/release/jhrahman/expat?style=flat-square&color=2F7FEE&labelColor=17191C)](https://github.com/jhrahman/expat/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/jhrahman/expat/total?style=flat-square&color=2F7FEE&labelColor=17191C)](https://github.com/jhrahman/expat/releases)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-8e949e?style=flat-square&logo=apple&logoColor=white&labelColor=17191C)](#install)
[![Universal](https://img.shields.io/badge/Apple%20silicon%20%2B%20Intel-universal-8e949e?style=flat-square&labelColor=17191C)](#install)
[![License: MIT](https://img.shields.io/github/license/jhrahman/expat?style=flat-square&color=8e949e&labelColor=17191C)](LICENSE)

</div>

Expat is a small menu bar app that adds a few Windows behaviours to macOS. Each one has its own on/off switch and works whether the others are on or not.

Expat 0.1.0 was called HoverFocus.

## Utilities

| Utility | What it does | Default |
| --- | --- | --- |
| **Hover Focus** | Rest the pointer on a window and it gets focus, so your first click counts. Windows stay where they are in the stack. | On |
| **Window Snap** | Drag a window to the top, a side or a corner to fill, halve or quarter it, or use Win+Arrow style keys. The green button fills the screen. Drag it away to get its old size back. | Off |
| **Dock Click** | Click the active app's Dock icon to minimize it. Click again to bring it back. With several screens, only the windows on the Dock's screen. | Off |
| **Scrolling** | Smooth mouse wheel scrolling, and your choice of direction for mouse and trackpad. | Off |
| **Taskbar** | A Dock-style bar of open windows on each screen without the Dock. Click one to focus, minimize or restore just that window. | Off |
| **Switcher** | ⌥ Tab switches between windows, in the order you used them, not just between apps, with a preview of each window. | Off |
| **Quit on Close** | Closing an app's last window quits it, for the apps you choose. | Off |
| **Keyboard** | ⌘X and ⌘V cut and move files in Finder, and ⌘Q has to be held or pressed twice before an app quits. | Off |
| **Keep Awake** | Keeps your Mac from sleeping: until you say, for a time, or while apps, power or a display are present. | Off |

And seven tools:

| Tool | What it does |
| --- | --- |
| **Network** | Live traffic, daily and monthly data use with history, your local IP address and a speed test you can size by time and data. Can show in the menu bar, on a background of your choice. |
| **System** | Processor, graphics, memory, temperatures, power and battery health with graphs, and the apps using the most energy. Can show in the menu bar. |
| **Displays** | Brightness, monitor volume, sharper text on low resolution monitors, resolution, arrangement and more. |
| **Volume Mixer** | A volume for each app, quieter or up to 400%. macOS 14.2 or newer. |
| **Color Picker** | Copy any color on screen as HEX, RGB, HSL or SwiftUI code. |
| **Cleaner** | Clear caches, logs and app leftovers, by hand or on a schedule. |
| **Uninstaller** | Remove an app together with its caches, preferences and helpers, after reviewing them. |

Click the menu bar icon for a panel with a switch for each feature. The settings window has a search box (⌘F) and can export your choices to a file for another Mac.

All of them work across multiple displays.

**New to Expat?** The [user guide](user-guide.md) shows how to use each one and what to expect.

## Install

You need macOS 13 Ventura or newer, on Apple silicon or Intel.

1. Download [Expat.dmg](https://github.com/jhrahman/expat/releases/latest/download/Expat.dmg) and open it.
2. Drag Expat into the Applications folder.
3. Open Expat from Applications.
4. Allow it under **System Settings > Privacy & Security > Accessibility**.

The app is not notarized by Apple, so macOS may block the first launch. If it does, go to **System Settings > Privacy & Security** and click **Open Anyway** next to Expat.

Coming from HoverFocus? See [upgrading](user-guide.md#upgrading-from-hoverfocus).

## Privacy and footprint

- Accessibility is the only permission Expat asks for up front. It uses it to focus, move, resize and minimize windows, and to adjust scrolling. It never reads what you type. The Volume Mixer asks for System Audio Recording when you first change a volume; the sound is passed through and never recorded. Keep Awake asks for an administrator only if you turn on the closed lid option.
- It goes online for two things: a check of GitHub for a new version twice a day, which you can switch off, and speed tests you start (against Cloudflare's test servers, or Apple's). Nothing about you is sent or collected.
- It uses no processor time while you are not doing anything. The Network and System figures are only read while you can see them, unless you put them in the menu bar.
- Small: a download of under 4 MB.
- No third-party dependencies.

## Limitations

- Java apps such as IntelliJ IDEA move to the front when they get focus. Hover Focus only activates them, so click inside before typing.
- Hover Focus uses undocumented window server functions to focus without raising, the same approach as AutoRaise and yabai. If a macOS update removes them, hovered windows come to the front instead.
- Because of those functions, Expat cannot be published on the Mac App Store.
- HiDPI smooths text on a low resolution monitor but cannot add pixels to it. It uses sharp modes macOS keeps in an undocumented list; a screen that has none cannot be sharpened.
- Not every monitor or adapter passes brightness and volume commands. Expat then darkens the picture and passes the sound through itself.
- Temperatures and power are read from sensors Apple does not document. A value a Mac does not have shows as not available.
- The Taskbar lists the windows of the desktop you are looking at. macOS gives other apps no way to reserve screen space, so Expat shortens windows that reach under the bar instead.

## Build it yourself

Install the Xcode Command Line Tools (`xcode-select --install`), then:

```sh
git clone https://github.com/jhrahman/expat.git
cd expat
./build.sh
```

This produces `build/Expat.app` and `build/Expat.dmg`, universal for arm64 and x86_64.

| Command | Purpose |
| --- | --- |
| `./build.sh` | Release build and DMG |
| `./build.sh dev` | Development build with its own settings, for testing |
| `./test.sh` | Unit tests, offscreen drawing of the Taskbar and menu bar items, and a check that every utility builds without the others |
| `./headless.sh` | End-to-end checks that do not touch the mouse, keyboard or focus |
| `./displays-live.sh` | Live checks on an external monitor. Records the screens first and restores them |
| `./Tools/make_signing_cert.sh` | Creates the certificate releases are signed with, once |
| `./e2e.sh` | End-to-end tests. They take over the mouse and need Accessibility access in the terminal |
| `./Tools/make_icns.sh` | Rebuild the app icon from `Resources/AppIcon.png` |

```
Sources/Expat/App/            menu bar and settings window
Sources/Expat/Core/           shared services used by the utilities
Sources/Expat/DesignSystem/   colors, shared controls and icons
Sources/Expat/Utilities/      one folder per utility
Tests/                        unit and end-to-end tests
```

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

## License

[MIT](LICENSE)
