import Foundation

private let files = FileManager.default

/// A made-up home, Library and Applications folder. Nothing outside it is read or moved.
private struct Fake {
    let root = work.appendingPathComponent("uninstall")
    var library: URL { root.appendingPathComponent("home/Library") }
    var system: URL { root.appendingPathComponent("Library") }
    var apps: URL { root.appendingPathComponent("Applications") }
    var bin: URL { root.appendingPathComponent("Trash") }

    func app(_ name: String, _ id: String) {
        let contents = apps.appendingPathComponent("\(name).app/Contents")
        try! files.createDirectory(at: contents, withIntermediateDirectories: true)
        (["CFBundleIdentifier": id] as NSDictionary).write(to: contents.appendingPathComponent("Info.plist"), atomically: true)
    }

    func add(_ path: String, _ text: String = "data") {
        let url = root.appendingPathComponent(path)
        try! files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data(text.utf8).write(to: url)
    }

    func exists(_ path: String) -> Bool { files.fileExists(atPath: root.appendingPathComponent(path).path) }

    var uninstaller: Uninstaller {
        var u = Uninstaller()
        u.userLibrary = library
        u.systemLibrary = system
        u.appFolders = [apps]
        u.userTrash = bin
        u.receipts = { _ in [] }
        u.trash = { url in
            try files.createDirectory(at: bin, withIntermediateDirectories: true)
            try files.moveItem(at: url, to: bin.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent))
        }
        return u
    }
}

