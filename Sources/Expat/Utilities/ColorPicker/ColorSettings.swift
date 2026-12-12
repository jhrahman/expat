import Foundation

final class ColorSettings: ObservableObject {
    static let shared = ColorSettings()
    static let historyLimit = 12

    private let defaults: UserDefaults
    let power: UtilitySwitch

    @Published var format: ColorRules.Format { didSet { defaults.set(format.rawValue, forKey: "colorPicker.format") } }
    @Published var uppercase: Bool { didSet { defaults.set(uppercase, forKey: "colorPicker.uppercase") } }
    /// "#RRGGBB", newest first.
    @Published var history: [String] { didSet { defaults.set(history, forKey: "colorPicker.history") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        power = UtilitySwitch(key: "colorPicker.enabled", default: true, defaults: defaults)
        defaults.register(defaults: ["colorPicker.uppercase": true])
        format = defaults.string(forKey: "colorPicker.format").flatMap(ColorRules.Format.init) ?? .hex
        uppercase = defaults.bool(forKey: "colorPicker.uppercase")
        history = defaults.stringArray(forKey: "colorPicker.history") ?? []
    }

    func remember(_ color: ColorRules.RGB) {
        let hex = ColorRules.text(color, .hex)
        history = Array(([hex] + history.filter { $0 != hex }).prefix(Self.historyLimit))
    }
}
