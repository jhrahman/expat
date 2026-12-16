import Cocoa
import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let settings = AppSettings.shared
    private let permission = AccessibilityPermission.shared
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private lazy var panel = MenuPanel(statusItem: statusItem)
    private var window: NSWindow?
    private var bag = Set<AnyCancellable>()
    private var launchedAtLogin = false
    private static let frameKey = "settingsFrame"

    func applicationWillFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        launchedAtLogin = event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
            == OSType(keyAELaunchedAsLogInItem)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEV
        // The dev build runs from build/, and tests need a way to trigger the sleep/display-change reset.
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(resetUtilities),
            name: Notification.Name("com.hoverfocus.app.dev.reset"), object: nil, suspensionBehavior: .deliverImmediately)
        if let i = CommandLine.arguments.firstIndex(of: "--render"), i + 1 < CommandLine.arguments.count {
            RenderMode.run(into: CommandLine.arguments[i + 1])
        }
        if CommandLine.arguments.contains("--measure") { RenderMode.measure() }
        if let i = CommandLine.arguments.firstIndex(of: "--shots"), i + 1 < CommandLine.arguments.count {
            RenderMode.shots(into: CommandLine.arguments[i + 1])
        }
        #else
        if MoveToApplications.offerIfNeeded() { return }
        #endif

        AppSettings.apply(settings.appearance)
        buildMainMenu()
        buildStatusItem()
        #if !DEV
        // Test builds stay off the network.
        Updater.shared.start()
        #endif
        for utility in Registry.utilities {
            utility.power.$isOn.sink { [weak self] _ in DispatchQueue.main.async { self?.settingsChanged() } }.store(in: &bag)
        }
        settings.$showDockIcon.sink { [weak self] _ in DispatchQueue.main.async { self?.settingsChanged() } }.store(in: &bag)
        settings.$showMenuBarIcon.sink { [weak self] _ in DispatchQueue.main.async { self?.settingsChanged() } }.store(in: &bag)
        permission.$isTrusted.sink { [weak self] _ in DispatchQueue.main.async { self?.settingsChanged() } }.store(in: &bag)

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(resetUtilities), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resetUtilities),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)

        // Ask for Accessibility once, on first run; afterwards the settings window explains.
        if !permission.isTrusted && !UserDefaults.standard.bool(forKey: "promptedAccessibility") {
            UserDefaults.standard.set(true, forKey: "promptedAccessibility")
            permission.requestPrompt()
        }

        #if DEV
        if CommandLine.arguments.contains("--hidden") { return }
        if CommandLine.arguments.contains("--light") { NSApp.appearance = NSAppearance(named: .aqua) }
        #endif
        if !(launchedAtLogin && settings.startHiddenAtLogin && permission.isTrusted) { showSettings() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        saveWindowFrame()
    }

    private func saveWindowFrame() {
        guard let window else { return }
        UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: Self.frameKey)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    private func buildStatusItem() {
        let icon = Theme.image("expat-menubar")
        icon.size = NSSize(width: 18, height: 18)
        icon.isTemplate = true
        icon.accessibilityDescription = "Expat"
        statusItem.button?.image = icon
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusClicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        // A blue dot on the icon while there is an update to install.
        let dot = NSView(frame: NSRect(x: 0, y: 0, width: 7, height: 7))
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3.5
        dot.layer?.backgroundColor = NSColor(srgbRed: 0x2F / 255, green: 0x7F / 255, blue: 0xEE / 255, alpha: 1).cgColor
        dot.isHidden = true
        if let button = statusItem.button {
            dot.frame.origin = NSPoint(x: button.bounds.maxX - 9, y: button.bounds.maxY - 9)
            dot.autoresizingMask = [.minXMargin, .minYMargin]
            button.addSubview(dot)
        }
        Updater.shared.$state.receive(on: DispatchQueue.main).sink { _ in dot.isHidden = Updater.shared.release == nil }.store(in: &bag)
        Updater.shared.onNotice = { UpdateNotice.shared.show($0) }
        UpdateNotice.shared.anchor = { [weak self] in
            guard let button = self?.statusItem.button, self?.statusItem.isVisible == true, let window = button.window else { return nil }
            return window.convertToScreen(button.convert(button.bounds, to: nil))
        }
        SettingsRouter.shared.open = { [weak self] tab in
            self?.panel.close()
            if let tab { SettingsRouter.shared.selection = tab }
            self?.showSettings()
        }
        SettingsRouter.shared.closePanel = { [weak self] in self?.panel.close() }
        SettingsRouter.shared.holdPointer = { [weak self] in self?.panel.holdPointer() }
        SettingsRouter.shared.showPanel = { [weak self] tab, anchor in self?.panel.toggle(tab: tab, under: anchor) }
        settingsChanged()
    }

    /// A click opens the panel; a right click, or a Control click, a short menu.
    @objc private func statusClicked() {
        let event = NSApp.currentEvent
        guard event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true else { return panel.toggle() }
        panel.close()
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Quit Expat", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func settingsChanged() {
        statusItem.isVisible = settings.showMenuBarIcon
        let policy: NSApplication.ActivationPolicy = settings.showDockIcon ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
        var on: [Utility] = []
        for utility in Registry.utilities {
            // Without access a utility can do nothing, and an event tap must not outlive it.
            let allowed = permission.isTrusted || !utility.permissions.contains(.accessibility)
            if utility.power.isOn && allowed { utility.start(); on.append(utility) } else { utility.stop() }
        }
        // Dimmed when nothing is running.
        statusItem.button?.appearsDisabled = on.isEmpty
    }

    /// Without a main menu, the usual shortcuts (close, minimize, quit, settings) do nothing.
    private func buildMainMenu() {
        let app = NSMenu()
        app.addItem(withTitle: "About Expat", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Expat", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit Expat", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let windows = NSMenu(title: "Window")
        windows.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let bar = NSMenu()
        for menu in [app, windows] {
            let item = NSMenuItem()
            item.submenu = menu
            bar.addItem(item)
        }
        NSApp.mainMenu = bar
    }

    @objc private func resetUtilities() {
        Registry.utilities.forEach { $0.reset() }
        permission.refresh()
    }

    @objc func showSettings() {
        if window == nil {
            #if DEV
            if let i = CommandLine.arguments.firstIndex(of: "--tab"), i + 1 < CommandLine.arguments.count {
                SettingsRouter.shared.selection = CommandLine.arguments[i + 1]
            }
            #endif
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            w.title = "Expat"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.contentMinSize = NSSize(width: 600, height: 440)
            w.setContentSize(NSSize(width: 900, height: 640))
            w.center()
            // Back where it was last time, if that is still on a screen. (AppKit's own frame restoring moves
            // the window to whichever display is current.)
            if let saved = UserDefaults.standard.string(forKey: Self.frameKey).map(NSRectFromString),
               NSScreen.screens.contains(where: { $0.visibleFrame.intersects(saved) }) {
                w.setFrame(saved, display: false)
            }
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// The settings window is rarely open, so its views are freed rather than kept around.
    func windowWillClose(_ notification: Notification) {
        saveWindowFrame()
        window?.contentViewController = nil
        window = nil
        SettingsRouter.shared.selection = SettingsRouter.general
        Memory.trim()
    }
}
