# Expat user guide

Expat adds Windows behaviours to macOS. It lives in the menu bar and has one settings window with a tab for each utility.

- [Install](#install)
- [The menu bar and settings window](#the-menu-bar-and-settings-window)
- [General](#general)
- [Hover Focus](#hover-focus)
- [Window Snap](#window-snap)
- [Dock Click](#dock-click)
- [Upgrading from HoverFocus](#upgrading-from-hoverfocus)
- [Troubleshooting](#troubleshooting)
- [Uninstall](#uninstall)

## Install

1. Download `Expat.dmg` from the [Releases page](https://github.com/jhrahman/expat/releases/latest).
2. Open it and drag Expat into the Applications folder.
3. Open Expat. If macOS blocks it, go to **System Settings > Privacy & Security** and click **Open Anyway**.
4. In **System Settings > Privacy & Security > Accessibility**, switch Expat on. If it is not listed, click **+** and add it from Applications.

Without Accessibility access, none of the utilities can do anything.

## The menu bar and settings window

The menu bar icon opens a menu with an on/off item for each utility, **Settings** and **Quit Expat**. The icon is dimmed when Accessibility access is missing or every utility is off.

Changes apply immediately. Nothing needs a restart.

## General

| Setting | What it does | Default |
| --- | --- | --- |
| Launch at Login | Starts Expat when you log in | Off |
| Start hidden at login | Does not open the settings window at login | On |
| Show Dock icon | Shows Expat in the Dock | On |
| Show menu bar icon | Shows Expat in the menu bar | On |

If you hide both icons, open Expat from Applications to get the settings window back.

## Hover Focus

Move the pointer onto a window, pause, and that window gets focus. Your next click goes to the window instead of only activating it. The window does not move in front of others.

Hover Focus ignores the Dock, the menu bar, the desktop, open menus, popups, system security prompts, and anything you are dragging.

| Setting | What it does | Default |
| --- | --- | --- |
| Hover delay | Instant, 100, 250, 500 or 1000 ms | 250 ms |
| Wait until the pointer stops | Off: the delay starts when the pointer enters a window. On: it starts over while the pointer is still moving, so passing across a window does not focus it. Not used with Instant | Off |
| Bring hovered window to front | Also raises the window above the others | Off |

**Java apps** such as IntelliJ IDEA are activated but not made the typing target, because they would jump to the front. Click inside before you type.

## Window Snap

Turn it on in the Window Snap tab. Then:

1. Drag a window by its title bar to the top edge of any display.
2. When the outline appears, release. The window fills that display, leaving the menu bar and Dock visible. This is not macOS full screen.
3. To undo, drag the window away from the top. It returns to its previous size.

Dragging back down before you release cancels. Resizing a window, selecting text and dragging inside a window never snap. Dialogs, full screen windows and windows with a fixed size are left alone.

If one display sits above another, the pointer passes through the shared edge, so the snap area there is a little taller.

| Setting | What it does | Default |
| --- | --- | --- |
| Delay before preview | How long to hold at the top: Instant, 100, 250 or 500 ms | 100 ms |
| Show preview overlay | Outlines where the window will go | On |
| Restore size when dragged away | Gives the old size back | On |

macOS has its own option, **Drag windows to menu bar to fill screen**, in Desktop & Dock settings. If it is on, the Window Snap tab says so. Turn it off so only one of the two acts.

## Dock Click

Turn it on in the Dock Click tab. Then:

- Click the Dock icon of the app you are using. Its windows are minimized.
- Click the icon again. The same windows come back in the same order.
- Click the icon of any other app and the Dock behaves as usual.

Modified clicks (Command, Option, Control, Shift), right clicks, long presses and icon drags work as they normally do. So do folders, the Trash, minimized window thumbnails and full screen apps.

| Setting | What it does | Default |
| --- | --- | --- |
| What to minimize | **All windows** of the app, or the **Front window** only. With Front window, each click minimizes the next one, and once none are left a click restores them | All windows |
| Excluded apps | The Dock treats these as usual | None |

**With a focus-follows-mouse tool, including Hover Focus:** a window you cross on the way to the Dock can take focus. Dock Click still minimizes the app you came from, as long as you did not click elsewhere or press a key, and its window is not covered. If it is covered, the click brings it forward instead.

## Upgrading from HoverFocus

HoverFocus 0.1.0 and Expat share the same identity, so your settings carry over.

1. Quit HoverFocus.
2. Install Expat as described above.
3. Move `HoverFocus.app` from Applications to the Trash.
4. In the Accessibility list, remove **HoverFocus** with **-**, then add **Expat**.
5. If you used Launch at Login, check that it is still on in the General tab.

## Troubleshooting

**Nothing happens.** Check Accessibility access in the General tab, and that the utility is switched on.

**It stopped working after an update.** macOS can drop the permission when the app is replaced. Remove Expat from the Accessibility list with **-** and add it again.

**One app misbehaves.** Turn on the log, repeat the problem, and read the log:

```sh
defaults write com.hoverfocus.app debug -bool true
# quit and reopen Expat, then repeat the problem
cat ~/Library/Logs/Expat.log
```

Turn it off again with `defaults write com.hoverfocus.app debug -bool false`.

**Still stuck?** [Open an issue](https://github.com/jhrahman/expat/issues) and attach the log.

## Uninstall

1. In the General tab, turn off Launch at Login.
2. Quit Expat from the menu bar.
3. Move `Expat.app` from Applications to the Trash.
4. Remove Expat from the Accessibility list.
