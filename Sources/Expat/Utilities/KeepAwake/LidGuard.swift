import Foundation

/// Keeping awake with the lid closed. macOS only allows that through `pmset`, as administrator: the
/// password is asked once per session, and a small watcher restores sleeping however the session ends.
final class LidGuard {
    var pmset = "/usr/bin/pmset"
    /// Runs a script as administrator, which asks for the password. False if refused.
    var authorize: (String) -> Bool = { script in
        let escaped = script.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", "do shell script \"\(escaped)\" with prompt "
                             + "\"Expat needs an administrator to keep this Mac awake with the lid closed.\" with administrator privileges"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    let flag = FileManager.default.temporaryDirectory.appendingPathComponent("expat-lid-\(ProcessInfo.processInfo.processIdentifier)")
    private let queue = DispatchQueue(label: "expat.lid")
    /// Main thread.
    private(set) var engaged = false
    private var asking = false

    /// Calls `done` with whether the lid can now be closed. Asks nothing if it already can.
    func engage(done: @escaping (Bool) -> Void) {
        guard !engaged, !asking else { return }
        asking = true
        // There before the watcher starts looking for it.
        FileManager.default.createFile(atPath: flag.path, contents: nil)
        let script = KeepAwakeRules.lidScript(pmset: pmset, pid: ProcessInfo.processInfo.processIdentifier, flag: flag.path)
        queue.async {
            let granted = self.authorize(script)
            DispatchQueue.main.async {
                self.asking = false
                // Released while the password was being asked for.
                let wanted = FileManager.default.fileExists(atPath: self.flag.path)
                self.engaged = granted && wanted
                if !granted { try? FileManager.default.removeItem(at: self.flag) }
                done(granted)
            }
        }
    }

    /// The watcher sees the flag go and allows sleeping again: no second password.
    func release() {
        engaged = false
        try? FileManager.default.removeItem(at: flag)
    }

    /// Whether sleeping is switched off system-wide, as after a restart that the watcher did not survive.
    func sleepDisabled() -> Bool {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: pmset)
        process.arguments = ["-g"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return text.split(separator: "\n").contains { line in
            let fields = line.split(whereSeparator: \.isWhitespace)
            return fields.first == "SleepDisabled" && fields.last == "1"
        }
    }

    /// Allows sleeping again, with a password.
    func restore(done: @escaping (Bool) -> Void) {
        let script = "\(KeepAwakeRules.quoted(pmset)) -a disablesleep 0"
        queue.async {
            let granted = self.authorize(script)
            DispatchQueue.main.async { done(granted) }
        }
    }
}
