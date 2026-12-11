import Cocoa
import ApplicationServices

/// Asks the Dock which app icon is at a point. Blocks on the Dock, so keep it off the main thread.
enum DockItem {
    /// The bundle of the application icon at `point` (CG coordinates). Nil for folders, the Trash,
    /// minimized-window tiles, separators and anywhere outside the Dock.
    static func application(at point: CGPoint) -> URL? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &element) == .success, let element else { return nil }
        var subrole: CFTypeRef?, url: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        guard subrole as? String == "AXApplicationDockItem",
              AXUIElementCopyAttributeValue(element, kAXURLAttribute as CFString, &url) == .success else { return nil }
        return url as? URL
    }
}
