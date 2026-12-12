import Foundation

/// A part of the System tab.
enum SystemCard: String, CaseIterable, Identifiable {
    case cpu, gpu, memory, temperature, power, battery, apps
    var id: String { rawValue }
    var label: String {
        switch self {
        case .cpu: return "Processor"
        case .gpu: return "Graphics"
        case .memory: return "Memory"
        case .temperature: return "Temperatures"
        case .power: return "Power"
        case .battery: return "Battery health"
        case .apps: return "Apps using the most energy"
        }
    }
}

/// How the menu bar item looks.
struct SystemBarStyle: Equatable {
    enum Layout: String, CaseIterable, Identifiable {
        case iconValue, labelValue, bars, rings, graph
        var id: String { rawValue }
        var label: String {
            switch self {
            case .iconValue: return "Icon and value"
            case .labelValue: return "Label over value"
            case .bars: return "Bars"
            case .rings: return "Rings"
            case .graph: return "Graphs"
            }
        }
    }

    enum Marks: String, CaseIterable, Identifiable {
        case symbols, labels, none
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    /// Shown in this order.
    var metrics: [SystemRules.Metric] = [.cpu, .memory, .temperature]
    var layout = Layout.iconValue
    var marks = Marks.symbols
    /// Blue, amber and red by load, or the menu bar's own black or white.
    var colored = true
    var compact = false
    var font = ReadoutFont()
}

struct SystemConfig: Equatable {
    var cards = Set(SystemCard.allCases)
    var interval = 2.0
    var fahrenheit = false
    var keepHistory = false
    var barShown = false
    var bar = SystemBarStyle()
}

final class SystemSettings: ObservableObject {
    static let shared = SystemSettings()
    static let intervals = [1.0, 2.0, 5.0]

    private let defaults: UserDefaults
    let power: UtilitySwitch
    var onChange: (() -> Void)?

    @Published var config: SystemConfig {
        didSet {
            guard config != oldValue else { return }
            let values: [String: Any] = [
                "cards": config.cards.map(\.rawValue).sorted(), "interval": config.interval, "fahrenheit": config.fahrenheit,
                "keepHistory": config.keepHistory, "barShown": config.barShown, "metrics": config.bar.metrics.map(\.rawValue),
                "layout": config.bar.layout.rawValue, "marks": config.bar.marks.rawValue,
                "colored": config.bar.colored, "compact": config.bar.compact, "font": config.bar.font.stored,
            ]
            values.forEach { defaults.set($0.value, forKey: "system.\($0.key)") }
            onChange?()
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        power = UtilitySwitch(key: "system.enabled", default: true, defaults: defaults)
        var config = SystemConfig()
        func flag(_ key: String, _ value: inout Bool) {
            if defaults.object(forKey: "system.\(key)") != nil { value = defaults.bool(forKey: "system.\(key)") }
        }
        flag("fahrenheit", &config.fahrenheit)
        flag("keepHistory", &config.keepHistory)
        flag("barShown", &config.barShown)
        flag("colored", &config.bar.colored)
        flag("compact", &config.bar.compact)
        config.bar.font = ReadoutFont(stored: defaults.dictionary(forKey: "system.font"))
        if let cards = defaults.stringArray(forKey: "system.cards") { config.cards = Set(cards.compactMap(SystemCard.init)) }
        if let metrics = defaults.stringArray(forKey: "system.metrics") {
            config.bar.metrics = metrics.compactMap(SystemRules.Metric.init)
        }
        if let layout = defaults.string(forKey: "system.layout").flatMap(SystemBarStyle.Layout.init) { config.bar.layout = layout }
        if let marks = defaults.string(forKey: "system.marks").flatMap(SystemBarStyle.Marks.init) { config.bar.marks = marks }
        let interval = defaults.double(forKey: "system.interval")
        if Self.intervals.contains(interval) { config.interval = interval }
        self.config = config
    }
}
