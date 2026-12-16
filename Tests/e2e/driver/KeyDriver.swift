import Carbon.HIToolbox
import Cocoa

// Keyboard events for the end-to-end tests. Only ever sent while a probe window has the focus.

private let keySource = CGEventSource(stateID: .hidSystemState)

/// What a real arrow key adds to its flags. Without them a global hot key does not fire.
private func keyFlags(_ code: Int, _ flags: CGEventFlags) -> CGEventFlags {
    [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow].contains(code) ? flags.union([.maskSecondaryFn, .maskNumericPad]) : flags
}

/// A key press, down then up, with the given modifiers held.
func pressKey(_ code: Int, flags: CGEventFlags = [], hold: TimeInterval = 0.03) {
    for down in [true, false] {
        guard let event = CGEvent(keyboardEventSource: keySource, virtualKey: CGKeyCode(code), keyDown: down) else { continue }
        event.flags = keyFlags(code, flags)
        event.post(tap: .cghidEventTap)
        wait(down ? hold : 0.03)
    }
}

/// Only the key going down or up, for holds.
func keyEdge(_ code: Int, down: Bool, flags: CGEventFlags = []) {
    guard let event = CGEvent(keyboardEventSource: keySource, virtualKey: CGKeyCode(code), keyDown: down) else { return }
    event.flags = keyFlags(code, flags)
    event.post(tap: .cghidEventTap)
}

/// A modifier going down or up, as a flags-changed event.
func modifier(_ code: Int, down: Bool, flags: CGEventFlags) {
    guard let event = CGEvent(keyboardEventSource: keySource, virtualKey: CGKeyCode(code), keyDown: down) else { return }
    event.type = .flagsChanged
    event.flags = flags
    event.post(tap: .cghidEventTap)
    wait(0.03)
}

/// Runs `body` with a modifier held.
func holding(_ code: Int, _ flag: CGEventFlags, _ body: () -> Void) {
    modifier(code, down: true, flags: flag)
    body()
    modifier(code, down: false, flags: [])
}

/// The Expat panel and tile windows at a level, by the dev app's windows.
func devWindows(at level: CGWindowLevelKey) -> [CGRect] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.filter { $0[kCGWindowOwnerName as String] as? String == "Expat Dev" && $0[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(level)) }
        .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
}

func alive(_ probe: Probe) -> Bool { kill(probe.pid, 0) == 0 }

/// The green button of a probe's first window, asked through Accessibility: its center, and whether it is enabled.
func greenButtonCenter(of probe: Probe) -> (point: CGPoint, enabled: Bool)? {
    let app = AXUIElementCreateApplication(probe.pid)
    var windows: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windows) == .success,
          let window = (windows as? [AXUIElement])?.first else { return nil }
    var button: CFTypeRef?
    guard AXUIElementCopyAttributeValue(window, "AXFullScreenButton" as CFString, &button) == .success, let element = button else { return nil }
    let item = element as! AXUIElement
    var position: CFTypeRef?, size: CFTypeRef?, enabled: CFTypeRef?
    AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &position)
    AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &size)
    AXUIElementCopyAttributeValue(item, kAXEnabledAttribute as CFString, &enabled)
    var origin = CGPoint.zero, extent = CGSize.zero
    guard let position, let size, AXValueGetValue(position as! AXValue, .cgPoint, &origin),
          AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
    return (CGPoint(x: origin.x + extent.width / 2, y: origin.y + extent.height / 2), enabled as? Bool == true)
}
