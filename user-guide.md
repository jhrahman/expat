# Expat user guide

Expat brings a few handy Windows habits to your Mac. This guide shows you how to use them.

[Back to the main page](README.md)

**In this guide**

- [Getting started](#getting-started)
- [Hover Focus](#hover-focus)
- [Window Snap](#window-snap)
- [Dock Click](#dock-click)
- [Scrolling](#scrolling)
- [Taskbar](#taskbar)
- [Switcher](#switcher)
- [Quit on Close](#quit-on-close)
- [Keyboard](#keyboard)
- [Keep Awake](#keep-awake)
- [Displays](#displays)
- [Volume Mixer](#volume-mixer)
- [Color Picker](#color-picker)
- [Cleaner](#cleaner)
- [Network](#network)
- [System](#system)
- [Uninstaller](#uninstaller)
- [General settings](#general-settings)
- [Common questions](#common-questions)
- [Updating Expat](#updating-expat)
- [Upgrading from HoverFocus](#upgrading-from-hoverfocus)
- [Removing Expat](#removing-expat)

## Getting started

You need a Mac running macOS 13 or newer.

1. [Download Expat](https://github.com/jhrahman/expat/releases/latest/download/Expat.dmg) and open the file.
2. Drag Expat into your Applications folder.
3. Open Expat.
4. Open **System Settings**, go to **Privacy & Security**, then **Accessibility**, and switch **Expat** on. If you don't see it, click **+** and pick it from Applications.

**Why does it need Accessibility?** That's how macOS lets one app work with another app's windows. Expat can't do anything without it.

**macOS won't open it?** Expat isn't checked by Apple, so your Mac may block it the first time. Go to **System Settings**, then **Privacy & Security**, and click **Open Anyway**.

Once it's running, you'll see the Expat icon in the menu bar at the top of your screen. Click it for a panel with a tile for each feature, tool included: click a tile to switch it on or off, or its small button for its settings. The round button in the panel's header cycles Expat between System, Light and Dark. The **Network** and **System** tabs show live figures. Right-click the icon for a short menu with **Settings** and **Quit**.

You can use any feature on its own or all of them together.

## Hover Focus

**On when you first install.**

Point at a window and pause for a moment. That window is now active, so your first click does what you meant it to do.

For example, a video is playing on your second screen while you work on the first. Point at the video, click pause, and it pauses. No extra click needed.

**What to expect**

- Windows stay where they are. A window behind another one doesn't jump to the front.
- Typing goes to the window you last pointed at.
- Nothing changes while you're dragging something or have a menu open.
- Apps like IntelliJ IDEA are a little different. Click inside them before you start typing.

**Settings**

| Setting | What it means |
| --- | --- |
| Hover delay | How long you pause before the window becomes active. It starts at 250 ms, which is a quarter of a second |
| Wait until the pointer stops | Turn this on if windows become active while you're only passing over them. It's off to begin with |
| Bring hovered window to front | Turn this on if you want the window you point at to come to the front. It's off to begin with |

## Window Snap

**Off until you turn it on.**

Put a window where you want it by dragging it to an edge or a corner, or with the keyboard.

**Dragging**

1. Grab a window by its title bar, the strip along the top.
2. Drag it to the top of a screen to fill it, to the left or right edge for a half, or into a corner for a quarter.
3. A soft glow shows the zone you have reached. Hold still for a moment and an outline shows where the window will go. Let go to snap.

A drag that starts on a tab or a toolbar item and leaves the window where it is does nothing, so pulling a tab out of a browser never snaps the window it came from. The new window the tab becomes is not snapped either: drag it by its title bar afterwards.

To get the old size back, drag the window away again.

**Keyboard**

With the shortcut keys held (⌃⌥ unless you change them):

| Keys | What happens |
| --- | --- |
| ← or → | The left or right half. Press it again on a half to carry the window to the next screen that way |
| ↑ | Fill the screen. From a half, the top quarter on that side |
| ↓ | Gives the old size back. From a half, the bottom quarter. At the bottom, minimizes |
| ⇧ with ← or → | Moves the window to the next screen and keeps its layout |

The outline flashes where the window went, so you can see it land on another screen.

**The green button**

With *Green button fills the screen* on, the green button fills the screen instead of going full screen. Click it again for the old size. Hold ⌥ while clicking for macOS full screen.

**What to expect**

- The window fills the visible area, so the menu bar and the Dock stay visible. It isn't full screen mode.
- Changed your mind? Move the pointer back before letting go.
- It works on every screen you have connected. Where two screens meet, the edge zone is wider and you have to rest on it for a moment, so moving a window across never snaps it by mistake.
- Some small windows and pop-up boxes have a fixed size, so they stay as they are.
- Expat forgets the old sizes when you quit it.

**Settings**

| Setting | What it means |
| --- | --- |
| Sides and corners | Halves from the side edges and quarters from the corners, besides the top |
| Delay before preview | How long you hold the window in a zone before the outline appears |
| Show preview overlay | Shows the glow, the outline and the flash after a shortcut |
| Restore size when dragged away | Gives a window its old size back when you drag it away |
| Arrow shortcuts | The keyboard shortcuts above |
| Shortcut keys | ⌃⌥, ⌃⌘ or ⌥⌘ |
| Green button fills the screen | The green button fills the screen instead of full screen |

The map at the top of the tab shows your own screens. Hover a zone to see what it gives and which keys do the same, and click it to watch a sample window go there.

Your Mac has similar built-in options: **Drag windows to menu bar to fill screen**, and dragging to the edges. If either is on, Expat tells you in this tab. Turn the Mac ones off so the two don't get in each other's way.

## Dock Click

**Off until you turn it on.**

Click the Dock icon of the app you're using to tuck its windows away. Click it again to bring them back.

**What to expect**

- Clicking a different app's icon just switches to that app, like always.
- With more than one screen, a click only minimizes the app's windows on the screen with the Dock. The others stay open.
- Right-click, long press, and clicks while holding Command, Option, Control or Shift work like they normally do.
- Folders and the Trash work like they normally do.
- Apps in full screen mode are left alone.

**Settings**

| Setting | What it means |
| --- | --- |
| A click minimizes | **This screen only** minimizes the app's windows on the screen with the Dock and leaves the others open. Use the Taskbar for those. **Every screen** minimizes them all together |
| What to minimize | **All windows** puts away every window of the app. **Front window** puts away one window per click, then brings them back once they're all gone |
| Excluded apps | Click **Add app** to choose apps that Dock Click should ignore |

## Scrolling

**Off until you turn it on.**

Makes a mouse wheel glide smoothly instead of jumping, and lets you pick which way it scrolls.

**Using another scrolling app, such as Mos?** Quit it first, and turn off its own start at login. Two apps changing the same scrolling will get in each other's way. Expat warns you in this tab if one is running.

**What to expect**

- A mouse wheel gets the smooth glide. Trackpads and Magic Mouse are already smooth, so they stay as they are.
- You can reverse the mouse wheel and the trackpad separately. For example, keep the trackpad the Mac way and make the mouse scroll the Windows way.
- Clicking, or moving the pointer to another window, stops the glide.
- Any brand of mouse should work. Some mouse makers' own apps already smooth the wheel. In that case Expat only changes the direction.

**Settings**

| Setting | What it means |
| --- | --- |
| Reverse mouse wheel | Scrolls the opposite way to your Mac's setting |
| Reverse horizontal wheel | The same, for wheels that tilt or scroll sideways |
| Reverse trackpad | The same, for the trackpad and Magic Mouse |
| Smooth scrolling | The glide itself |
| Step | The least a single click of the wheel moves |
| Speed | How far each click of the wheel carries |
| Duration | How long the glide lasts |
| Reset to defaults | Puts Step, Speed and Duration back |
| Faster key | Hold it to fly through long pages. Option to begin with |
| Sideways key | Hold it to scroll left and right. Shift to begin with |
| No smoothing key | Hold it for plain scrolling. Command to begin with |
| Excluded apps | Click **Add app** to leave scrolling alone in some apps |

Use the **Try it** box at the bottom of the tab to feel your changes right away.

## Taskbar

**Off until you turn it on.**

If you use more than one screen, this gives each screen without the Dock its own bar, listing the windows on that screen. Two Chrome windows on two screens are two separate buttons.

**Using it**

- Click a button to bring that window to you.
- Click it again to minimize just that window.
- Click once more to bring it back.
- Right-click for **Minimize** and **Close window**. A middle click closes it.
- Rest the pointer on a button to see the full name.

**What to expect**

- It's Expat's own bar. Your Mac's Dock stays exactly as it is.
- Minimizing a window takes you back to what you were using before. Nothing else on your screens moves.
- It behaves like the Dock: icons grow as you point at them, hop when you click, and the bar slides and resizes smoothly. If your Mac has **Reduce motion** on, it stays still.
- A dot under an icon means the window is open. No dot means it's minimized.
- When there are more windows than fit, the rest are behind a **+** button at the end.
- A window that reaches under the bar is made a little shorter, so nothing is hidden. You can turn that off.
- Only windows on the desktop you're looking at are listed, and the bar stays away from full screen apps.
- If your Mac is set to open windows as tabs, one set of tabs is one button.
- With only one screen there's no bar, because that screen has the Dock. Choose **Every screen** if you want one anyway.

**Settings**

| Setting | What it means |
| --- | --- |
| Shape | A floating rounded bar, or one across the whole screen |
| Position | Left, center or right |
| Magnify on hover | Icons grow under the pointer |
| Background | Frosted glass, clear, or any color you pick |
| Show on | Screens without the Dock, or every screen |
| Buttons show | Icon and name, icon only, or name only |
| Hide automatically | The bar appears when you push the pointer to the bottom edge |
| Keep windows above the bar | Shortens windows that reach under it |
| Excluded apps | Leaves some apps off the bar |

## Switcher

**Off until you turn it on.**

Switch between your windows, not just your apps.

1. Hold ⌥ and press Tab. A quick tap and release takes you to the window you used last, with nothing shown.
2. Keep holding ⌥ and the windows appear. Press Tab again (⇧ Tab to go back), use the arrow keys, or move the pointer, to choose one.
3. Let go of ⌥ to switch. Esc cancels, and clicking a window switches to it.

**What to expect**

- Windows are listed with the one you used most recently first. Minimized windows come last, and bring the window back when you pick them.
- Each tile shows a picture of the window with the app's icon on its corner. The pictures need Screen Recording; allow it from **Show window previews**. Without it, or with the setting off, tiles show icons and titles instead. Pictures are taken only while the switcher is open. With very many windows the tiles shrink to icons so the panel fits your screen.
- ⌘ Tab stays macOS's own app switcher.

**Settings**

| Setting | What it means |
| --- | --- |
| Shortcut | ⌥ Tab or ⌃ Tab |
| Windows from | All displays, or only the display the pointer is on |
| Include minimized windows | Lists them after the open ones |
| Excluded apps | Their windows are never listed |

## Quit on Close

**Off until you turn it on.**

On Windows, closing a program's last window closes the program. This does the same for the apps you pick.

1. Switch it on.
2. Click **Add app** and choose the apps that should quit. Or choose **All but chosen** and list the ones that should stay.

**What to expect**

- The app quits a moment after its last window closes.
- A minimized window, a window on another desktop or in full screen, or an app hidden with Command H keeps it running.
- If there is unsaved work, the app asks you as usual.
- Finder, the Dock and Expat never quit.

**Settings**

| Setting | What it means |
| --- | --- |
| Which apps quit | Only the apps you list, or every app except those |
| Wait before quitting | Time to open another window before the app quits |

## Keyboard

**Off until you turn it on.**

Two keyboard habits from Windows.

**Cut and paste files in Finder.** Select files, press ⌘X, open another folder and press ⌘V: the files move there. A note appears after the cut. Copy something else and the cut is forgotten. In a name or a search box the keys type as usual.

Three more Finder keys can be switched on: **Return opens** the selected file, **F2 renames** it (hold fn unless your Mac uses F1, F2 as standard function keys), and **Delete moves it to the Trash** (⌘Z brings it back).

**Quit Guard.** A slip of the finger on ⌘Q no longer quits an app. Choose *Hold* (⌘Q held for half a second to 1.2 seconds, with a bar that fills) or *Press twice* (⌘Q again within a second). The app quits through its own Quit command, so it still asks about unsaved work. Apps in *Excluded apps* quit at once.

**What to expect**

- Passwords typed into a secure field hide keys from every utility, so ⌘Q is not guarded there.
- Finder's own ⌘Q does nothing, so it is never guarded.

## Keep Awake

**Off until you turn it on.**

Stops your Mac going to sleep, for a download, a long build or a presentation.

Switch it on with its tile in the panel. A row under the tiles says what it is doing, and its clock button changes how long.

**Settings**

| Setting | What it means |
| --- | --- |
| Keep awake | **Until off**, **For a time**, or **Only while** something is happening |
| How long | 15 minutes to 5 hours. Keep Awake switches itself off afterwards |
| While plugged in, while an external display is connected, while these apps are open | With **Only while**: any one is enough |
| Keep the screen on too | Turn off to let the screen sleep while the Mac keeps working |
| Also with the lid closed | Asks for an administrator password each time it starts. Sleeping is allowed again when you switch it off or quit Expat. A closed Mac can get hot, so don't put it in a bag |
| Pause on low battery | Lets the Mac sleep at 20% on battery |

## Displays

Open the panel and go to the **Displays** tab. Each screen has its brightness and a resolution slider, and monitors have a **HiDPI** switch. In the settings, your Mac's own screen and each monitor have their own section, with a tile that says which is which.

**Sharper text on a low resolution monitor**

On monitors below 4K, such as 1080p or 1440p ones, text can look thin and rough next to a MacBook screen. **HiDPI** draws the screen with twice the pixels and scales it down, which smooths it. The monitor still has the same number of pixels, so it will not look like a Retina screen.

1. Switch **HiDPI** on. It applies at once. The screen's signal does not change, so it cannot go black.
2. Drag the **resolution slider**: left makes everything bigger, right gives more room. The sizes are marked under the slider, with the one in use ("Now") and the screen's own ("Native") named, so you can see what you are choosing. The screen changes when you let go. With HiDPI on, every size is sharp.
3. Switch HiDPI off to compare, or to go back to the screen's own pixels.

HiDPI, text contrast, brightness and a monitor's name are remembered across restarts and logins. If a monitor reports itself differently after a restart, Expat matches it to the same panel size and keeps its settings.

If the switch is greyed out, macOS has no sharp mode for that screen. Expat remembers that you switched HiDPI on for a monitor and brings it back when the monitor is reconnected.

**Clearer text** (in the Displays settings, **Apply**) goes further: it makes dark text a little heavier and switches off the graphics chip's dithering. **Reset** puts them back. **GPU dithering** is read back from the chip, so the switch shows what the chip really does. If a Mac does not let apps change it, the switch says so and stays off limits. Your monitor's own menu may also have a sharpness setting.

**What to expect**

- The menu bar panel moves with the screen when the size changes, and the pointer stays on it.
- Resolutions without HiDPI, arrangement, rotation and input changes go back by themselves unless you press **Keep**.
- Quitting Expat undoes dimming, contrast and the dithering switch. The resolution you chose stays, as if set in System Settings.

**Brightness and sound**

Many monitors let Expat change their brightness and speaker volume over the cable. If yours does not answer, Expat darkens the picture instead, and passes the monitor's sound through itself to set its volume (macOS asks for System Audio Recording). **Control the monitor anyway**, in the settings, sends commands to a silent monitor in case it obeys them.

**Settings**

| Setting | What it means |
| --- | --- |
| Name | A name of your own, to tell monitors apart |
| Brightness, Contrast, Sharpness, Speaker volume | What your monitor lets Expat change |
| Make main, Mirror, Position, Rotation | How your screens are arranged |
| Color profile | The monitor's colors. The menu lists profiles named after the screen first and shows the one in use with a tick. The screen fades briefly while the change happens |
| Input | Which connector the monitor shows |
| Brightness keys | Change the screen under the pointer, or all screens, in whole, half or quarter steps |
| Volume keys | Control the monitor when sound goes to it |
| Extra dimming | The bottom of the slider darkens below the monitor's minimum. Never to black |
| Text weight | How heavy macOS draws text. Apps pick it up when reopened |
| Text contrast | Darker or lighter midtones, which changes how heavy text looks |
| GPU dithering | The graphics chip's flicker that fakes extra shades; off can look steadier |

## Volume Mixer

**Off until you turn it on. Needs macOS 14.2 or newer.**

Turns one app down, or up past its usual maximum, without changing the others.

Switch it on, open the panel and go to the **Mixer** tab. Move an app's slider. The first time, macOS asks you to allow Expat to record system audio: that is how it takes an app's sound and plays it back at your volume. Nothing is recorded or saved.

- The speaker button mutes one app.
- The waveform button turns on loudness: quiet sound such as soft voices is lifted, loud sound stays as it is.
- The star makes an app a favorite, listed first. In the settings you can reorder favorites.
- At 100% an app is left completely alone.
- Boost goes to 400%. A limiter keeps loud parts clean, but your speakers have a limit: turn the Mac's own volume up first.

## Color Picker

Open the panel and click **Pick color**, then click anywhere on screen. The color is copied, and kept in the row of recent colors. Click one to copy it again. Press Escape to cancel.

In the settings, choose whether colors are copied as HEX, RGB, HSL or SwiftUI code.

## Cleaner

Frees space taken by files your Mac can do without.

1. Open the panel and click **Clean up**.
2. Click **Scan**. Nothing is removed by scanning.
3. Look through what was found. Caches, logs and developer files are ticked. Leftovers of removed apps are not: check them first.
4. Click **Move to Trash**, then empty the Trash to free the space.

**Settings**

| Setting | What it means |
| --- | --- |
| What to look for | Switch each kind on or off |
| Keep what was used recently | Leaves caches and logs changed within this time |
| Delete caches and logs for good | Frees space at once, without the Trash |
| Clean on a schedule | Daily, weekly or monthly, while Expat is running. Caches, logs and developer files only |

Anything a running program is using is left alone, as are password managers, downloaded models, virtual machines and shared package stores. Only files older than your setting are cleared, folders stay, and each run is written to `Library/Logs/Expat Cleaner.log`. Items marked **Check first** are never ticked for you; the eye button hides one for good.

## Network

The **Network** tab of the panel shows what is coming in and going out right now, how much since Expat started, how much you used today and this month, and your Mac's address on your network.

**Data usage.** Expat counts the data that goes through your Mac's network interfaces for each day, while Expat is running, and keeps it for two years (months for five). **Details**, in the panel, opens the history in the Network settings: daily bars for a month, monthly bars for a year, or yearly bars. Choose **Download**, **Upload** or **Both**, and one network interface or all of them. Point at a bar for its figures. **Export as CSV** saves everything, and **Clear history** removes it. The totals are kept in a small file in `~/Library/Application Support/Expat`. Switch **Count data usage** off and nothing is counted or saved. Traffic while Expat was not running is not counted.

**Speed test** measures your connection when you press **Start**. By default it uses Cloudflare's public test servers: it checks the round trip time, then downloads, then uploads, and shows which server answered (city and code) and your network provider. In the settings you choose:

- **Longest each way**: 5 to 60 seconds
- **Data**: *Automatic* starts small and grows to what your connection can use, up to the limit. *Fixed* moves exactly the size you pick
- **Data limit or size**: 10 MB up to 1000 MB each way
- **Connections**: 1, 4 or 6 at once, as a fast line needs several

A test can use up to twice the limit, because it goes both ways, and Expat says so before you start. **Apple** is the other choice: Apple's own `networkQuality` test against Apple's servers, which picks its own amount of data. Your last ten results are kept.

**Settings**

| Setting | What it means |
| --- | --- |
| Units | MB/s, like file sizes, or Mb/s, like internet plans |
| Refresh every | How often the figures change |
| Record graphs while closed | Keeps the graphs going when the panel is shut |
| Show in the menu bar | A separate item next to Expat's icon with your traffic |
| Font, size, weight, italic, text color | The item's lettering |
| Interface, Smooth the figures | Which connection is measured, and whether numbers are steadied |
| Shows, Style, Icons, Color, Compact | How that item looks. The preview changes as you choose |
| Background | Transparent, or a solid color behind the item (black, white, graphite, a color of your own), with a shape and an opacity. Lettering turns light or dark to stay readable |

## System

The **System** tab shows how busy your Mac is: processor, graphics and memory, temperatures, power draw, battery health and the apps using the most energy.

**Settings**

| Setting | What it means |
| --- | --- |
| Temperature | Celsius or Fahrenheit |
| Refresh every | How often the figures change |
| Show in the menu bar | A separate item next to Expat's icon with the figures you choose |
| Font, size, weight, italic, text color | The item's lettering |
| Style, Marks, Color by load, Compact | How that item looks |
| Figures | What the item shows, and in which order |
| Cards in the panel | What the System tab shows |

A Mac without a battery or fan says so.

## Uninstaller

Dragging an app to the Trash leaves its files behind. This removes them too.

1. Open the panel and click **Uninstall an app…**.
2. Drop an app on the box, or pick one from the list.
3. Look through the files. Each says why it was found. Ticked ones are certainly the app's; read the rest before ticking them. The arrow at the top (**All apps**, or Command and [) goes back to the list.
4. Click **Move to Trash**.

**What to expect**

- Nothing is deleted. You can put it all back from the Trash until you empty it.
- An open app is quit first.
- Apple's apps and Expat itself cannot be removed here.
- Items owned by the system ask for your password before they go to the Trash. macOS may also ask you to allow Expat to change other apps.

## General settings

**Appearance** sets how Expat's window and panel look: *System* follows macOS, or you can keep it *Light* or *Dark* whatever macOS is set to.

| Setting | What it means |
| --- | --- |
| Launch at Login | Starts Expat when you turn on your Mac and log in |
| Start hidden at login | Starts quietly, without opening the settings window |
| Show Dock icon | Shows Expat in the Dock |
| Show menu bar icon | Shows Expat in the menu bar |
| Check now | Looks for a newer version |
| Check for updates automatically | Looks twice a day. Installing is always up to you |
| Skip this version | Stops the pop-up for the version on offer. It stays available here |

Hid both icons? Just open Expat from Applications again and the settings window comes back.

**Search.** Press ⌘F, or click the box at the top of the sidebar, and type. Every setting is searched, and choosing a result opens its page and lights up the setting. ↑ and ↓ move through the results, Return opens one and Esc clears the box.

**Window size.** The settings window can be resized and remembers its size. When it is narrow, the sidebar becomes a column of icons.

**Moving to a new Mac.** *Export settings* saves your choices to a file. On the other Mac, *Import settings* reads it, asks you to confirm, and restarts Expat. The file holds your choices only, not what Expat has seen (such as data use history), and not Accessibility access, which you grant again on the new Mac.

## Common questions

**Nothing is happening. Why?**
Check two things: the feature is switched on, and Expat is allowed under Accessibility. The **General** tab tells you if access is missing.

**It stopped working after an update.**
Your Mac sometimes forgets the permission when an app is updated. In the Accessibility list, select Expat, click **-** to remove it, then add it again.

**Will it slow down my Mac?**
No. Expat is small and only does something when you move or click the mouse.

**Does it collect anything about me?**
No. Expat goes online only to ask GitHub whether there is a newer version (twice a day), which you can switch off, and to run speed tests you start, which go to Cloudflare's test servers unless you chose Apple's test. Nothing about you is sent.

**A window came to the front when I didn't want it to.**
Check that **Bring hovered window to front** is off. Some apps, like IntelliJ IDEA, may still move forward on their own.

**I clicked a Dock icon and nothing happened.**
The app's window is probably on another screen. Use its button on the Taskbar there, or set **A click minimizes** to **Every screen** in the Dock Click tab.

**I clicked a Dock icon and the app came forward instead of minimizing.**
That happens when another window was covering it. Click the icon once more and it minimizes.

## Updating Expat

When there is a new version, Expat tells you once with a small notice under the menu bar icon (at most twice a day), puts a blue dot on the icon, and turns the version next to its name blue. Choose **Update** in the notice or the panel, or **Update now** on the General page. A progress bar shows the download with a percentage, then Expat checks it, installs it and restarts. You can cancel the download. **Later** closes the notice, **Skip this version** stops it for good for that version.

The version number sits next to Expat in the panel and the settings sidebar. Click it to see update details.

**Coming from 0.4.0 or earlier?** Do it by hand this once:

1. Right-click the menu bar icon and choose **Quit Expat**.
2. Download the new version and drag it into Applications, replacing the old one.
3. Open Expat.
4. In the Accessibility list, select Expat, click **-** to remove it, then add it again.

Your settings stay as they were.

## Upgrading from HoverFocus

Expat is the new name for HoverFocus. Your settings come with you.

1. Quit HoverFocus.
2. Follow the steps in [Getting started](#getting-started).
3. Move the old HoverFocus app to the Trash.
4. In the Accessibility list, remove HoverFocus.
5. If you had **Launch at Login** on, check that it still is.

## Removing Expat

1. In **Settings**, turn off **Launch at Login**.
2. Right-click the menu bar icon and choose **Quit Expat**.
3. Move Expat from Applications to the Trash.
4. In the Accessibility list, remove Expat.

## Still stuck?

[Tell us what happened](https://github.com/jhrahman/expat/issues). Say which app you were using and what you expected to see.
