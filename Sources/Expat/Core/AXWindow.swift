import Cocoa
import ApplicationServices

/// A window of another app, through Accessibility. Calls block on that app, so keep them off the main thread.
struct AXWindow {
    let element: AXUIElement
    let id: CGWindowID
    private let app: AXUIElement

    /// The app's ordinary windows, front to back. Dialogs, popups and anything else are left out.
    static func standardWindows(pid: pid_t) -> [AXWindow] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        let windows: [AXUIElement] = attribute(app, kAXWindowsAttribute) ?? []
        return windows.compactMap { element in
            // A minimized window reports itself as a dialog.
            let subrole: String? = attribute(element, kAXSubroleAttribute)
            let minimized: Bool = attribute(element, kAXMinimizedAttribute) ?? false
            guard subrole == kAXStandardWindowSubrole || minimized, let id = SkyLight.windowID(of: element) else { return nil }
            return AXWindow(element: element, id: id, app: app)
        }
    }

    /// Everything the app lists as a window, or nil if it is not answering (as while it animates one).
    static func listed(pid: pid_t) -> [AXWindow]? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard let windows: [AXUIElement] = attribute(app, kAXWindowsAttribute) else { return nil }
        // While the screen is locked an app answers with itself in place of its windows, which is no
        // answer at all: taken at its word, it would seem to have none.
        if windows.contains(where: { attribute($0, kAXRoleAttribute) == kAXApplicationRole }) { return nil }
        return windows.compactMap { element in SkyLight.windowID(of: element).map { AXWindow(element: element, id: $0, app: app) } }
    }

    /// Whether the app is the active one, asked of the app itself.
    static func isActive(pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        return attribute(app, kAXFrontmostAttribute) == true
    }

    /// The window of the app that has focus.
    static func focusedID(pid: pid_t) -> CGWindowID? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard let window: AXUIElement = attribute(app, kAXFocusedWindowAttribute) else { return nil }
        return SkyLight.windowID(of: window)
    }

    var title: String { Self.attribute(element, kAXTitleAttribute) ?? "" }
    /// An ordinary window, as opposed to a dialog, popup or panel. A minimized one says it is a dialog.
    var isStandard: Bool { Self.attribute(element, kAXSubroleAttribute) == kAXStandardWindowSubrole }

    func close() {
        guard let button: AXUIElement = Self.attribute(element, kAXCloseButtonAttribute) else { return }
        AXUIElementPerformAction(button, kAXPressAction as CFString)
    }

    static func standard(id: CGWindowID, pid: pid_t) -> AXWindow? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        let windows: [AXUIElement] = attribute(app, kAXWindowsAttribute) ?? []
        guard let element = windows.first(where: { SkyLight.windowID(of: $0) == id }),
              attribute(element, kAXSubroleAttribute) == kAXStandardWindowSubrole else { return nil }
        return AXWindow(element: element, id: id, app: app)
    }

    var isMinimized: Bool { Self.attribute(element, kAXMinimizedAttribute) == true }

    func setMinimized(_ minimized: Bool) {
        AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, minimized ? kCFBooleanTrue : kCFBooleanFalse)
    }

    /// Only works while the window's app is active.
    func raise() {
        AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    }

    var frame: CGRect? {
        guard let p: AXValue = Self.attribute(element, kAXPositionAttribute),
              let s: AXValue = Self.attribute(element, kAXSizeAttribute) else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p, .cgPoint, &origin), AXValueGetValue(s, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    var isFullScreen: Bool { Self.attribute(element, "AXFullScreen") == true }

    var canMoveAndResize: Bool {
        [kAXPositionAttribute, kAXSizeAttribute].allSatisfy {
            var settable = DarwinBoolean(false)
            return AXUIElementIsAttributeSettable(element, $0 as CFString, &settable) == .success && settable.boolValue
        }
    }

    func setSize(_ size: CGSize) {
        var s = size
        guard let value = AXValueCreate(.cgSize, &s) else { return }
        AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value)
    }

    func setPosition(_ origin: CGPoint) {
        var p = origin
        guard let value = AXValueCreate(.cgPoint, &p) else { return }
        AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value)
    }

    /// Position, size, then position again: a window crossing displays is first clamped to the old one.
    /// Some apps still hold the size of the display they came from, so the size is asked for once more if
    /// the window did not take it.
    func setFrame(_ frame: CGRect) {
        withoutEnhancedInterface {
            setPosition(frame.origin)
            setSize(frame.size)
            setPosition(frame.origin)
            if let now = self.frame, abs(now.width - frame.width) > 4 || abs(now.height - frame.height) > 4 {
                setSize(frame.size)
                setPosition(frame.origin)
            }
        }
    }

    /// Chromium and Electron animate or ignore resizes while this assistive-app flag is on.
    private func withoutEnhancedInterface(_ body: () -> Void) {
        let name = "AXEnhancedUserInterface"
        let enhanced: Bool = Self.attribute(app, name) ?? false
        if enhanced { AXUIElementSetAttributeValue(app, name as CFString, kCFBooleanFalse) }
        body()
        if enhanced { AXUIElementSetAttributeValue(app, name as CFString, kCFBooleanTrue) }
    }

    private static func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }
}
