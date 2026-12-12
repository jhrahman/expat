import SwiftUI

/// The monitors only read while their views can be seen, so that has to be reported truthfully, inside a
/// popover too. A small window and popover show for a moment in the bottom left corner; neither takes focus.
func visibleSuite() {
    print("-- Visibility")
    guard !screenLocked else { return skip("visibility: the screen is locked, so nothing can be seen") }
    var seen: [Bool] = []
    let window = NSWindow(contentRect: NSRect(x: 4, y: 4, width: 24, height: 24), styleMask: [.borderless],
                          backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 24, height: 24))
    NSApp.setActivationPolicy(.accessory)
    window.orderFrontRegardless()
    let popover = NSPopover()
    popover.behavior = .applicationDefined
    popover.animates = false
    popover.contentViewController = NSHostingController(rootView: Color.clear.frame(width: 40, height: 20)
        .onScreen { seen.append($0) })
    popover.show(relativeTo: window.contentView!.bounds, of: window.contentView!, preferredEdge: .maxY)
    check(eventually(3) { seen.last == true }, "a view in an open popover reports that it is seen")
    popover.close()
    popover.contentViewController = nil
    check(eventually(3) { seen.last == false }, "and that it is not once the popover closes")
    check(seen == [true, false], "exactly once each (\(seen))")
    window.orderOut(nil)
    NSApp.setActivationPolicy(.prohibited)
}
