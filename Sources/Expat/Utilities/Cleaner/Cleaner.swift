import Foundation

struct Junk: Identifiable, Equatable {
    var id: String { url.path }
    let url: URL
    let category: CleanerRules.Category
    let size: Int64
    let safety: CleanerRules.Safety
    /// The files to clear inside `url`, which itself stays; empty when the whole item goes.
    var files: [URL] = []
}

/// Finds what can be cleared and clears it. The folders and what counts as in use are parameters, so tests
/// use their own.
struct Cleaner {
    var home = FileManager.default.homeDirectoryForCurrentUser
    /// Bundle IDs of installed and running apps.
    var installed: Set<String> = []
    /// Asks the system about an app kept somewhere unusual.
    var isKnown: (String) -> Bool = { _ in false }
    /// Bundle IDs of everything running, helpers and background programs included.
    var running: Set<String> = []
    /// Files open right now. Asked when scanning, and again just before anything goes.
    var openPaths: () -> Set<String> = { [] }
    /// Names the user never wants offered.
    var excluded: Set<String> = []
    var now = Date()
    var trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    var delete: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }

    private var library: URL { home.appendingPathComponent("Library") }

    /// The folders whose direct contents may be offered, and nothing else.
    private func roots(_ category: CleanerRules.Category) -> [URL] {
        switch category {
        case .caches: return [library.appendingPathComponent("Caches")]
        case .logs: return [library.appendingPathComponent("Logs")]
        case .developer:
            return [library.appendingPathComponent("Developer/Xcode/DerivedData"), home.appendingPathComponent(".npm/_cacache")]
        case .leftovers:
            return ["Caches", "Preferences", "Saved Application State", "HTTPStorages", "WebKit", "Application Support", "Logs"]
                .map { library.appendingPathComponent($0) }
        }
    }

    private static func contents(_ folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    private static let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey, .isSymbolicLinkKey,
                                                   .contentModificationDateKey, .volumeIdentifierKey]

    /// The ordinary files at or under `url` on its own volume. Links are never followed.
    private static func files(in url: URL) -> [(url: URL, size: Int64, modified: Date)] {
        guard let top = try? url.resourceValues(forKeys: keys), top.isSymbolicLink != true else { return [] }
        let volume = top.volumeIdentifier as? NSObject
        func entry(_ url: URL, _ values: URLResourceValues) -> (URL, Int64, Date)? {
            guard values.isRegularFile == true, (values.volumeIdentifier as? NSObject) == volume else { return nil }
            return (url, Int64(values.totalFileAllocatedSize ?? 0), values.contentModificationDate ?? .distantPast)
        }
        if top.isRegularFile == true { return entry(url, top).map { [$0] } ?? [] }
        guard let inside = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else { return [] }
        return inside.compactMap { item in
            guard let child = item as? URL, let values = try? child.resourceValues(forKeys: keys) else { return nil }
            return entry(child, values)
        }
    }

    private static func isOpen(_ url: URL, _ open: Set<String>) -> Bool {
        let path = url.resolvingSymlinksInPath().path
        return open.contains(path) || open.contains(url.path)
    }

    /// Anything open inside the folder: its owner is busy with it.
    private static func isBusy(_ folder: URL, _ open: Set<String>) -> Bool {
        let paths = Set([folder.path, folder.resolvingSymlinksInPath().path])
        return open.contains { path in paths.contains { path == $0 || path.hasPrefix($0 + "/") } }
    }

    /// A folder named after a running app, or one of its helpers.
    private func isRunning(_ name: String) -> Bool {
        let name = name.lowercased()
        return running.contains { id in
            let id = id.lowercased()
            return name == id || name.hasPrefix(id + ".") || id.hasPrefix(name + ".")
        }
    }

    /// `days` keeps recently changed files where they are.
    func scan(_ categories: Set<CleanerRules.Category>, olderThan days: Int) -> [Junk] {
        var found: [Junk] = []
        var listed: Set<String> = []
        let open = openPaths()
        // Leftovers first, so that an orphaned cache is listed once, as what it is.
        for category in [CleanerRules.Category.leftovers, .caches, .logs, .developer] where categories.contains(category) {
            for url in roots(category).flatMap(Self.contents) {
                let name = url.lastPathComponent
                guard !listed.contains(url.path), !excluded.contains(name), !isRunning(name), !Self.isBusy(url, open) else { continue }
                var safety = CleanerRules.Safety.safe
                switch category {
                case .leftovers:
                    guard let id = CleanerRules.bundleID(of: name), CleanerRules.isOrphan(id, installed: installed.union(running)),
                          !isKnown(id) else { continue }
                    safety = .review
                case .caches:
                    guard CleanerRules.mayClearCache(name) else { continue }
                    safety = CleanerRules.safety(of: name)
                case .logs:
                    guard CleanerRules.mayClearCache(name), !name.hasPrefix("Expat") else { continue }
                case .developer:
                    guard !name.hasPrefix(".") else { continue }
                }
                let all = Self.files(in: url)
                // Leftovers go whole; everything else loses only its old files and keeps its folders.
                let chosen = category == .leftovers ? all : all.filter { CleanerRules.isOld($0.modified, days: days, now: now) }
                let size = chosen.reduce(0) { $0 + $1.size }
                guard size > 0 else { continue }
                listed.insert(url.path)
                found.append(Junk(url: url, category: category, size: size, safety: safety,
                                  files: category == .leftovers ? [] : chosen.map(\.url)))
            }
        }
        return found.sorted { $0.size > $1.size }
    }

    private func isAllowed(_ item: Junk) -> Bool {
        let parent = item.url.standardizedFileURL.deletingLastPathComponent().path
        let root = item.url.standardizedFileURL.path + "/"
        return roots(item.category).contains { parent == $0.standardizedFileURL.path }
            && item.files.allSatisfy { $0 == item.url || $0.standardizedFileURL.path.hasPrefix(root) }
    }

    struct Outcome: Equatable {
        var freed: Int64 = 0
        var count = 0
        /// Items left because something was using them by then.
        var busy = 0
        var failed = 0
        var removed: [String] = []
    }

    /// `permanently` applies to caches, logs and developer files. Leftovers always go to the Trash. What
    /// goes to the Trash arrives as one folder that keeps each file's place, so it can be put back.
    func clean(_ items: [Junk], permanently: Bool) -> Outcome {
        var outcome = Outcome()
        let open = openPaths()
        let stamp = ISO8601DateFormatter().string(from: now).replacingOccurrences(of: ":", with: "-")
        let holding = library.appendingPathComponent("Caches/com.hoverfocus.app/Cleaned \(stamp)")
        var held = false
        for item in items {
            guard isAllowed(item) else {
                outcome.failed += 1
                continue
            }
            // Something opened it since the scan.
            guard !isRunning(item.url.lastPathComponent), !Self.isBusy(item.url, open) else {
                outcome.busy += 1
                continue
            }
            do {
                if item.files.isEmpty {
                    try permanently && item.category.isRoutine ? delete(item.url) : trash(item.url)
                    outcome.freed += item.size
                    outcome.removed.append(item.url.path)
                } else {
                    var freed: Int64 = 0
                    for file in item.files where !Self.isOpen(file, open) {
                        guard let values = try? file.resourceValues(forKeys: Self.keys), values.isSymbolicLink != true else { continue }
                        let size = Int64(values.totalFileAllocatedSize ?? 0)
                        if permanently {
                            try delete(file)
                        } else {
                            let target = holding.appendingPathComponent(String(file.path.dropFirst(home.path.count + 1)))
                            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                            try FileManager.default.moveItem(at: file, to: target)
                            held = true
                        }
                        freed += size
                        outcome.removed.append(file.path)
                    }
                    outcome.freed += freed
                }
                outcome.count += 1
            } catch {
                outcome.failed += 1
            }
        }
        if held { do { try trash(holding) } catch { outcome.failed += 1 } }
        log(outcome, permanently: permanently)
        return outcome
    }

    /// A record of every file that went, kept beside the other logs.
    private func log(_ outcome: Outcome, permanently: Bool) {
        guard !outcome.removed.isEmpty else { return }
        let file = library.appendingPathComponent("Logs/Expat Cleaner.log")
        let text = "\(now) \(permanently ? "deleted" : "moved to the Trash") \(outcome.removed.count) files\n"
            + outcome.removed.map { "  \($0)\n" }.joined()
        if let handle = try? FileHandle(forWritingTo: file) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(text.utf8))
            try? handle.close()
        } else {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? text.write(to: file, atomically: true, encoding: .utf8)
        }
    }
}
