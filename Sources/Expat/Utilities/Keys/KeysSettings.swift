import Foundation

final class KeysSettings: ObservableObject {
    static let shared = KeysSettings()

    enum Hold: Double, CaseIterable, Identifiable {
        case short = 0.5, normal = 0.8, long = 1.2
        var id: Double { rawValue }
        var label: String { String(format: "%.1f s", rawValue) }
    }

    private let defaults: UserDefaults
    let power: UtilitySwitch

    @Published var finderCut: Bool { didSet { defaults.set(finderCut, forKey: "keys.finderCut") } }
    @Published var finderReturn: Bool { didSet { defaults.set(finderReturn, forKey: "keys.finderReturn") } }
    @Published var finderF2: Bool { didSet { defaults.set(finderF2, forKey: "keys.finderF2") } }
    @Published var finderDelete: Bool { didSet { defaults.set(finderDelete, forKey: "keys.finderDelete") } }
    @Published var quitGuard: Bool { didSet { defaults.set(quitGuard, forKey: "keys.quitGuard") } }
    @Published var quitMode: KeysRules.QuitMode { didSet { defaults.set(quitMode.rawValue, forKey: "keys.quitMode") } }
    @Published var quitHold: Hold { didSet { defaults.set(quitHold.rawValue, forKey: "keys.quitHold") } }
    @Published var quitExcluded: [String] { didSet { defaults.set(quitExcluded, forKey: "keys.quitExcluded") } }

    var finderOptions: KeysRules.FinderOptions {
        KeysRules.FinderOptions(cut: finderCut, returnOpens: finderReturn, f2Renames: finderF2, deleteTrashes: finderDelete)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        power = UtilitySwitch(key: "keys.enabled", default: false, defaults: defaults)
        defaults.register(defaults: ["keys.finderCut": true, "keys.finderReturn": false, "keys.finderF2": false,
                                     "keys.finderDelete": false, "keys.quitGuard": true,
                                     "keys.quitMode": KeysRules.QuitMode.hold.rawValue, "keys.quitHold": Hold.normal.rawValue,
                                     "keys.quitExcluded": [String]()])
        finderCut = defaults.bool(forKey: "keys.finderCut")
        finderReturn = defaults.bool(forKey: "keys.finderReturn")
        finderF2 = defaults.bool(forKey: "keys.finderF2")
        finderDelete = defaults.bool(forKey: "keys.finderDelete")
        quitGuard = defaults.bool(forKey: "keys.quitGuard")
        quitMode = KeysRules.QuitMode(rawValue: defaults.string(forKey: "keys.quitMode") ?? "") ?? .hold
        quitHold = Hold(rawValue: defaults.double(forKey: "keys.quitHold")) ?? .normal
        quitExcluded = defaults.stringArray(forKey: "keys.quitExcluded") ?? []
    }
}
