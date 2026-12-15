import Foundation

/// The usage ledger on disk. Written at most once a minute, and when asked to (sleep, quit), so the disk is not
/// busy and an interrupted write never leaves a broken file. Main thread.
final class NetworkUsageStore {
    static let shared = NetworkUsageStore(folder: NetworkUsageStore.defaultFolder)

    static var defaultFolder: URL {
        #if DEV
        let name = "Expat Dev"
        #else
        let name = "Expat"
        #endif
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(name)
    }

    private(set) var ledger: NetworkUsage.Ledger
    private let url: URL
    private var pending: DispatchWorkItem?
    private let writer = DispatchQueue(label: "expat.usage", qos: .utility)
    /// What stopped the file from being read, if anything.
    private(set) var problem: String?

    init(folder: URL) {
        url = folder.appendingPathComponent("network-usage.json")
        ledger = NetworkUsage.Ledger()
        if let data = try? Data(contentsOf: url) {
            if let found = try? JSONDecoder().decode(NetworkUsage.Ledger.self, from: data) {
                ledger = found
            } else {
                // Kept aside rather than overwritten, in case it can still be read by hand.
                try? FileManager.default.moveItem(at: url, to: folder.appendingPathComponent("network-usage-unreadable.json"))
                problem = "The saved history could not be read and was set aside."
            }
        }
    }

    func record(_ delta: [String: NetworkUsage.Amount], at date: Date = Date()) {
        guard !delta.isEmpty else { return }
        NetworkUsage.add(delta, on: date, to: &ledger)
        NetworkUsage.trim(&ledger, now: date)
        scheduleWrite()
    }

    func clear() {
        ledger = NetworkUsage.Ledger()
        pending?.cancel()
        pending = nil
        write()
    }

    /// Writes now, if there is anything not written.
    func flush() {
        guard pending != nil else { return }
        pending?.cancel()
        pending = nil
        write()
    }

    private func scheduleWrite() {
        guard pending == nil else { return }
        let item = DispatchWorkItem { [weak self] in
            self?.pending = nil
            self?.write()
        }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: item)
    }

    private func write() {
        guard let data = try? JSONEncoder().encode(ledger) else { return }
        let url = self.url
        writer.async {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    #if DEV
    /// Made-up history for offscreen renders. Never written.
    func demo() {
        var made = NetworkUsage.Ledger()
        let calendar = Calendar.current, today = Date()
        for back in 0..<420 {
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { continue }
            let wave = 0.5 + 0.5 * abs(sin(Double(back) / 4.3)), weekend = [1, 7].contains(calendar.component(.weekday, from: day)) ? 1.6 : 1
            NetworkUsage.add(["en0": .init(down: UInt64(2_400_000_000 * wave * weekend), up: UInt64(210_000_000 * wave)),
                              "en5": .init(down: UInt64(300_000_000 * (1 - wave)), up: UInt64(30_000_000 * wave))], on: day, to: &made)
        }
        ledger = made
    }
    #endif

    /// Waits for the writes in flight, for tests and for quitting.
    func drain() { writer.sync {} }
}
