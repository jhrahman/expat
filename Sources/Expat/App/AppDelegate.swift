import Cocoa
import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let settings = AppSettings.shared
    private let permission = AccessibilityPermission.shared
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var utilityItems: [NSMenuItem] = []
    private var window: NSWindow?
    private var bag = Set<AnyCancellable>()
    private var launchedAtLogin = false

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
        #else
        if MoveToApplications.offerIfNeeded() { return }
        #endif

        buildStatusItem()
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

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    private func buildStatusItem() {
        let menu = NSMenu()
        utilityItems = Registry.utilities.map { utility in
            let item = NSMenuItem(title: utility.name, action: #selector(toggleUtility(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = utility.id
            menu.addItem(item)
            return item
        }
        menu.addItem(.separator())
        let prefs = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)
        menu.addItem(NSMenuItem(title: "Quit Expat", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
        let icon = Theme.image("expat-menubar")
        icon.size = NSSize(width: 18, height: 18)
        icon.isTemplate = true
        icon.accessibilityDescription = "Expat"
        statusItem.button?.image = icon
        settingsChanged()
    }

    private func settingsChanged() {
        statusItem.isVisible = settings.showMenuBarIcon
        let policy: NSApplication.ActivationPolicy = settings.showDockIcon ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
        for (utility, item) in zip(Registry.utilities, utilityItems) {
            item.state = utility.power.isOn ? .on : .off
            if utility.power.isOn { utility.start() } else { utility.stop() }
        }
        statusItem.button?.appearsDisabled = !(permission.isTrusted && Registry.utilities.contains { $0.power.isOn })
    }

    @objc private func toggleUtility(_ item: NSMenuItem) {
        Registry.utilities.first { $0.id == item.representedObject as? String }?.power.isOn.toggle()
    }

    @objc private func resetUtilities() {
        Registry.utilities.forEach { $0.reset() }
        permission.refresh()
    }

    @objc func showSettings() {
        if window == nil {
            var tab = SettingsView.general
            #if DEV
            if let i = CommandLine.arguments.firstIndex(of: "--tab"), i + 1 < CommandLine.arguments.count {
                tab = CommandLine.arguments[i + 1]
            }
            #endif
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(selection: tab)))
            w.title = "Expat"
            w.styleMask = [.titled, .closable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// The settings window is rarely open, so its views are freed rather than kept around.
    func windowWillClose(_ notification: Notification) {
        window?.contentViewController = nil
        window = nil
    }
}
