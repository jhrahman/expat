import Foundation

private let files = FileManager.default

func cleanerSuite() {
    print("-- Cleaner")
    let home = work.appendingPathComponent("cleaner/home")
    let bin = work.appendingPathComponent("cleaner/Trash")
    let old = Date().addingTimeInterval(-40 * 86_400)
    func add(_ path: String, modified: Date = old, bytes: Int = 8192) {
        let url = home.appendingPathComponent(path)
        try! files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data(count: bytes).write(to: url)
        var at = url
        while at.path != home.appendingPathComponent("Library").path && at.path.hasPrefix(home.path + "/") {
            try! files.setAttributes([.modificationDate: modified], ofItemAtPath: at.path)
            at.deleteLastPathComponent()
        }
    }
    add("Library/Caches/com.example.tool/a", bytes: 200_000)
    add("Library/Caches/com.example.running/a")
    add("Library/Caches/com.apple.thing/a")
    add("Library/Caches/com.example.fresh/a", modified: Date())
    add("Library/Logs/tool/old.log")
    add("Library/Developer/Xcode/DerivedData/Project-abc/a")
    add("Library/Preferences/com.gone.editor.plist")
    add("Library/Application Support/com.gone.editor/data")
    add("Library/Preferences/com.example.helper.plist")
    add("Library/Preferences/com.apple.finder.plist")
    add("Library/Application Support/Some Folder/data")
    add("Documents/keep.txt")
    try! files.createSymbolicLink(at: home.appendingPathComponent("Library/Caches/link"),
                                  withDestinationURL: home.appendingPathComponent("Documents"))

    var cleaner = Cleaner()
    cleaner.home = home
    cleaner.installed = ["com.example.tool"]
    cleaner.running = ["com.example.running"]
    var trashed: [URL] = [], deleted: [URL] = []
    cleaner.trash = { url in
        try files.createDirectory(at: bin, withIntermediateDirectories: true)
        try files.moveItem(at: url, to: bin.appendingPathComponent(UUID().uuidString))
        trashed.append(url)
    }
    cleaner.delete = { try files.removeItem(at: $0); deleted.append($0) }

    let found = cleaner.scan(Set(CleanerRules.Category.allCases), olderThan: 7)
    func names(_ category: CleanerRules.Category) -> Set<String> {
        Set(found.filter { $0.category == category }.map(\.url.lastPathComponent))
    }
    check(names(.caches) == ["com.example.tool"],
          "caches: not a running app's, not Apple's, not fresh ones, not through links (\(names(.caches).sorted()))")
    check(names(.logs) == ["tool"] && names(.developer) == ["Project-abc"], "old logs and build folders are found")
    check(names(.leftovers) == ["com.gone.editor.plist", "com.gone.editor"],
          "leftovers: only of apps that are gone (\(names(.leftovers).sorted()))")
    check(found.allSatisfy { $0.size > 0 } && found.first?.url.lastPathComponent == "com.example.tool", "largest first, with sizes")
    check(cleaner.scan([.caches], olderThan: 0).map(\.url.lastPathComponent).contains("com.example.fresh"),
          "with no age limit, fresh caches count too")

    let outside = Junk(url: home.appendingPathComponent("Documents"), category: .caches, size: 1)
    let outcome = cleaner.clean(found + [outside], permanently: true)
    check(outcome.failed == 1 && files.fileExists(atPath: home.appendingPathComponent("Documents/keep.txt").path),
          "nothing outside the cleaned folders is ever touched")
    check(outcome.count == found.count && outcome.freed == found.reduce(0) { $0 + $1.size }, "what was freed is counted")
    check(Set(deleted.map(\.lastPathComponent)) == ["com.example.tool", "tool", "Project-abc"]
          && Set(trashed.map(\.lastPathComponent)) == ["com.gone.editor.plist", "com.gone.editor"],
          "leftovers go to the Trash even when the rest is deleted")

    // The schedule.
    let settings = CleanerSettings(defaults: testDefaults)
    settings.config.schedule = .weekly
    settings.config.days = 0
    let model = CleanerModel(settings: settings)
    model.make = { cleaner }
    add("Library/Caches/com.example.tool/b")
    add("Library/Preferences/com.gone.editor.plist")
    settings.lastRun = Date()
    model.runIfDue()
    pause(0.5)
    check(files.fileExists(atPath: home.appendingPathComponent("Library/Caches/com.example.tool").path), "not before it is due")
    settings.lastRun = Date().addingTimeInterval(-8 * 86_400)
    trashed = []
    model.runIfDue()
    check(eventually(5) { settings.lastResult != nil && !files.fileExists(atPath: home.appendingPathComponent("Library/Caches/com.example.tool").path) },
          "when due it cleans caches and logs")
    check(files.fileExists(atPath: home.appendingPathComponent("Library/Preferences/com.gone.editor.plist").path),
          "and never leftovers")

    // By hand.
    settings.config.days = 7
    add("Library/Caches/com.example.tool/c")
    model.scan()
    check(eventually(5) { model.step == .review }, "a scan ends in a review")
    check(model.found.filter { model.chosen.contains($0.id) }.allSatisfy { $0.category.isRoutine }
          && model.found.contains { $0.category == .leftovers }, "leftovers are listed but not ticked")
    model.clean()
    check(eventually(5) { if case .done = model.step { return true }; return false }, "cleaning reports what it did")

    // Reading this Mac changes nothing.
    let real = CleanerModel.machine()
    check(real.installed.count > 10 && !real.running.isEmpty, "installed and running apps of this Mac are known")
    let here = real.scan(Set(CleanerRules.Category.allCases), olderThan: 7)
    for item in here where item.category == .leftovers {
        print("INFO  leftover here: \(item.url.path.replacingOccurrences(of: real.home.path, with: "~"))")
    }
    check(!here.contains { $0.url.lastPathComponent.hasPrefix("com.apple.") || $0.url.lastPathComponent.hasPrefix("com.hoverfocus") },
          "a scan of this Mac offers nothing of Apple's or Expat's (\(here.count) items, \(here.filter { $0.category == .leftovers }.count) leftovers)")
}
