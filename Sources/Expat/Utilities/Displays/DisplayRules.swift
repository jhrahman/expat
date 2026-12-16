import Foundation

/// The arithmetic and the wire formats of the Displays tool. Pure, so it can be tested without a screen.
enum DisplayRules {
    // MARK: - DDC/CI, the control channel inside a display cable

    static let chipAddress: UInt32 = 0x37
    static let hostAddress: UInt32 = 0x51

    enum Code: UInt8, CaseIterable {
        case brightness = 0x10, contrast = 0x12, input = 0x60, volume = 0x62, sharpness = 0x87, mute = 0x8D
    }

    /// Asks a monitor for a setting. Changes nothing.
    static func getRequest(_ code: Code) -> [UInt8] {
        let body: [UInt8] = [0x82, 0x01, code.rawValue]
        return body + [body.reduce(0x6E, ^)]
    }

    static func setRequest(_ code: Code, _ value: UInt16) -> [UInt8] {
        let body: [UInt8] = [0x84, 0x03, code.rawValue, UInt8(value >> 8), UInt8(value & 0xFF)]
        return body + [body.reduce(0x6E ^ 0x51, ^)]
    }

    /// A monitor's answer as (current, largest), or nil if it is damaged, for another code, or says the
    /// setting is not supported.
    static func reply(_ data: [UInt8], for code: Code) -> (current: UInt16, max: UInt16)? {
        guard data.count >= 11, data[1] == 0x88, data[2] == 0x02, data[3] == 0, data[4] == code.rawValue,
              data[0..<10].reduce(0x50, ^) == data[10] else { return nil }
        return (UInt16(data[8]) << 8 | UInt16(data[9]), UInt16(data[6]) << 8 | UInt16(data[7]))
    }

    /// The connectors a monitor can be switched between, as the standard numbers them.
    static let inputs: [(value: UInt16, name: String)] = [
        (0x0F, "DisplayPort 1"), (0x10, "DisplayPort 2"), (0x11, "HDMI 1"), (0x12, "HDMI 2"), (0x1B, "USB-C"),
    ]

    /// Runs something that may never come back, on a thread of its own, and gives up after `seconds`.
    /// A call abandoned this way keeps its thread; it is left behind rather than waited for.
    static func within<T>(_ seconds: TimeInterval, _ body: @escaping () -> T) -> T? {
        let box = Box<T>(), done = DispatchSemaphore(value: 0)
        let thread = Thread {
            box.value = body()
            done.signal()
        }
        thread.qualityOfService = .userInitiated
        thread.start()
        return done.wait(timeout: .now() + seconds) == .success ? box.value : nil
    }

    private final class Box<T> { var value: T? }

    // MARK: - Brightness

    enum Step: String, CaseIterable, Identifiable {
        case whole, half, quarter
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        /// macOS moves in sixteenths.
        var size: Double { self == .whole ? 1.0 / 16 : self == .half ? 1.0 / 32 : 1.0 / 64 }
    }

    static func stepped(_ value: Double, up: Bool, _ step: Step) -> Double {
        // Onto the grid of steps, so repeated presses do not drift.
        let count = (value / step.size).rounded(.toNearestOrEven)
        return min(max((count + (up ? 1 : -1)) * step.size, 0), 1)
    }

    /// The darkest a picture is ever made: a screen can be dimmed, never blacked out.
    static let dimmingFloor = 0.15
    /// The lowest part of the slider that dims the picture, below the monitor's own minimum.
    static let extraShare = 0.25

    struct Level: Equatable {
        /// 0 to 1 of the monitor's own brightness; nil when it has none.
        let hardware: Double?
        /// 1 leaves the picture alone.
        let picture: Double
    }

    /// What a slider position asks of the monitor and of the picture.
    static func level(_ value: Double, hardware: Bool, extra: Bool) -> Level {
        let v = min(max(value, 0), 1)
        guard hardware else { return Level(hardware: nil, picture: dimmingFloor + (1 - dimmingFloor) * v) }
        guard extra else { return Level(hardware: v, picture: 1) }
        if v >= extraShare { return Level(hardware: (v - extraShare) / (1 - extraShare), picture: 1) }
        return Level(hardware: 0, picture: dimmingFloor + (1 - dimmingFloor) * (v / extraShare))
    }

    /// The slider position of a monitor's own brightness.
    static func position(hardware: Double, extra: Bool) -> Double {
        extra ? extraShare + hardware * (1 - extraShare) : hardware
    }

