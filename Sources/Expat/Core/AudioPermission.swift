import Foundation

/// "System Audio Recording": macOS requires it before an app's sound can be taken and played back quieter
/// or louder. There is no public way to ask about it, so the system's own call is looked up.
enum AudioPermission {
    enum Status { case granted, denied, unknown }

    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int
    private typealias Request = @convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void

    private static let service = "kTCCServiceAudioCapture" as CFString
    private static let framework = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_LAZY)

    private static func load<T>(_ name: String, as: T.Type) -> T? {
        guard let framework, let symbol = dlsym(framework, name) else { return nil }
        return unsafeBitCast(symbol, to: T.self)
    }

    /// Without the call, assume it may be tried: macOS then asks by itself.
    static var status: Status {
        guard let preflight = load("TCCAccessPreflight", as: Preflight.self) else { return .granted }
        switch preflight(service, nil) {
        case 0: return .granted
        case 1: return .denied
        default: return .unknown
        }
    }

    static func request(_ done: @escaping () -> Void) {
        guard let request = load("TCCAccessRequest", as: Request.self) else { return done() }
        request(service, nil) { _ in DispatchQueue.main.async(execute: done) }
    }
}
