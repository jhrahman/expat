import Foundation

/// How the menu bar item looks.
struct NetworkBarStyle: Equatable {
    enum Show: String, CaseIterable, Identifiable {
        case both, down, up
        var id: String { rawValue }
        var label: String { self == .both ? "Both" : self == .down ? "Download" : "Upload" }
    }

    enum Layout: String, CaseIterable, Identifiable {
        case stacked, side, graph, graphValues
        var id: String { rawValue }
        var label: String {
            switch self {
            case .stacked: return "Two lines"
            case .side: return "Side by side"
            case .graph: return "Graph"
            case .graphValues: return "Graph and values"
            }
        }
    }

    enum Icons: String, CaseIterable, Identifiable {
        case arrows, chevrons, triangles, dots, none
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        func symbol(down: Bool) -> String? {
            switch self {
            case .arrows: return down ? "arrow.down" : "arrow.up"
            case .chevrons: return down ? "chevron.down" : "chevron.up"
            case .triangles: return down ? "arrowtriangle.down.fill" : "arrowtriangle.up.fill"
            case .dots: return "circle.fill"
            case .none: return nil
            }
        }
    }

    var show = Show.both
    var layout = Layout.stacked
    var icons = Icons.arrows
    var colored = true
    var downColor = ReadoutDrawing.Tint.blue
    var upColor = ReadoutDrawing.Tint.orange
    var compact = false
    var font = ReadoutFont()
}

struct NetworkConfig: Equatable {
    var bits = false
    /// Seconds between readings.
    var interval = 2.0
    var keepHistory = false
    /// "" for every physical interface.
    var interface = ""
    var smooth = false
    var barShown = false
    var bar = NetworkBarStyle()
}

final class NetworkSettings: ObservableObject {
    static let shared = NetworkSettings()
    static let intervals = [1.0, 2.0, 5.0]

    private let defaults: UserDefaults
    let power: UtilitySwitch
    var onChange: (() -> Void)?

    @Published var config: NetworkConfig {
        didSet {
            guard config != oldValue else { return }
            let values: [String: Any] = [
                "bits": config.bits, "interval": config.interval, "keepHistory": config.keepHistory,
                "interface": config.interface, "smooth": config.smooth,
                "barShown": config.barShown, "show": config.bar.show.rawValue, "layout": config.bar.layout.rawValue,
                "icons": config.bar.icons.rawValue, "colored": config.bar.colored, "downColor": config.bar.downColor.rawValue,
                "upColor": config.bar.upColor.rawValue, "compact": config.bar.compact, "font": config.bar.font.stored,
            ]
            values.forEach { defaults.set($0.value, forKey: "network.\($0.key)") }
            onChange?()
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        power = UtilitySwitch(key: "network.enabled", default: true, defaults: defaults)
        var config = NetworkConfig()
        func read<T: RawRepresentable>(_ key: String, _ value: inout T) where T.RawValue == String {
            if let found = defaults.string(forKey: "network.\(key)").flatMap(T.init(rawValue:)) { value = found }
        }
        func flag(_ key: String, _ value: inout Bool) {
            if defaults.object(forKey: "network.\(key)") != nil { value = defaults.bool(forKey: "network.\(key)") }
        }
        flag("bits", &config.bits)
        flag("keepHistory", &config.keepHistory)
        flag("smooth", &config.smooth)
        config.interface = defaults.string(forKey: "network.interface") ?? ""
        flag("barShown", &config.barShown)
        flag("colored", &config.bar.colored)
        flag("compact", &config.bar.compact)
        config.bar.font = ReadoutFont(stored: defaults.dictionary(forKey: "network.font"))
        read("show", &config.bar.show)
        read("layout", &config.bar.layout)
        read("icons", &config.bar.icons)
        read("downColor", &config.bar.downColor)
        read("upColor", &config.bar.upColor)
        let interval = defaults.double(forKey: "network.interval")
        if Self.intervals.contains(interval) { config.interval = interval }
        self.config = config
    }
}