    // MARK: - Text contrast

    /// The range of the midtone curve: above 1 darkens the soft edges of dark text, which reads bolder.
    static let contrastRange = 0.8...1.35
    static let recommendedContrast = 1.15

    /// A display's color curve value with the midtone curve and dimming applied. Black and white stay.
    static func tone(_ value: Float, contrast: Double, dim: Double) -> Float {
        let curve = min(max(contrast, contrastRange.lowerBound), contrastRange.upperBound)
        let level = min(max(dim, dimmingFloor), 1)
        return Float(pow(Double(min(max(value, 0), 1)), curve) * level)
    }

    // MARK: - Media keys

    enum Key: Equatable { case brightnessUp, brightnessDown, volumeUp, volumeDown, mute }

    /// The key in a system-defined event's data, and whether it went down (a held key repeats as down).
    static func key(subtype: Int, data: Int) -> (key: Key, down: Bool)? {
        guard subtype == 8 else { return nil }
        let code = (data & 0xFFFF_0000) >> 16, down = (data & 0xFF00) >> 8 == 0x0A
        let keys: [Int: Key] = [0: .volumeUp, 1: .volumeDown, 2: .brightnessUp, 3: .brightnessDown, 7: .mute]
        return keys[code].map { ($0, down) }
    }

    // MARK: - Names

    struct Identity: Equatable {
        let vendor: UInt32
        let model: UInt32
        let serial: UInt32
    }

    /// The key a monitor's name is kept under: its serial if that tells it apart, else its place.
    static func nameKey(_ id: Identity, among all: [Identity], index: Int) -> String {
        let real = id.serial != 0 && id.serial != .max && all.filter { $0 == id }.count == 1
        return "\(id.vendor):\(id.model):" + (real ? "\(id.serial)" : "port\(index)")
    }

    /// A monitor can report another identity after a restart or a new cable, which would strand what was
    /// saved for it. The settings of a key that is not connected now go to this one when it is the only
    /// candidate and the same panel size. Nil when unsure. A key saved before panels were recorded counts
    /// only when it is the sole candidate and one external monitor is connected.
    static func carryOver(key: String, panel: String, connected: Set<String>, saved: Set<String>,
                          seen: [String: String], externals: Int) -> String? {
        let gone = saved.subtracting(connected).subtracting([key])
        let same = gone.filter { seen[$0] == panel }
        if same.count == 1 { return same.first }
        if !same.isEmpty { return nil }
        let unknown = gone.filter { seen[$0] == nil }
        return externals == 1 && unknown.count == 1 ? unknown.first : nil
    }

    // MARK: - Resolutions

    struct Mode: Equatable, Hashable {
        let width: Int
        let height: Int
        let pixelWidth: Int
        let pixelHeight: Int
        let refresh: Double
        /// macOS's own number for the mode.
        let id: Int32

        /// Drawn with two pixels for each point: smooth text.
        var isSharp: Bool { pixelWidth == width * 2 }
        var label: String { "\(width) × \(height)" }
    }

    /// One entry for each size, the sharp one where there is a choice, largest first.
    static func sizes(_ modes: [Mode], refresh: Double) -> [Mode] {
        var best: [String: Mode] = [:]
        for mode in modes where abs(mode.refresh - refresh) < 1 || mode.refresh == 0 {
            if let have = best[mode.label], have.isSharp || !mode.isSharp { continue }
            best[mode.label] = mode
        }
        return best.values.sorted { ($0.width, $0.height) > ($1.width, $1.height) }
    }

    /// The refresh rates a size can run at, fastest first.
    static func refreshRates(_ modes: [Mode], size: Mode) -> [Double] {
        Array(Set(modes.filter { $0.width == size.width && $0.height == size.height }.map(\.refresh))).sorted(by: >)
    }

    /// The sizes worth putting on the slider: the screen's own shape, large enough to work on, smallest
    /// first, one of each. `shape` is width over height as the screen stands.
    static func offered(_ modes: [Mode], sharp: Bool, shape: Double) -> [Mode] {
        var best: [String: Mode] = [:]
        // Smaller than 1280 and there is no room to work, nor for the menu bar's icons. Small screens keep
        // two thirds of their own size and up.
        let largest = modes.map { max($0.width, $0.height) }.max() ?? 0
        let smallest = min(1280, largest * 2 / 3)
        for mode in modes where mode.isSharp == sharp && max(mode.width, mode.height) >= smallest {
            guard abs(Double(mode.width) / Double(mode.height) - shape) < 0.03 else { continue }
            if best[mode.label] == nil { best[mode.label] = mode }
        }
        return best.values.sorted { $0.width < $1.width }
    }

