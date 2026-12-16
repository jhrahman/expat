import Foundation
import CryptoKit
import Combine

private let files = FileManager.default

private func shell(_ tool: String, _ arguments: [String]) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: tool)
    p.arguments = arguments
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try! p.run()
    p.waitUntilExit()
    if p.terminationStatus != 0 { check(false, "fixture: \(tool) \(arguments.joined(separator: " "))") }
}

private func makeApp(at app: URL, version: String, id: String = "com.hoverfocus.app") {
    let macos = app.appendingPathComponent("Contents/MacOS")
    try! files.createDirectory(at: macos, withIntermediateDirectories: true)
    try! files.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: macos.appendingPathComponent("Expat"))
    let info: NSDictionary = ["CFBundleIdentifier": id, "CFBundleExecutable": "Expat", "CFBundleShortVersionString": version,
                              "CFBundlePackageType": "APPL"]
    info.write(to: app.appendingPathComponent("Contents/Info.plist"), atomically: true)
    shell("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
}

private func version(of app: URL) -> String? {
    NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
}

private struct Fixture {
    let folder: URL
    let installed: URL
    let dmg: URL
    let release: Release

    init(_ name: String, new: String, id: String = "com.hoverfocus.app", tamper: Bool = false) {
        folder = work.appendingPathComponent("update-\(name)")
        installed = folder.appendingPathComponent("Applications/Expat.app")
        makeApp(at: installed, version: "0.4.1")
        let image = folder.appendingPathComponent("image")
        let app = image.appendingPathComponent("Expat.app")
        makeApp(at: app, version: new, id: id)
        // Changed after signing.
        if tamper { try! Data("x".utf8).write(to: app.appendingPathComponent("Contents/MacOS/extra")) }
        dmg = folder.appendingPathComponent("Expat.dmg")
        shell("/usr/bin/hdiutil", ["create", "-quiet", "-volname", "Expat", "-srcfolder", image.path, "-format", "UDZO", dmg.path])
        let data = try! Data(contentsOf: dmg)
        release = Release(version: new, notes: "", page: dmg, download: dmg, size: data.count,
                          sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
    }

    func installer(_ requirement: SecRequirement? = nil) -> UpdateInstaller {
        UpdateInstaller(app: installed, bundleID: "com.hoverfocus.app", version: "0.4.1", requirement: requirement)
    }

    /// Only the app, with nothing left over from the swap.
    var isClean: Bool { (try? files.contentsOfDirectory(atPath: installed.deletingLastPathComponent().path)) == ["Expat.app"] }

    func fails(_ installer: UpdateInstaller, _ release: Release, _ what: String) {
        var failed = false
        do { try installer.install(dmg: dmg, release: release) } catch { failed = true }
        check(failed && version(of: installed) == "0.4.1" && isClean, what)
    }
}

func updateSuite() {
    print("-- Updates")
    let good = Fixture("good", new: "0.4.2")

    // The check itself, from a feed on disk shaped like GitHub's answer.
    let feed = good.folder.appendingPathComponent("latest.json")
    let json: [String: Any] = [
        "tag_name": "v0.4.2", "html_url": "https://github.com/jhrahman/expat/releases/tag/v0.4.2", "body": "Notes",
        "assets": [["name": "Expat.dmg", "browser_download_url": good.dmg.absoluteString, "size": good.release.size,
                    "digest": "sha256:\(good.release.sha256)"]],
    ]
    try! JSONSerialization.data(withJSONObject: json).write(to: feed)
    let updater = Updater(defaults: testDefaults, feed: feed, version: "0.4.1")
    updater.check()
    eventually { updater.release != nil }
    check(updater.release?.version == "0.4.2" && updater.release?.notes == "Notes", "a newer release is found")
    let current = Updater(defaults: testDefaults, feed: feed, version: "0.4.2")
    current.check()
    check(eventually { current.state == .upToDate }, "the same version is not offered")
    let offline = Updater(defaults: testDefaults, feed: good.folder.appendingPathComponent("missing"), version: "0.4.1")
    offline.check(quietly: true)
    pause(1)
    check(offline.state == .idle, "a failed daily check says nothing")
    offline.check()
    check(eventually { if case .failed = offline.state { return true }; return false }, "a failed check by hand says why")

    // Download and install, end to end.
    var relaunched = false
    var seen: [String] = []
    var lastPercent = -1
    var rising = true
    let watch = updater.$state.sink { state in
        switch state {
        case .downloading(let received, let total):
            let p = UpdateRules.percent(received: received, total: total)
            if p < lastPercent { rising = false }
            lastPercent = p
            if !seen.contains("downloading") { seen.append("downloading") }
        case .verifying: if !seen.contains("verifying") { seen.append("verifying") }
        case .installing: if !seen.contains("installing") { seen.append("installing") }
        case .relaunching: if !seen.contains("relaunching") { seen.append("relaunching") }
        default: break
        }
    }
    updater.install(good.installer()) { relaunched = true }
    eventually(60) { relaunched || !updater.isBusy }
    watch.cancel()
    check(seen == ["downloading", "verifying", "installing", "relaunching"] && rising, "an update goes through its stages with a rising percentage: \(seen)")
    check(relaunched && version(of: good.installed) == "0.4.2" && good.isClean, "the new version replaces the old one")

    var wrong = Fixture("digest", new: "0.4.2")
    wrong.fails(wrong.installer(), Release(version: "0.4.2", notes: "", page: wrong.dmg, download: wrong.dmg,
                                           size: wrong.release.size, sha256: String(repeating: "0", count: 64)),
                "a download that does not match its digest is refused")
    wrong = Fixture("old", new: "0.4.0")
    wrong.fails(wrong.installer(), wrong.release, "an older version is refused")
    wrong = Fixture("other", new: "0.4.2", id: "com.example.other")
    wrong.fails(wrong.installer(), wrong.release, "another app in the image is refused")
    wrong = Fixture("tampered", new: "0.4.2", tamper: true)
    wrong.fails(wrong.installer(), wrong.release, "a broken signature is refused")

    wrong = Fixture("signer", new: "0.4.2")
    var requirement: SecRequirement?
    SecRequirementCreateWithString("anchor apple" as CFString, [], &requirement)
    wrong.fails(wrong.installer(requirement), wrong.release, "an app signed by someone else is refused")

    wrong = Fixture("swap", new: "0.4.2")
    var broken = wrong.installer()
    var moves = 0
    broken.move = { from, to in
        moves += 1
        if moves == 2 { throw UpdateInstaller.Failure.replace }
        try files.moveItem(at: from, to: to)
    }
    wrong.fails(broken, wrong.release, "a swap that fails half way puts the old app back")
}
