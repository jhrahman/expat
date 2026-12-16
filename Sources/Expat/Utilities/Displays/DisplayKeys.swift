import Cocoa

/// Catches the brightness and volume keys when Expat is to handle them. It needs Accessibility, and only
/// runs while a setting asks for it.
final class DisplayKeys {
    private var tap: EventTap?
    private let model: DisplayModel
    private let osd = DisplayOSD()

    init(model: DisplayModel = .shared) {
        self.model = model
    }

    var isRunning: Bool { tap?.isRunning == true }

    func update(wanted: Bool) {
        guard wanted && AXIsProcessTrusted() else {
            tap?.stop()
            tap = nil
            return
        }
        guard tap == nil, let system = CGEventType(rawValue: 14) else { return } // system-defined events
        // Swallowing is returning nil, so a gone `self` is the only time the event is handed back untouched.
        let tap = EventTap(types: [system]) { [weak self] _, event in
            guard let self else { return event }
            return self.handle(event)
        }
        if tap.start() { self.tap = tap }
    }

    /// On the tap's thread: only media keys go to the main thread, everything else passes straight through.
    private func handle(_ event: CGEvent) -> CGEvent? {
        guard let cocoa = NSEvent(cgEvent: event),
              let press = DisplayRules.key(subtype: Int(cocoa.subtype.rawValue), data: cocoa.data1) else { return event }
        let toDisplay = AudioOutput.isDisplay
        let pointer = event.location
        let handled = DispatchQueue.main.sync { () -> Bool in
            // The release of a key that was taken goes too, so macOS never sees half a press.
            guard press.down else { return taken.remove(press.key) != nil }
            let used = model.press(press.key, at: pointer, soundToDisplay: toDisplay) { state, key, level in
                osd.show(level, key: key, on: state.id)
            }
            if used { taken.insert(press.key) }
            return used
        }
        return handled ? nil : event
    }

    private var taken: Set<DisplayRules.Key> = []
}
