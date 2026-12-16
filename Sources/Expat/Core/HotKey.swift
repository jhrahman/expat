import Carbon
import Cocoa

/// Global keyboard shortcuts through Carbon's `RegisterEventHotKey`. They need no permission and no event tap,
/// and cost nothing until pressed. Main thread only.
final class HotKeys {
    static let shared = HotKeys()

    /// Modifier bits in Carbon's terms.
    static let control = UInt32(controlKey), option = UInt32(optionKey), command = UInt32(cmdKey), shift = UInt32(shiftKey)

    private var handlers: [UInt32: () -> Void] = [:]
    private var owned: [String: [EventHotKeyRef]] = [:]
    private var nextID: UInt32 = 1
    private var eventHandler: EventHandlerRef?
    private static let signature = OSType(0x4558_5054) // "EXPT"

    /// Replaces everything `owner` had registered with these shortcuts. Returns how many another app already
    /// holds, which macOS refuses.
    @discardableResult
    func register(_ owner: String, _ keys: [(keyCode: Int, modifiers: UInt32, handler: () -> Void)]) -> Int {
        unregister(owner)
        guard !keys.isEmpty else { return 0 }
        var refused = 0
        installHandler()
        for key in keys {
            let id = nextID
            nextID += 1
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(UInt32(key.keyCode), key.modifiers, EventHotKeyID(signature: Self.signature, id: id),
                                             GetApplicationEventTarget(), 0, &ref)
            guard status == noErr, let ref else {
                Log.debug("hot key \(key.keyCode) was refused: \(status)")
                refused += 1
                continue
            }
            handlers[id] = key.handler
            owned[owner, default: []].append(ref)
        }
        return refused
    }

    func unregister(_ owner: String) {
        for ref in owned[owner] ?? [] { UnregisterEventHotKey(ref) }
        owned[owner] = nil
        // Forget the handlers of keys nobody holds any more.
        if owned.isEmpty {
            handlers = [:]
            if let eventHandler { RemoveEventHandler(eventHandler) }
            eventHandler = nil
        }
    }

    private func installHandler() {
        guard eventHandler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            if id.signature == HotKeys.signature { HotKeys.shared.handlers[id.id]?() }
            return noErr
        }, 1, &spec, nil, &eventHandler)
    }
}
