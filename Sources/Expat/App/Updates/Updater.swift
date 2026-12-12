import Foundation

/// Looks for a newer release on GitHub once a day (unless switched off) and installs it when asked to.
/// Nothing about this Mac is sent. Main thread only.
final class Updater: ObservableObject {
    enum State: Equatable {
        case idle, checking, upToDate, installing
        case available(Release)
        case failed(String, Release?)
    }

    static let feed = URL(string: "https://api.github.com/repos/jhrahman/expat/releases/latest")!
    static let shared = Updater()

    @Published private(set) var state = State.idle
    @Published var automatic: Bool {
        didSet {
            defaults.set(automatic, forKey: "updates.automatic")
            schedule()
        }
    }

    private let defaults: UserDefaults
    private let feed: URL
    let version: String
    private let session = URLSession(configuration: .ephemeral)
    private var activity: NSBackgroundActivityScheduler?
    private var started = false

    init(defaults: UserDefaults = .standard, feed: URL = Updater.feed,
         version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0") {
        self.defaults = defaults
        self.feed = feed
        self.version = version
        defaults.register(defaults: ["updates.automatic": true])
        automatic = defaults.bool(forKey: "updates.automatic")
    }

    /// The release on offer, if any.
    var release: Release? {
        switch state {
        case .available(let release): return release
        case .failed(_, let release): return release
        default: return nil
        }
    }

    func start() {
        started = true
        schedule()
        let last = defaults.object(forKey: "updates.lastCheck") as? Date ?? .distantPast
        if automatic && -last.timeIntervalSinceNow > 24 * 3600 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.check(quietly: true) }
        }
    }

    private func schedule() {
        activity?.invalidate()
        activity = nil
        guard started && automatic else { return }
        let scheduler = NSBackgroundActivityScheduler(identifier: "com.hoverfocus.app.update")
        scheduler.repeats = true
        scheduler.interval = 24 * 3600
        scheduler.tolerance = 3600
        scheduler.schedule { [weak self] done in
            DispatchQueue.main.async { self?.check(quietly: true) }
            done(.finished)
        }
        activity = scheduler
    }

    /// A quiet check keeps errors to itself: being offline is not news.
    func check(quietly: Bool = false) {
        guard state != .checking, state != .installing else { return }
        let before = state
        state = .checking
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        session.dataTask(with: request) { [weak self] data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 200
            let found = status == 200 ? data.flatMap(UpdateRules.release) : nil
            DispatchQueue.main.async {
                guard let self else { return }
                if let found {
                    self.defaults.set(Date(), forKey: "updates.lastCheck")
                    self.state = UpdateRules.isNewer(found.version, than: self.version) ? .available(found) : .upToDate
                } else if quietly {
                    self.state = before
                } else {
                    self.state = .failed(error?.localizedDescription ?? "GitHub did not give an answer Expat understands.", nil)
                }
            }
        }.resume()
    }

    /// Downloads, verifies and swaps the app, then calls `done` to relaunch.
    func install(_ installer: UpdateInstaller, done: @escaping () -> Void) {
        guard let release, state != .installing else { return }
        state = .installing
        session.downloadTask(with: release.download) { [weak self] file, _, error in
            // The file is gone once this block returns, so the work happens here, off the main thread.
            var message = error?.localizedDescription
            if let file, message == nil {
                do { try installer.install(dmg: file, release: release) } catch { message = error.localizedDescription }
            }
            DispatchQueue.main.async {
                if let message { self?.state = .failed(message, release) } else { done() }
            }
        }.resume()
    }
}
