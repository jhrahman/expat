import Foundation

final class WindowSnapSettings: ObservableObject {
    static let shared = WindowSnapSettings()

    enum Dwell: Int, CaseIterable, Identifiable {
        case instant = 0, ms100 = 100, ms250 = 250, ms500 = 500
        var id: Int { rawValue }
        var label: String { self == .instant ? "Instant" : "\(rawValue) ms" }
        var seconds: TimeInterval { TimeInterval(rawValue) / 1000 }
    }

    private let defaults: UserDefaults
    let power: UtilitySwitch

    @Published var dwell: Dwell { didSet { defaults.set(dwell.rawValue, forKey: "snap.dwellMs") } }
    @Published var showPreview: Bool { didSet { defaults.set(showPreview, forKey: "snap.preview") } }
    @Published var restoreSize: Bool { didSet { defaults.set(restoreSize, forKey: "snap.restore") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        power = UtilitySwitch(key: "snap.enabled", default: false, defaults: defaults)
        defaults.register(defaults: ["snap.dwellMs": 100, "snap.preview": true, "snap.restore": true])
        dwell = Dwell(rawValue: defaults.integer(forKey: "snap.dwellMs")) ?? .ms100
        showPreview = defaults.bool(forKey: "snap.preview")
        restoreSize = defaults.bool(forKey: "snap.restore")
    }
}