    /// Of the modes with a size and sharpness, the one whose refresh rate is closest to the current one.
    static func mode(_ modes: [Mode], width: Int, height: Int, sharp: Bool, refresh: Double) -> Mode? {
        modes.filter { $0.width == width && $0.height == height && $0.isSharp == sharp }
            .min { abs($0.refresh - refresh) < abs($1.refresh - refresh) }
    }

    // MARK: - Color profiles

    /// A profile's name as a person reads it. macOS names the profile it makes for a display after the
    /// display and a run of identifiers ("VA2209 Series-88A411D7-238C-40C6-830E-4ACD43088300"); the
    /// identifiers say nothing, so they go. Long names are cut in the middle.
    static func profileTitle(_ name: String, limit: Int = 34) -> String {
        var title = name
        if let range = title.range(of: #"([-_ ][0-9A-Fa-f]{4,}){1,}$"#, options: .regularExpression),
           title.distance(from: title.startIndex, to: range.lowerBound) >= 3,
           title[range].contains(where: \.isNumber) {
            title.removeSubrange(range)
        }
        title = title.trimmingCharacters(in: .whitespaces)
        if title.isEmpty { return name }
        guard title.count > limit else { return title }
        let keep = (limit - 1) / 2
        return String(title.prefix(keep)) + "…" + String(title.suffix(limit - 1 - keep))
    }

    /// Profiles to list first for a display: those named after it.
    static func profileOrder(_ names: [String], for display: String) -> [Int] {
        let key = display.lowercased()
        let mine = names.indices.filter { !key.isEmpty && names[$0].lowercased().hasPrefix(key) }
        return mine + names.indices.filter { !mine.contains($0) }
    }

    // MARK: - Resolution slider

    /// Which of the sizes get a label under the slider, so that none overlap: the ends, the one in use and
    /// the panel's own, then others while there is room. `room` is the width in points, `label` one label's.
    static func tickLabels(count: Int, current: Int, native: Int?, room: Double, label: Double = 74) -> Set<Int> {
        guard count > 0 else { return [] }
        let step = count > 1 ? room / Double(count - 1) : room
        var chosen: [Int] = []
        func fits(_ i: Int) -> Bool { chosen.allSatisfy { abs(Double($0 - i)) * step >= label } }
        var wanted = [current, count - 1, 0]
        if let native { wanted.insert(native, at: 1) }
        wanted += Array(stride(from: 0, to: count, by: max(1, Int((label / max(step, 1)).rounded(.up))))).reversed()
        for index in wanted where (0..<count).contains(index) && !chosen.contains(index) && fits(index) { chosen.append(index) }
        return Set(chosen)
    }

    /// Dim levels from one to another, for fading a screen's color curve without a timer running.
    static func fade(from: Double, to: Double, steps: Int) -> [Double] {
        guard steps > 0 else { return [to] }
        return (1...steps).map { i in
            let t = Double(i) / Double(steps)
            // Eases, so the start and end are gentle.
            return from + (to - from) * (t * t * (3 - 2 * t))
        }
    }

    // MARK: - Arrangement

    enum Side: String, CaseIterable, Identifiable {
        case left, right, above, below
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    /// Where a display goes beside the main one, which sits at the origin.
    static func origin(of size: CGSize, beside main: CGSize, _ side: Side) -> CGPoint {
        switch side {
        case .left: return CGPoint(x: -size.width, y: ((main.height - size.height) / 2).rounded())
        case .right: return CGPoint(x: main.width, y: ((main.height - size.height) / 2).rounded())
        case .above: return CGPoint(x: ((main.width - size.width) / 2).rounded(), y: -size.height)
        case .below: return CGPoint(x: ((main.width - size.width) / 2).rounded(), y: main.height)
        }
    }

    /// Making one display the main one moves them all so that it lands on the origin.
    static func origins(_ current: [UInt32: CGPoint], makingMain id: UInt32) -> [UInt32: CGPoint] {
        guard let new = current[id] else { return current }
        return current.mapValues { CGPoint(x: $0.x - new.x, y: $0.y - new.y) }
    }
}
