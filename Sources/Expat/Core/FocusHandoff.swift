import Cocoa

/// When an active app's window is minimized, macOS gives focus to another window of that app and brings it to
/// the front, over whatever was there (on any screen). Windows goes back to what you were using instead, so
/// focus is handed to that first.
enum FocusHandoff {
    /// Call just before minimizing `ids`, off the main thread. Nothing happens unless the app is active and
    /// has another window on screen that macOS could pull forward.
    static func beforeMinimizing(_ ids: Set<CGWindowID>, of pid: pid_t) {
        let windows = WindowDetector.orderedWindows().filter {
            $0.pid != ProcessInfo.processInfo.processIdentifier && $0.bounds.width > 100 && $0.bounds.height > 100
        }
        guard windows.contains(where: { $0.pid == pid && !ids.contains($0.id) }), AXWindow.isActive(pid: pid),
              let next = windows.first(where: { !ids.contains($0.id) && AXWindow.standard(id: $0.id, pid: $0.pid) != nil })
        else { return }
        // Focus without raising: the order of the windows stays as it is.
        guard SkyLight.focusWithoutRaise(pid: next.pid, windowID: next.id, currentWindowID: next.pid == pid ? ids.first : nil)
        else { return }
        Log.debug("focus handed to window \(next.id) of pid \(next.pid) before minimizing")
        // Give the app time to learn it is no longer the active one.
        for _ in 0..<20 where next.pid != pid && AXWindow.isActive(pid: pid) { usleep(10_000) }
    }

    /// Clicking a Dock icon makes macOS bring all of the app's windows forward, on every screen. This puts
    /// back what was on top, going by `before`, the window order from before the click. `moving` are the windows
    /// being minimized or restored; screens in `except` are left as they now are.
    static func putBack(_ before: [HoverWindow], moving: Set<CGWindowID>, of pid: pid_t, displays: [Display],
                        except: Set<Int> = [], focusNext: Bool) {
        let windows = before.filter {
            $0.pid != ProcessInfo.processInfo.processIdentifier && $0.bounds.width > 100 && $0.bounds.height > 100
                && !moving.contains($0.id)
        }
        let others = windows.filter { $0.pid == pid }
        guard !others.isEmpty else { return }
        var wanted: [HoverWindow] = []
        for index in displays.indices where !except.contains(index) {
            if let top = windows.first(where: { ScreenGeometry.index(of: $0.bounds, in: displays) == index }), top.pid != pid,
               others.contains(where: { $0.bounds.intersects(top.bounds) }) {
                wanted.append(top)
            }
        }
        // Last, so that it ends up with the focus: what was next in line before the click.
        if focusNext, let next = windows.first {
            wanted.removeAll { $0.id == next.id }
            wanted.append(next)
        }
        for window in wanted {
            guard let ax = AXWindow.standard(id: window.id, pid: window.pid),
                  SkyLight.focusWithoutRaise(pid: window.pid, windowID: window.id, currentWindowID: nil) else { continue }
            // Raising only works once its app is the active one.
            for _ in 0..<15 where !AXWindow.isActive(pid: window.pid) { usleep(10_000) }
            ax.raise()
            Log.debug("put window \(window.id) of pid \(window.pid) back on top")
        }
    }
}
