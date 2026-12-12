import Foundation

enum KeepAwakeRules {
    enum Mode: String, CaseIterable, Identifiable {
        case untilOff, timer, conditions
        var id: String { rawValue }
        var label: String {
            switch self {
            case .untilOff: return "Until off"
            case .timer: return "For a time"
            case .conditions: return "Only while…"
            }
        }
    }

    /// What the Mac is doing right now.
    struct Situation: Equatable {
        /// The names of the chosen apps that are running.
        var apps: [String] = []
        var onPower = false
        var externalDisplay = false
        /// 0 to 1; nil without a battery.
        var battery: Double?
    }

    struct Choices: Equatable {
        var mode = Mode.untilOff
        /// With `conditions`: any one of those switched on is enough.
        var onPower = false
        var externalDisplay = false
        var stopOnLowBattery = true
    }

    enum Verdict: Equatable {
        case awake(String)
        /// Switched on, but not holding the Mac awake just now.
        case waiting(String)
        /// The time is up.
        case expired
    }

    static let lowBattery = 0.2

    static func verdict(_ choices: Choices, _ now: Situation, remaining: TimeInterval?) -> Verdict {
        if choices.mode == .timer, let remaining, remaining <= 0 { return .expired }
        if choices.stopOnLowBattery && !now.onPower, let battery = now.battery, battery <= lowBattery {
            return .waiting("Paused: the battery is low")
        }
        switch choices.mode {
        case .untilOff:
            return .awake("Awake until you switch it off")
        case .timer:
            return .awake("Awake for \(duration(remaining ?? 0)) more")
        case .conditions:
            var reasons: [String] = []
            if !now.apps.isEmpty { reasons.append("\(now.apps.joined(separator: ", ")) running") }
            if choices.onPower && now.onPower { reasons.append("plugged in") }
            if choices.externalDisplay && now.externalDisplay { reasons.append("a display is connected") }
            return reasons.isEmpty ? .waiting("Waiting: nothing you chose is happening")
                                   : .awake("Awake: \(reasons.joined(separator: ", "))")
        }
    }

    /// "2 h 5 min", "45 min", "less than a minute".
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 1 { return "less than a minute" }
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }

    /// Text safe inside single quotes in a shell script.
    static func quoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Run once as administrator: stops the Mac sleeping with its lid closed, and leaves behind a watcher
    /// which allows it again as soon as `flag` is deleted or Expat is gone, however it went.
    static func lidScript(pmset: String, pid: Int32, flag: String) -> String {
        let tool = quoted(pmset), file = quoted(flag)
        // Only the watcher goes to the background: a failing pmset must be seen to fail.
        return "\(tool) -a disablesleep 1 || exit 1; (while kill -0 \(pid) 2>/dev/null && [ -e \(file) ]; do sleep 2; done; "
            + "\(tool) -a disablesleep 0; rm -f \(file)) >/dev/null 2>&1 &"
    }
}
