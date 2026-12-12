import Foundation

struct InstalledApp: Identifiable, Equatable {
    var id: String { url.path }
    let url: URL
    let name: String
    let bundleID: String
}

struct Leftover: Identifiable, Equatable {
    var id: String { url.path }
    let url: URL
    /// The Library folder it is in, such as "Caches".
    let kind: String
    let size: Int64
    let match: UninstallRules.Match
    /// Owned by the system: Expat cannot move it.
    let needsAdmin: Bool
}

/// Finds an app's files and moves them to the Trash. The folders are parameters, so tests use their own.
struct Uninstaller {
    var userLibrary = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
    var systemLibrary = URL(fileURLWithPath: "/Library")
    var appFolders = [URL(fileURLWithPath: "/Applications"),
                      FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
    var trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    /// Stops a launch agent before its file goes.
    var unload: (URL) -> Void = { plist in
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["bootout", "gui/\(getuid())", plist.path]
        process.standardError = FileHandle.nullDevice
        if (try? process.run()) != nil { process.waitUntilExit() }
    }

    private static let userKinds = [
        "Application Support", "Caches", "Preferences", "Preferences/ByHost", "Containers", "Group Containers",
        "Application Scripts", "Logs", "Saved Application State", "HTTPStorages", "WebKit", "Cookies", "LaunchAgents",
    ]
    private static let systemKinds = [
        "Application Support", "Caches", "Preferences", "Logs", "LaunchAgents", "LaunchDaemons", "PrivilegedHelperTools",
    ]
    /// Where a folder with just the app's name is likely to be its own.
    private static let namedKinds: Set<String> = ["Application Support", "Caches", "Logs"]

    private static func contents(_ folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    static func app(at url: URL) -> InstalledApp? {
        guard url.pathExtension == "app",
              let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
              let bundleID = info["CFBundleIdentifier"] as? String else { return nil }
        return InstalledApp(url: url, name: url.deletingPathExtension().lastPathComponent, bundleID: bundleID)
    }

    /// The apps in the Applications folders and one level of folders inside them.
    private func allApps() -> [InstalledApp] {
        appFolders.flatMap(Self.contents).flatMap { url -> [URL] in
            url.pathExtension == "app" ? [url] : Self.contents(url).filter { $0.pathExtension == "app" }
        }.compactMap(Self.app(at:))
    }

    /// Those that may be removed.
    func apps() -> [InstalledApp] {
        allApps().filter { !UninstallRules.isProtected(bundleID: $0.bundleID, path: $0.url.path) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func canRemove(_ app: InstalledApp) -> Bool {
        !UninstallRules.isProtected(bundleID: app.bundleID, path: app.url.resolvingSymlinksInPath().path)
    }

    /// Another installed copy still uses the files, so they are left alone.
    func hasOtherCopy(_ app: InstalledApp) -> Bool {
        allApps().contains { $0.bundleID == app.bundleID && $0.url.standardizedFileURL != app.url.standardizedFileURL }
    }

    /// The app's files, identifier matches first. Takes a while for large folders.
    func leftovers(of app: InstalledApp) -> [Leftover] {
        guard canRemove(app) else { return [] }
        guard !hasOtherCopy(app) else { return [] }
        let others = allApps().map(\.bundleID).filter { $0 != app.bundleID }
        var found: [Leftover] = []
        for (library, kinds) in [(userLibrary, Self.userKinds), (systemLibrary, Self.systemKinds)] {
            for kind in kinds {
                for url in Self.contents(library.appendingPathComponent(kind)) {
                    var match = UninstallRules.match(url.lastPathComponent, bundleID: app.bundleID, appName: app.name,
                                                     others: others, shared: kind == "Group Containers",
                                                     byName: Self.namedKinds.contains(kind))
                    // A helper that starts a program inside the app is the app's, whatever it is called.
                    if match == nil && kind.hasPrefix("Launch") && Self.launches(url, inside: app.url) { match = .identifier }
                    guard let match else { continue }
                    found.append(Leftover(url: url, kind: kind, size: Self.size(of: url), match: match,
                                          needsAdmin: !Self.canMove(url)))
                }
            }
        }
        return found.sorted { ($0.match == .name ? 1 : 0, -$0.size) < ($1.match == .name ? 1 : 0, -$1.size) }
    }

    private static func launches(_ plist: URL, inside app: URL) -> Bool {
        guard let job = NSDictionary(contentsOf: plist) else { return false }
        let program = job["Program"] as? String ?? (job["ProgramArguments"] as? [String])?.first
        return program?.hasPrefix(app.path + "/") == true
    }

    /// Moving needs the right to change the folder, and in a sticky one, to own the item.
    private static func canMove(_ url: URL) -> Bool {
        let owner = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.ownerAccountID] as? Int
        return FileManager.default.isWritableFile(atPath: url.deletingLastPathComponent().path) && owner != 0
    }

    static func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        func one(_ url: URL) -> Int64 {
            let values = try? url.resourceValues(forKeys: keys)
            return values?.isRegularFile == true ? Int64(values?.totalFileAllocatedSize ?? 0) : 0
        }
        var total = one(url)
        if let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) {
            for case let child as URL in enumerator { total += one(child) }
        }
        return total
    }

    /// Only an app in an Applications folder, or something directly in one of the scanned Library folders.
    private func isRemovable(_ url: URL) -> Bool {
        let parent = url.standardizedFileURL.deletingLastPathComponent().path
        if url.pathExtension == "app" {
            return appFolders.contains { parent == $0.standardizedFileURL.path || parent.hasPrefix($0.standardizedFileURL.path + "/") }
        }
        return [(userLibrary, Self.userKinds), (systemLibrary, Self.systemKinds)].contains { library, kinds in
            kinds.contains { parent == library.appendingPathComponent($0).standardizedFileURL.path }
        }
    }

    struct Outcome: Equatable {
        var moved: [URL] = []
        var failed: [URL] = []
    }

    /// Moves the app and the chosen files to the Trash. Nothing is deleted.
    func remove(_ app: InstalledApp, with chosen: [Leftover]) -> Outcome {
        var outcome = Outcome()
        guard canRemove(app) else { return Outcome(moved: [], failed: [app.url]) }
        func move(_ url: URL) {
            guard isRemovable(url) else { return outcome.failed.append(url) }
            do {
                try trash(url)
                outcome.moved.append(url)
            } catch {
                outcome.failed.append(url)
            }
        }
        // Helpers stop first, so none of them writes its files again.
        chosen.filter { $0.kind == "LaunchAgents" && !$0.needsAdmin }.forEach { unload($0.url) }
        move(app.url)
        // If the app could not go, its files stay with it.
        guard outcome.failed.isEmpty else { return outcome }
        chosen.forEach { move($0.url) }
        return outcome
    }
}
