import Cocoa

/// The state of the Uninstaller page. Main thread.
final class UninstallerModel: ObservableObject {
    enum Step: Equatable {
        case choose, scanning, review, removing
        case done(moved: Int, failed: [URL])
    }

    static let shared = UninstallerModel()

    @Published private(set) var step = Step.choose
    @Published private(set) var apps: [InstalledApp] = []
    @Published private(set) var app: InstalledApp?
    @Published private(set) var leftovers: [Leftover] = []
    @Published var chosen: Set<String> = []
    @Published var message: String?
    @Published private(set) var otherCopy = false

    private let uninstaller = Uninstaller()
    private let queue = DispatchQueue(label: "expat.uninstall", qos: .userInitiated)

    var chosenSize: Int64 { leftovers.filter { chosen.contains($0.id) }.reduce(0) { $0 + $1.size } }

    var isRunning: Bool {
        guard let app else { return false }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty
    }

    func loadApps() {
        queue.async {
            let apps = self.uninstaller.apps()
            DispatchQueue.main.async { self.apps = apps }
        }
    }

    func choose(_ url: URL) {
        guard step != .removing else { return }
        guard let app = Uninstaller.app(at: url) else {
            message = "That is not an app."
            return
        }
        guard uninstaller.canRemove(app) else {
            message = "\(app.name) is part of macOS, from Apple, or Expat itself, so it stays."
            return
        }
        message = nil
        self.app = app
        step = .scanning
        queue.async {
            let found = self.uninstaller.leftovers(of: app)
            let copy = self.uninstaller.hasOtherCopy(app)
            DispatchQueue.main.async {
                guard self.app == app else { return }
                self.otherCopy = copy
                self.leftovers = found
                self.chosen = Set(found.filter { $0.match == .identifier && !$0.needsAdmin }.map(\.id))
                self.step = .review
            }
        }
    }

    func back() {
        app = nil
        leftovers = []
        chosen = []
        message = nil
        step = .choose
        loadApps()
    }

    /// Quits the app if it is open, then moves everything chosen to the Trash.
    func remove() {
        guard let app, step == .review else { return }
        step = .removing
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID)
        running.forEach { $0.terminate() }
        let files = leftovers.filter { chosen.contains($0.id) }
        queue.async {
            // Up to ten seconds to close, and to ask about unsaved work.
            var waited = 0.0
            while waited < 10 && running.contains(where: { !$0.isTerminated }) {
                Thread.sleep(forTimeInterval: 0.2)
                waited += 0.2
            }
            guard running.allSatisfy(\.isTerminated) else {
                DispatchQueue.main.async {
                    self.message = "\(app.name) is still open. Quit it and try again."
                    self.step = .review
                }
                return
            }
            let outcome = self.uninstaller.remove(app, with: files)
            DispatchQueue.main.async { self.step = .done(moved: outcome.moved.count, failed: outcome.failed) }
        }
    }
}
