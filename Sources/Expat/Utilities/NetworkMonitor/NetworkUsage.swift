import Foundation

/// How much data went through the network on each day, month and year. Pure arithmetic, so it can be tested
/// with made-up counters and dates.
enum NetworkUsage {
    struct Amount: Codable, Equatable {
        var down: UInt64 = 0
        var up: UInt64 = 0
        var total: UInt64 { down &+ up }

        static func + (a: Amount, b: Amount) -> Amount { Amount(down: a.down &+ b.down, up: a.up &+ b.up) }
    }

    /// Everything counted. Days are kept for two years, then only as months, which are kept for five.
    struct Ledger: Codable, Equatable {
        /// "2026-12-15" to the amount for each interface.
        var days: [String: [String: Amount]] = [:]
        /// "2024-03" to the same, for days that have been folded in.
        var months: [String: [String: Amount]] = [:]
        /// The first day anything was counted.
        var since: String?
    }

    enum Range: String, CaseIterable, Identifiable {
        case days, months, years
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    enum Direction: String, CaseIterable, Identifiable {
        case both, down, up
        var id: String { rawValue }
        var label: String { self == .both ? "Both" : self == .down ? "Download" : "Upload" }
    }

    struct Bucket: Equatable, Identifiable {
        let id: String
        let start: Date
        let label: String
        let amount: Amount

        func value(_ direction: Direction) -> UInt64 {
            direction == .down ? amount.down : direction == .up ? amount.up : amount.total
        }
    }

    static let keepDays = 24
    static let keepMonths = 60

    // MARK: - Keys

    static func dayKey(_ date: Date, _ calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func monthKey(_ date: Date, _ calendar: Calendar = .current) -> String { String(dayKey(date, calendar).prefix(7)) }

    static func date(fromKey key: String, _ calendar: Calendar = .current) -> Date? { parse(key, calendar) }

    private static func parse(_ key: String, _ calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count >= 2 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts.count > 2 ? parts[2] : 1))
    }

    // MARK: - Counting

    /// What passed on each interface between two readings of the kernel's counters. An interface that was not
    /// there before counts nothing yet, and a counter that went backwards (a restart, an interface reset) counts
    /// from zero.
    static func delta(from previous: [String: NetworkRules.Bytes], to now: [String: NetworkRules.Bytes]) -> [String: Amount] {
        var found: [String: Amount] = [:]
        for (name, value) in now {
            guard let old = previous[name] else { continue }
            let down = value.down >= old.down ? value.down - old.down : value.down
            let up = value.up >= old.up ? value.up - old.up : value.up
            if down > 0 || up > 0 { found[name] = Amount(down: down, up: up) }
        }
        return found
    }

    static func add(_ delta: [String: Amount], on date: Date, to ledger: inout Ledger, _ calendar: Calendar = .current) {
        guard !delta.isEmpty else { return }
        let key = dayKey(date, calendar)
        for (name, amount) in delta {
            let now = (ledger.days[key]?[name] ?? Amount()) + amount
            ledger.days[key, default: [:]][name] = now
        }
        if ledger.since == nil || key < ledger.since! { ledger.since = key }
    }

    /// Folds days older than two years into months and drops months older than five years.
    static func trim(_ ledger: inout Ledger, now: Date, _ calendar: Calendar = .current) {
        guard let cutoff = calendar.date(byAdding: .month, value: -keepDays, to: now),
              let forget = calendar.date(byAdding: .month, value: -keepMonths, to: now) else { return }
        let oldDays = dayKey(cutoff, calendar), oldMonths = monthKey(forget, calendar)
        for (day, perInterface) in ledger.days where day < oldDays {
            let month = String(day.prefix(7))
            for (name, amount) in perInterface {
                let now = (ledger.months[month]?[name] ?? Amount()) + amount
                ledger.months[month, default: [:]][name] = now
            }
            ledger.days[day] = nil
        }
        for month in ledger.months.keys where month < oldMonths { ledger.months[month] = nil }
    }

    // MARK: - Reading

    private static func sum(_ per: [String: Amount]?, _ interface: String?) -> Amount {
        guard let per else { return Amount() }
        if let interface { return per[interface] ?? Amount() }
        return per.values.reduce(Amount(), +)
    }

    static func amount(onDay date: Date, in ledger: Ledger, interface: String? = nil, _ calendar: Calendar = .current) -> Amount {
        sum(ledger.days[dayKey(date, calendar)], interface)
    }

