import Foundation

struct Junk: Identifiable, Equatable {
    var id: String { url.path }
    let url: URL
    let category: CleanerRules.Category
    let size: Int64
}

/// Finds what can be cleared and clears it. The folders are parameters, so tests use their own.
struct Cleaner {
    var home = FileManager.default.homeDirectoryForCurrentUser
    /// Bundle IDs of installed and running apps.
    var installed: Set<String> = []
    /// Asks the system about an app kept somewhere unusual.
    var isKnown: (String) -> Bool = { _ in false }
    /// Running apps keep their caches.
    var running: Set<String> = []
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

    /// Size on disk, and when anything inside was last changed.
    static func measure(_ url: URL) -> (size: Int64, modified: Date) {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey, .contentModificationDateKey,
                                         .isSymbolicLinkKey]
        var size: Int64 = 0
        var modified = Date.distantPast
        func add(_ url: URL) {
            guard let values = try? url.resourceValues(forKeys: keys) else { return }
            if values.isRegularFile == true { size += Int64(values.totalFileAllocatedSize ?? 0) }
            modified = max(modified, values.contentModificationDate ?? .distantPast)
        }
        add(url)
        if let inside = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) {
            for case let child as URL in inside { add(child) }
        }
        return (size, modified)
    }

    /// `days` keeps recently used caches and logs out of the list.
    func scan(_ categories: Set<CleanerRules.Category>, olderThan days: Int) -> [Junk] {
        var found: [Junk] = []
        var listed: Set<String> = []
        // Leftovers first, so that an orphaned cache is listed once, as what it is.
        for category in [CleanerRules.Category.leftovers, .caches, .logs, .developer] where categories.contains(category) {
            for url in roots(category).flatMap(Self.contents) {
                let name = url.lastPathComponent
                guard !listed.contains(url.path) else { continue }
                // A link points somewhere else: never follow one out of these folders.
                if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true { continue }
                switch category {
                case .leftovers:
                    guard let id = CleanerRules.bundleID(of: name), CleanerRules.isOrphan(id, installed: installed.union(running)),
                          !isKnown(id) else { continue }
                case .caches:
                    guard CleanerRules.mayClearCache(name), !isInUse(name) else { continue }
                case .logs:
                    guard CleanerRules.mayClearCache(name), !name.hasPrefix("Expat"), !isInUse(name) else { continue }
                case .developer:
                    guard !name.hasPrefix(".") else { continue }
                }
                let (size, modified) = Self.measure(url)
                guard size > 0, category == .leftovers || CleanerRules.isOld(modified, days: days, now: now) else { continue }
                listed.insert(url.path)
                found.append(Junk(url: url, category: category, size: size))
            }
        }
        return found.sorted { $0.size > $1.size }
    }

    /// A folder named after a running app, or one of its helpers.
    private func isInUse(_ name: String) -> Bool {
        running.contains { name == $0 || name.hasPrefix($0 + ".") }
    }

    private func isAllowed(_ item: Junk) -> Bool {
        let parent = item.url.standardizedFileURL.deletingLastPathComponent().path
        return roots(item.category).contains { parent == $0.standardizedFileURL.path }
    }

    struct Outcome: Equatable {
        var freed: Int64 = 0
        var count = 0
        var failed = 0
    }

    /// `permanently` applies to caches, logs and developer files. Leftovers always go to the Trash.
    func clean(_ items: [Junk], permanently: Bool) -> Outcome {
        var outcome = Outcome()
        for item in items {
            guard isAllowed(item) else {
                outcome.failed += 1
                continue
            }
            do {
                try permanently && item.category.isRoutine ? delete(item.url) : trash(item.url)
                outcome.freed += item.size
                outcome.count += 1
            } catch {
                outcome.failed += 1
            }
        }
        return outcome
    }
}
