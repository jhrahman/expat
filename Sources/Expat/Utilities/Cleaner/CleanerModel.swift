import Cocoa

/// The Cleaner page and the schedule. Main thread.
final class CleanerModel: ObservableObject {
    enum Step: Equatable {
        case idle, scanning, review, cleaning
        case done(Cleaner.Outcome)
    }

    static let shared = CleanerModel()

    @Published private(set) var step = Step.idle
    @Published private(set) var found: [Junk] = []
    @Published var chosen: Set<String> = []

    private let settings: CleanerSettings
    /// Where to look; replaced in tests.
    var make: () -> Cleaner = CleanerModel.machine
    private let queue = DispatchQueue(label: "expat.cleaner", qos: .utility)
    private var activity: NSBackgroundActivityScheduler?
    private var scheduled = CleanerRules.Schedule.off

    init(settings: CleanerSettings = .shared) {
        self.settings = settings
    }

    var chosenSize: Int64 { found.filter { chosen.contains($0.id) }.reduce(0) { $0 + $1.size } }

    /// What this Mac has installed and running.
    static func machine() -> Cleaner {
        var cleaner = Cleaner()
        var ids: Set<String> = []
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
                       cleaner.home.appendingPathComponent("Applications").path]
        for folder in folders {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where name.hasSuffix(".app") {
                if let id = Bundle(path: "\(folder)/\(name)")?.bundleIdentifier { ids.insert(id) }
            }
        }
        cleaner.installed = ids
        cleaner.running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        cleaner.isKnown = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
        return cleaner
    }

    func scan() {
        guard step != .scanning, step != .cleaning else { return }
        step = .scanning
        let config = settings.config
        let cleaner = make()
        queue.async {
            let found = cleaner.scan(config.categories, olderThan: config.days)
            DispatchQueue.main.async {
                self.found = found
                self.chosen = Set(found.filter(\.category.isRoutine).map(\.id))
                self.step = .review
            }
        }
    }

    func clean() {
        guard step == .review else { return }
        step = .cleaning
        let items = found.filter { chosen.contains($0.id) }
        let permanently = settings.config.permanently
        let cleaner = make()
        queue.async {
            let outcome = cleaner.clean(items, permanently: permanently)
            DispatchQueue.main.async {
                self.note(outcome, permanently: permanently)
                self.found = []
                self.chosen = []
                self.step = .done(outcome)
            }
        }
    }

    func reset() {
        guard step != .scanning, step != .cleaning else { return }
        found = []
        chosen = []
        step = .idle
    }

    private func note(_ outcome: Cleaner.Outcome, permanently: Bool) {
        let size = ByteCountFormatter.string(fromByteCount: outcome.freed, countStyle: .file)
        let date = DateFormatter.localizedString(from: Date(), dateStyle: .medium, timeStyle: .short)
        settings.lastResult = "\(date): \(permanently ? "removed" : "moved to the Trash") \(size) in \(outcome.count) items"
        objectWillChange.send()
    }

    // MARK: - Schedule

    /// Arms or disarms the schedule. The system picks a quiet moment; nothing runs in between.
    func schedule(_ on: Bool) {
        let wanted = on ? settings.config.schedule : .off
        guard wanted != scheduled else { return }
        scheduled = wanted
        activity?.invalidate()
        activity = nil
        guard let interval = wanted.interval else { return }
        // Counted from now, so that switching it on never cleans at once.
        if settings.lastRun == nil { settings.lastRun = Date() }
        let scheduler = NSBackgroundActivityScheduler(identifier: "com.hoverfocus.app.cleaner")
        scheduler.repeats = true
        // Looked at more often than the schedule, so a Mac that was off catches up.
        scheduler.interval = min(interval, 6 * 3600)
        scheduler.tolerance = scheduler.interval / 4
        scheduler.schedule { [weak self] done in
            DispatchQueue.main.async { self?.runIfDue() }
            done(.finished)
        }
        activity = scheduler
    }

    /// Caches, logs and developer files only: leftovers are never cleared unseen.
    func runIfDue(now: Date = Date()) {
        let config = settings.config
        guard CleanerRules.isDue(last: settings.lastRun, schedule: config.schedule, now: now),
              step != .scanning, step != .cleaning else { return }
        settings.lastRun = now
        let cleaner = make()
        queue.async {
            let found = cleaner.scan(config.categories.filter(\.isRoutine), olderThan: config.days)
            let outcome = cleaner.clean(found, permanently: config.permanently)
            DispatchQueue.main.async { self.note(outcome, permanently: config.permanently) }
        }
    }
}