    static func amount(inMonth date: Date, in ledger: Ledger, interface: String? = nil, _ calendar: Calendar = .current) -> Amount {
        let month = monthKey(date, calendar)
        var total = sum(ledger.months[month], interface)
        for (day, per) in ledger.days where day.hasPrefix(month) { total = total + sum(per, interface) }
        return total
    }

    private static func amount(inYear year: Int, in ledger: Ledger, interface: String?) -> Amount {
        let prefix = String(format: "%04d-", year)
        var total = Amount()
        for (month, per) in ledger.months where month.hasPrefix(prefix) { total = total + sum(per, interface) }
        for (day, per) in ledger.days where day.hasPrefix(prefix) { total = total + sum(per, interface) }
        return total
    }

    /// The bars of a chart: every day of the month around `anchor`, every month of its year, or the last five years.
    static func series(_ ledger: Ledger, range: Range, anchor: Date, interface: String? = nil,
                       _ calendar: Calendar = .current) -> [Bucket] {
        switch range {
        case .days:
            guard let month = calendar.dateInterval(of: .month, for: anchor),
                  let count = calendar.range(of: .day, in: .month, for: anchor)?.count else { return [] }
            return (0..<count).compactMap { offset in
                guard let day = calendar.date(byAdding: .day, value: offset, to: month.start) else { return nil }
                return Bucket(id: dayKey(day, calendar), start: day, label: "\(offset + 1)",
                              amount: amount(onDay: day, in: ledger, interface: interface, calendar))
            }
        case .months:
            guard let year = calendar.dateInterval(of: .year, for: anchor) else { return [] }
            return (0..<12).compactMap { offset in
                guard let month = calendar.date(byAdding: .month, value: offset, to: year.start) else { return nil }
                return Bucket(id: monthKey(month, calendar), start: month, label: calendar.shortMonthSymbols[offset],
                              amount: amount(inMonth: month, in: ledger, interface: interface, calendar))
            }
        case .years:
            let last = calendar.component(.year, from: anchor)
            return (last - 4...last).compactMap { year in
                guard let start = calendar.date(from: DateComponents(year: year)) else { return nil }
                return Bucket(id: "\(year)", start: start, label: "\(year)", amount: amount(inYear: year, in: ledger, interface: interface))
            }
        }
    }

    /// The anchor one step back or forward in time, for the stepper.
    static func step(_ anchor: Date, range: Range, by direction: Int, _ calendar: Calendar = .current) -> Date {
        let unit: Calendar.Component = range == .days ? .month : .year
        return calendar.date(byAdding: unit, value: direction * (range == .years ? 5 : 1), to: anchor) ?? anchor
    }

    /// Every interface that carried something.
    static func interfaces(_ ledger: Ledger) -> [String] {
        Set(ledger.days.values.flatMap(\.keys) + ledger.months.values.flatMap(\.keys)).sorted()
    }

    /// Spreadsheet text of the days and months, one line for each interface.
    static func csv(_ ledger: Ledger) -> String {
        var lines = ["period,interface,downloaded_bytes,uploaded_bytes"]
        for (period, per) in ledger.months.sorted(by: { $0.key < $1.key }) {
            for (name, a) in per.sorted(by: { $0.key < $1.key }) { lines.append("\(period),\(name),\(a.down),\(a.up)") }
        }
        for (period, per) in ledger.days.sorted(by: { $0.key < $1.key }) {
            for (name, a) in per.sorted(by: { $0.key < $1.key }) { lines.append("\(period),\(name),\(a.down),\(a.up)") }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// The next moment the day changes, or an hour from now if that is sooner: when the counters are next read.
    static func nextCheckpoint(after now: Date, _ calendar: Calendar = .current) -> Date {
        let midnight = calendar.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0, second: 1), matchingPolicy: .nextTime)
        return min(now.addingTimeInterval(3600), midnight ?? now.addingTimeInterval(3600))
    }

    /// "Dec 2026" or "Mon 14" for the heading above a chart.
    static func title(_ anchor: Date, range: Range, _ calendar: Calendar = .current) -> String {
        let year = calendar.component(.year, from: anchor)
        switch range {
        case .days: return "\(calendar.standaloneMonthSymbols[calendar.component(.month, from: anchor) - 1]) \(year)"
        case .months: return "\(year)"
        case .years: return "\(year - 4) to \(year)"
        }
    }
}
