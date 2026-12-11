# Expat user guide

Expat brings a few handy Windows habits to your Mac. This guide shows you how to use them.

[Back to the main page](README.md)

**In this guide**

- [Getting started](#getting-started)
- [Hover Focus](#hover-focus)
- [Window Snap](#window-snap)
- [Dock Click](#dock-click)
- [Scrolling](#scrolling)
- [General settings](#general-settings)
- [Common questions](#common-questions)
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

Once it's running, you'll see the Expat icon in the menu bar at the top of your screen. Click it to turn features on or off, or to open **Settings**.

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

Make a window fill the screen by dragging it to the top.

1. Grab a window by its title bar, the strip along the top.
2. Drag it to the very top of the screen.
3. When you see an outline, let go.

To get the old size back, drag the window down again.

**What to expect**

- The window fills the screen, but you can still see the menu bar and the Dock. It isn't full screen mode.
- Changed your mind? Move the mouse back down before letting go.
- It works on every screen you have connected.
- Some small windows and pop-up boxes have a fixed size, so they stay as they are.
- Expat forgets the old sizes when you quit it.

**Settings**

| Setting | What it means |
| --- | --- |
| Delay before preview | How long you hold the window at the top before the outline appears |
| Show preview overlay | Shows the outline of where the window will go |
| Restore size when dragged away | Gives a window its old size back when you drag it down |

Your Mac has a similar built-in option called **Drag windows to menu bar to fill screen**. If it's on, Expat tells you in this tab. Turn the Mac one off so the two don't get in each other's way.

## Dock Click

**Off until you turn it on.**

Click the Dock icon of the app you're using to tuck its windows away. Click it again to bring them back.

**What to expect**

- Clicking a different app's icon just switches to that app, like always.
- Right-click, long press, and clicks while holding Command, Option, Control or Shift work like they normally do.
- Folders and the Trash work like they normally do.
- Apps in full screen mode are left alone.

**Settings**

| Setting | What it means |
| --- | --- |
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

## General settings

| Setting | What it means |
| --- | --- |
| Launch at Login | Starts Expat when you turn on your Mac and log in |
| Start hidden at login | Starts quietly, without opening the settings window |
| Show Dock icon | Shows Expat in the Dock |
| Show menu bar icon | Shows Expat in the menu bar |

Hid both icons? Just open Expat from Applications again and the settings window comes back.

## Common questions

**Nothing is happening. Why?**
Check two things: the feature is switched on, and Expat is allowed under Accessibility. The **General** tab tells you if access is missing.

**It stopped working after an update.**
Your Mac sometimes forgets the permission when an app is updated. In the Accessibility list, select Expat, click **-** to remove it, then add it again.

**Will it slow down my Mac?**
No. Expat is small and only does something when you move or click the mouse.

**Does it collect anything about me?**
No. Expat never connects to the internet.

**A window came to the front when I didn't want it to.**
Check that **Bring hovered window to front** is off. Some apps, like IntelliJ IDEA, may still move forward on their own.

**I clicked a Dock icon and the app came forward instead of minimizing.**
That happens when another window was covering it. Click the icon once more and it minimizes.

## Upgrading from HoverFocus

Expat is the new name for HoverFocus. Your settings come with you.

1. Quit HoverFocus.
2. Follow the steps in [Getting started](#getting-started).
3. Move the old HoverFocus app to the Trash.
4. In the Accessibility list, remove HoverFocus.
5. If you had **Launch at Login** on, check that it still is.

## Removing Expat

1. In **Settings**, turn off **Launch at Login**.
2. Click the menu bar icon and choose **Quit Expat**.
3. Move Expat from Applications to the Trash.
4. In the Accessibility list, remove Expat.

## Still stuck?

[Tell us what happened](https://github.com/jhrahman/expat/issues). Say which app you were using and what you expected to see.
