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
    /// Things Expat cannot remove for the user, to say so.
    @Published private(set) var notes: [String] = []

    private let uninstaller = Uninstaller()
    private let queue = DispatchQueue(label: "expat.uninstall", qos: .userInitiated)

    var chosenSize: Int64 { leftovers.filter { chosen.contains($0.id) }.reduce(0) { $0 + $1.size } }

    var isRunning: Bool {
        guard let app else { return false }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty
    }

    #if DEV
    /// A made-up app under review, so screenshots never show what is installed.
    func fill() {
        let home = URL(fileURLWithPath: "/Users/you/Library")
        app = InstalledApp(url: URL(fileURLWithPath: "/Applications/Sketchbook.app"), name: "Sketchbook", bundleID: "com.example.sketchbook")
        func item(_ path: String, _ kind: String, _ size: Int64, _ confidence: UninstallRules.Confidence, _ reason: String) -> Leftover {
            Leftover(url: home.appendingPathComponent(path), kind: kind, size: size, confidence: confidence, reason: reason, needsAdmin: false)
        }
        leftovers = [
            item("Application Support/com.example.sketchbook", "Application Support", 84_300_000, .certain, "named after its identifier"),
            item("Caches/com.example.sketchbook", "Caches", 41_800_000, .certain, "named after its identifier"),
            item("Preferences/com.example.sketchbook.plist", "Preferences", 12_000, .certain, "named after its identifier"),
            item("Logs/Sketchbook", "Logs", 2_400_000, .likely, "has the app's name"),
        ]
        chosen = Set(leftovers.filter { $0.confidence == .certain }.map(\.id))
        step = .review
    }
    #endif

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
            var notes: [String] = []
            if let cask = AppFacts.cask(of: app) { notes.append("Installed with Homebrew: also run brew uninstall --cask \(cask).") }
            let extensions = app.url.appendingPathComponent("Contents/Library/SystemExtensions")
            if !((try? FileManager.default.contentsOfDirectory(atPath: extensions.path)) ?? []).isEmpty {
                notes.append("It installs a system extension. macOS removes it when the app goes, and may ask first.")
            }
            DispatchQueue.main.async {
                guard self.app == app else { return }
                self.otherCopy = copy
                self.notes = notes
                self.leftovers = found
                self.chosen = Set(found.filter { $0.confidence == .certain && !$0.needsAdmin }.map(\.id))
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
        // The app and anything running from inside it: helpers and login items too.
        let inside = app.url.path + "/"
        var running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID)
        running += NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.path.hasPrefix(inside) == true }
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