func uninstallSuite() {
    print("-- Uninstaller")
    let fake = Fake()
    fake.app("Widget", "com.example.widget")
    fake.app("Widget Beta", "com.example.widget.beta")
    fake.app("Notes", "com.apple.Notes")

    let theirs = [
        "home/Library/Preferences/com.example.widget.plist",
        "home/Library/Preferences/ByHost/com.example.widget.ABC.plist",
        "home/Library/Caches/com.example.widget/file",
        "home/Library/Application Support/Widget/file",
        "home/Library/Group Containers/TEAM.com.example.widget/file",
        "home/Library/Containers/com.example.widget/file",
        "home/Library/Saved Application State/com.example.widget.savedState/file",
        "Library/Application Support/com.example.widget/file",
    ]
    let notTheirs = [
        "home/Library/Preferences/com.example.widget.beta.plist",
        "home/Library/Caches/com.example.widgetry/file",
        "home/Library/Caches/com.example.other/file",
        "home/Library/Application Support/Widgets/file",
        "home/Library/Preferences/Widget",
    ]
    (theirs + notTheirs).forEach { fake.add($0) }
    let program = fake.apps.appendingPathComponent("Widget.app/Contents/MacOS/helper").path
    fake.add("home/Library/LaunchAgents/io.widgetco.helper.plist", """
        <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>ProgramArguments</key>
        <array><string>\(program)</string></array></dict></plist>
        """)

    // A helper packed inside, and a container the app's signature would name.
    let helper = fake.apps.appendingPathComponent("Widget.app/Contents/Library/LoginItems/Agent.app/Contents")
    try! files.createDirectory(at: helper, withIntermediateDirectories: true)
    (["CFBundleIdentifier": "io.widgetco.agent"] as NSDictionary).write(to: helper.appendingPathComponent("Info.plist"), atomically: true)
    fake.add("home/Library/Preferences/io.widgetco.agent.plist")
    fake.add("home/Library/Group Containers/ABCDE.shared/file")
    fake.add("home/Library/Group Containers/ABCDE.suite/file")
    fake.app("Gadget", "com.other.gadget")
    fake.add("home/Library/Application Support/Recorded Thing/file")

    var uninstaller = fake.uninstaller
    uninstaller.facts = { app in
        var found = AppFacts.read(app)
        if app.name == "Widget" { found.groups = ["ABCDE.shared", "ABCDE.suite"] }
        if app.name == "Gadget" { found.groups = ["ABCDE.suite"] }
        return found
    }
    let recorded = fake.library.appendingPathComponent("Application Support/Recorded Thing").path
    uninstaller.receipts = { $0.name == "Widget" ? [recorded] : [] }
    var unloaded: [URL] = []
    uninstaller.unload = { unloaded.append($0) }

    let apps = uninstaller.apps()
    check(apps.map(\.name).sorted() == ["Gadget", "Widget", "Widget Beta"], "apps are listed, Apple's left out")
    let widget = apps.first { $0.name == "Widget" }!
    let found = uninstaller.leftovers(of: widget)
    let paths = Set(found.map { $0.url.standardizedFileURL.path.replacingOccurrences(of: fake.root.standardizedFileURL.path + "/", with: "") })
    // The bare name is not offered while a sister app of the same maker is installed.
    let named = "home/Library/Application Support/Widget/file"
    let expected = Set(theirs.filter { $0 != named }.map { $0.hasSuffix("/file") ? String($0.dropLast(5)) : $0 }
        + ["home/Library/LaunchAgents/io.widgetco.helper.plist", "home/Library/Preferences/io.widgetco.agent.plist",
           "home/Library/Group Containers/ABCDE.shared", "home/Library/Application Support/Recorded Thing"])
    check(paths == expected, "finds the app's files and its helper, and nothing else (\(paths.count) of \(expected.count))")
    if paths != expected {
        print("      missing: \(expected.subtracting(paths))\n      extra: \(paths.subtracting(expected))")
    }
    func confidence(_ name: String) -> UninstallRules.Confidence? { found.first { $0.url.lastPathComponent == name }?.confidence }
    check(confidence("com.example.widget.plist") == .certain && confidence("io.widgetco.agent.plist") == .certain
          && confidence("ABCDE.shared") == .certain, "its identifier, its helpers and its own shared container are certain")
    check(confidence("Recorded Thing") == .likely, "what only its installer mentions is likely, not ticked")
    check(!found.contains { $0.url.lastPathComponent == "ABCDE.suite" }, "a container another app also uses stays")
    check(found.allSatisfy { $0.size > 0 }, "with their sizes")

    let apple = Uninstaller.app(at: fake.apps.appendingPathComponent("Notes.app"))!
    check(!uninstaller.canRemove(apple) && uninstaller.leftovers(of: apple).isEmpty
          && uninstaller.remove(apple, with: []).moved.isEmpty && fake.exists("Applications/Notes.app"), "Apple's apps are refused")
    check(!uninstaller.canRemove(InstalledApp(url: URL(fileURLWithPath: "/Applications/Expat.app"), name: "Expat",
                                              bundleID: "com.hoverfocus.app")), "and so is Expat itself")

    let outside = Leftover(url: fake.root.appendingPathComponent("home/Library"), kind: "Caches", size: 0,
                           confidence: .certain, reason: "", needsAdmin: false)
    let chosen = found.filter { $0.confidence == .certain }
    let outcome = uninstaller.remove(widget, with: chosen + [outside])
    check(outcome.failed == [outside.url] && fake.exists("home/Library"), "a folder outside the scanned places is never moved")
    check(outcome.moved.count == chosen.count + 1 && !fake.exists("Applications/Widget.app")
          && chosen.allSatisfy { !files.fileExists(atPath: $0.url.path) }, "the app and ticked files are moved to the Trash")
    check((notTheirs + ["home/Library/Application Support/Widget/file", "Applications/Widget Beta.app"]).allSatisfy(fake.exists),
          "everything else stays")
    check(unloaded.map(\.lastPathComponent) == ["io.widgetco.helper.plist"], "its launch agent is unloaded first")

    // The name alone, with no sister app: offered as possible.
    fake.app("Solo", "net.solo.app")
    fake.add("home/Library/Application Support/Solo/file")
    let solo = Uninstaller.app(at: fake.apps.appendingPathComponent("Solo.app"))!
    check(uninstaller.leftovers(of: solo).first?.confidence == .possible, "a name alone is only possible")

    // Administrator items, moved by one script that never overwrites.
    fake.add("Library/LaunchDaemons/net.solo.app.plist")
    let daemon = fake.system.appendingPathComponent("LaunchDaemons/net.solo.app.plist")
    var scripts: [String] = []
    uninstaller.authorize = { script in
        scripts.append(script)
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", script]
        try! shell.run()
        shell.waitUntilExit()
        return shell.terminationStatus == 0
    }
    let admin = Leftover(url: daemon, kind: "LaunchDaemons", size: 1, confidence: .certain, reason: "", needsAdmin: true)
    let removed = uninstaller.remove(solo, with: [admin])
    check(scripts.count == 1 && removed.failed.isEmpty && !fake.exists("Library/LaunchDaemons/net.solo.app.plist")
          && (files.subpaths(atPath: fake.bin.path) ?? []).contains { $0.hasSuffix("0/net.solo.app.plist") },
          "administrator items go to the Trash after one password")

    fake.app("Twice", "com.example.twice")
    fake.app("Twice 2", "com.example.twice")
    fake.add("home/Library/Caches/com.example.twice/file")
    let twice = Uninstaller.app(at: fake.apps.appendingPathComponent("Twice.app"))!
    check(uninstaller.hasOtherCopy(twice) && uninstaller.leftovers(of: twice).isEmpty, "with a second copy installed, the files stay")

    fake.app("Stuck", "com.example.stuck")
    fake.add("home/Library/Caches/com.example.stuck/file")
    let stuck = Uninstaller.app(at: fake.apps.appendingPathComponent("Stuck.app"))!
    let kept = uninstaller.leftovers(of: stuck)
    uninstaller.trash = { _ in throw CocoaError(.fileWriteNoPermission) }
    let refused = uninstaller.remove(stuck, with: kept)
    check(refused.moved.isEmpty && refused.failed == [stuck.url] && fake.exists("home/Library/Caches/com.example.stuck/file"),
          "if the app cannot be moved, its files stay too")
}
