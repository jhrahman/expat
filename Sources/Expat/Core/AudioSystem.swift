import CoreAudio
import Foundation

/// Reading Core Audio's objects.
enum AudioSystem {
    static let object = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    static func number(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = address(selector), value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector), size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    static func objects(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var address = address(selector), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &list) == noErr else { return [] }
        return list
    }

    /// Core Audio's object for a process.
    static func process(of pid: pid_t) -> AudioObjectID? {
        var address = address(0x6964_3270) // 'id2p', translate a process ID
        var pid = pid, object = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object) == noErr,
              object != 0 else { return nil }
        return object
    }

    /// Where sound goes now.
    static var outputDevice: (uid: String, name: String)? {
        guard let device = number(object, kAudioHardwarePropertyDefaultOutputDevice),
              let uid = string(device, kAudioDevicePropertyDeviceUID) else { return nil }
        return (uid, string(device, kAudioObjectPropertyName) ?? uid)
    }

    /// A change listener, removed when the returned closure is called.
    static func listen(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, _ changed: @escaping () -> Void) -> () -> Void {
        var address = address(selector)
        let block: AudioObjectPropertyListenerBlock = { _, _ in changed() }
        AudioObjectAddPropertyListenerBlock(id, &address, .main, block)
        return {
            var address = address
            AudioObjectRemovePropertyListenerBlock(id, &address, .main, block)
        }
    }
}

/// A process that Core Audio knows about.
struct AudioProcess: Equatable {
    let object: AudioObjectID
    let pid: pid_t
    let playing: Bool

    @available(macOS 14.2, *)
    static func all() -> [AudioProcess] {
        AudioSystem.objects(AudioSystem.object, kAudioHardwarePropertyProcessObjectList).compactMap { object in
            guard let pid = AudioSystem.number(object, kAudioProcessPropertyPID) else { return nil }
            return AudioProcess(object: object, pid: pid_t(pid),
                                playing: AudioSystem.number(object, kAudioProcessPropertyIsRunningOutput) == 1)
        }
    }

    private typealias ResponsibleFn = @convention(c) (pid_t) -> pid_t
    private static let responsible: ResponsibleFn? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        .map { unsafeBitCast($0, to: ResponsibleFn.self) }

    /// The app a process plays for. A program inside an app counts for it, as Chrome's helpers do. Safari's
    /// sound comes from a system helper outside any app, so there macOS is asked who it works for.
    static func app(of pid: pid_t) -> (name: String, path: String) {
        let own = bundle(of: pid)
        if own.path.hasSuffix(".app") { return own }
        guard let owner = responsible.map({ $0(pid) }), owner > 0, owner != pid else { return own }
        return bundle(of: owner)
    }

    private static func bundle(of pid: pid_t) -> (name: String, path: String) {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return ("", "") }
        return AppBundle.outermost(String(cString: buffer))
    }
}
