import Cocoa

/// The one global mouse monitor, shared by all utilities. It only asks for the events somebody has
/// subscribed to, and is removed when nobody has. Main thread only.
final class EventHub {
    static let shared = EventHub()

    private var subscribers: [String: (mask: NSEvent.EventTypeMask, handler: (NSEvent) -> Void)] = [:]
    private var monitor: Any?
    private var mask: NSEvent.EventTypeMask = []

    func subscribe(_ id: String, to mask: NSEvent.EventTypeMask, handler: @escaping (NSEvent) -> Void) {
        subscribers[id] = (mask, handler)
        update()
    }

    func unsubscribe(_ id: String) {
        subscribers[id] = nil
        update()
    }

    private func update() {
        let wanted = subscribers.values.reduce(into: NSEvent.EventTypeMask()) { $0.formUnion($1.mask) }
        guard wanted != mask else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        mask = wanted
        monitor = wanted.isEmpty ? nil : NSEvent.addGlobalMonitorForEvents(matching: wanted) { [weak self] event in
            guard let self else { return }
            let type = NSEvent.EventTypeMask(rawValue: 1 << event.type.rawValue)
            for subscriber in Array(self.subscribers.values) where subscriber.mask.contains(type) {
                subscriber.handler(event)
            }
        }
    }
}
