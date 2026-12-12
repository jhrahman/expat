import Foundation
import Security

/// What an app says about itself: its signature, what is packed inside it, and what installed it.
enum AppFacts {
    static func read(_ app: InstalledApp) -> UninstallRules.App {
        var facts = UninstallRules.App(bundleID: app.bundleID, name: app.name)
        let signature = signing(app.url)
        facts.team = signature.team
        facts.groups = signature.groups
        facts.parts = parts(inside: app.url)
        return facts
    }

    static func signing(_ url: URL) -> (team: String?, groups: [String]) {
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let found = info as? [String: Any] else { return (nil, []) }
        let entitlements = found[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        return (found[kSecCodeInfoTeamIdentifier as String] as? String,
                entitlements?["com.apple.security.application-groups"] as? [String] ?? [])
    }

    /// Bundle IDs of the helpers, extensions and services packed into the app.
    static func parts(inside app: URL) -> [String] {
        let folders = ["Contents/Library/LoginItems", "Contents/PlugIns", "Contents/XPCServices", "Contents/Helpers",
                       "Contents/Library/SystemExtensions", "Contents/Library/LaunchServices", "Contents/Extensions",
                       "Contents/Frameworks"]
        var found: Set<String> = []
        for folder in folders {
            let url = app.appendingPathComponent(folder)
            for item in (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
            where ["app", "appex", "xpc", "systemextension"].contains(item.pathExtension) {
                let info = NSDictionary(contentsOf: item.appendingPathComponent("Contents/Info.plist"))
                if let id = info?["CFBundleIdentifier"] as? String, !id.hasPrefix("com.apple.") { found.insert(id) }
            }
        }
        return found.sorted()
    }

    private static func pkgutil(_ arguments: [String]) -> [String] {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/pkgutil")
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
    }

    /// Paths that the app's installer package recorded as its own, outside the app.
    static func installed(by app: InstalledApp) -> [String] {
        let id = app.bundleID.lowercased()
        return pkgutil(["--pkgs"]).filter { $0.lowercased() == id || $0.lowercased().hasPrefix(id + ".") }.flatMap { package in
            let info = pkgutil(["--pkg-info", package])
            let location = info.first { $0.hasPrefix("location: ") }.map { String($0.dropFirst(10)) } ?? ""
            let root = URL(fileURLWithPath: "/").appendingPathComponent(location)
            return pkgutil(["--files", package]).map { root.appendingPathComponent($0).path }
        }
    }

    /// The Homebrew cask that installed it, which should also be told.
    static func cask(of app: InstalledApp) -> String? {
        for root in ["/opt/homebrew/Caskroom", "/usr/local/Caskroom"] {
            for cask in (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? [] {
                let versions = (try? FileManager.default.contentsOfDirectory(atPath: "\(root)/\(cask)")) ?? []
                if versions.contains(where: {
                    FileManager.default.fileExists(atPath: "\(root)/\(cask)/\($0)/\(app.url.lastPathComponent)")
                }) { return cask }
            }
        }
        return nil
    }
}
