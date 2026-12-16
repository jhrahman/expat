import Foundation

/// Looks for a newer release on GitHub twice a day (unless switched off) and installs it when asked to.
/// Nothing about this Mac is sent. Main thread only.
final class Updater: ObservableObject {
    enum State: Equatable {
        case idle, checking, upToDate
        /// Bytes so far and in all (0 when the server does not say).
        case downloading(received: Int64, total: Int64)
        case verifying, installing, relaunching
        case available(Release)
        case failed(String, Release?)
    }

    static let feed = URL(string: "https://api.github.com/repos/jhrahman/expat/releases/latest")!
    static let shared = Updater()

    @Published private(set) var state = State.idle
    /// A version the user chose to stop being told about.
    @Published private(set) var skipped: String?
    /// Set by the app: shows the notice for a release found by a scheduled check.
    var onNotice: (Release) -> Void = { _ in }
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
    private var download: UpdateDownload?
    /// The release being downloaded or installed.
    private var working: Release?

    /// Downloading or installing: nothing else about updates may start.
    var isBusy: Bool {
        switch state {
        case .downloading, .verifying, .installing, .relaunching: return true
        default: return false
        }
    }

    init(defaults: UserDefaults = .standard, feed: URL = Updater.feed,
         version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0") {
        self.defaults = defaults
        self.feed = feed
        self.version = version
        defaults.register(defaults: ["updates.automatic": true])
        automatic = defaults.bool(forKey: "updates.automatic")
        skipped = defaults.string(forKey: "updates.skipped")
    }

    /// The release on offer, if any.
    var release: Release? {
        switch state {
        case .available(let release): return release
        case .failed(_, let release): return release
        default: return isBusy ? working : nil
        }
    }

    func start() {
        started = true
        schedule()
        let last = defaults.object(forKey: "updates.lastCheck") as? Date ?? .distantPast
        if automatic && -last.timeIntervalSinceNow > UpdateRules.noticeGap {
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.check(quietly: true) }
        }
    }

    private func schedule() {
        activity?.invalidate()
        activity = nil
        guard started && automatic else { return }
        let scheduler = NSBackgroundActivityScheduler(identifier: "com.hoverfocus.app.update")
        scheduler.repeats = true
        scheduler.interval = UpdateRules.checkInterval
        scheduler.tolerance = 3600
        scheduler.schedule { [weak self] done in
            DispatchQueue.main.async { self?.check(quietly: true) }
            done(.finished)
        }
        activity = scheduler
    }

    /// A quiet check keeps errors to itself: being offline is not news.
    func check(quietly: Bool = false) {
        guard state != .checking, !isBusy else { return }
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
                    if UpdateRules.isNewer(found.version, than: self.version) {
                        self.state = .available(found)
                        self.found(found, quietly: quietly)
                    } else {
                        self.state = .upToDate
                    }
                } else if quietly {
                    self.state = before
                } else {
                    self.state = .failed(error?.localizedDescription ?? "GitHub did not give an answer Expat understands.", nil)
                }
            }
        }.resume()
    }

    /// A newer release has been seen. Only a scheduled check speaks up, and at most twice a day.
    private func found(_ release: Release, quietly: Bool) {
        if let skipped, skipped != release.version { clearSkip() }
        guard quietly else { return }
        let last = defaults.object(forKey: "updates.lastNotice") as? Date
        guard UpdateRules.shouldNotify(now: Date(), lastNotice: last, skipped: skipped, version: release.version) else { return }
        defaults.set(Date(), forKey: "updates.lastNotice")
        onNotice(release)
    }

    /// Stops the notice for this version. The banner and the version badge stay.
    func skip() {
        guard let release else { return }
        skipped = release.version
        defaults.set(release.version, forKey: "updates.skipped")
    }

    private func clearSkip() {
        skipped = nil
        defaults.removeObject(forKey: "updates.skipped")
    }

    /// Stops a download that is running. The release stays on offer.
    func cancelDownload() {
        guard case .downloading = state, let release else { return }
        download?.cancel()
        download = nil
        state = .available(release)
    }

    /// Downloads, verifies and swaps the app, then calls `done` to relaunch.
    func install(_ installer: UpdateInstaller, done: @escaping () -> Void) {
        guard let release, !isBusy else { return }
        working = release
        state = .downloading(received: 0, total: Int64(release.size))
        var installer = installer
        // The installer works off the main thread and says where it has got to.
        installer.stage = { [weak self] stage in
            DispatchQueue.main.async {
                guard let self, self.isBusy else { return }
                self.state = stage == .verifying ? .verifying : .installing
            }
        }
        let job = UpdateDownload(url: release.download, size: release.size)
        download = job
        job.onProgress = { [weak self] received, total in
            guard let self, case .downloading = self.state else { return }
            self.state = .downloading(received: received, total: total)
        }
        job.onFinish = { [weak self] result in
            guard let self, !job.cancelled else { return }
            self.download = nil
            switch result {
            case .failure(let error):
                self.state = .failed(error.localizedDescription, release)
            case .success(let file):
                self.state = .verifying
                DispatchQueue.global(qos: .userInitiated).async {
                    var message: String?
                    do { try installer.install(dmg: file, release: release) } catch { message = error.localizedDescription }
                    try? FileManager.default.removeItem(at: file)
                    DispatchQueue.main.async {
                        if let message {
                            self.state = .failed(message, release)
                        } else {
                            self.state = .relaunching
                            done()
                        }
                    }
                }
            }
        }
        job.start()
    }
}
