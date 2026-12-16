import Foundation
import CryptoKit
import Security

/// Replaces the installed app with the one in a downloaded DMG, after checking that it is what the
/// release said it was. The old copy is put back if anything goes wrong.
struct UpdateInstaller {
    enum Failure: LocalizedError {
        case download, image, contents, version, signature, replace

        var errorDescription: String? {
            switch self {
            case .download: return "The download does not match the release. Try again."
            case .image: return "The downloaded disk image could not be opened."
            case .contents: return "The disk image does not contain Expat."
            case .version: return "The disk image does not contain a newer version."
            case .signature: return "The new app is not signed as this one is, so it was not installed."
            case .replace: return "Expat could not be replaced. Download the new version from the release page."
            }
        }
    }

    /// The installed app to replace.
    let app: URL
    let bundleID: String
    let version: String
    /// What the new app's signature has to satisfy; nil when this copy carries no certificate to compare.
    let requirement: SecRequirement?
    var move: (URL, URL) throws -> Void = { try FileManager.default.moveItem(at: $0, to: $1) }
    /// Told where the work has got to, from whatever thread install runs on.
    var stage: (Stage) -> Void = { _ in }

    enum Stage { case verifying, installing }

    func install(dmg: URL, release: Release) throws {
        let files = FileManager.default
        stage(.verifying)
        guard let data = try? Data(contentsOf: dmg, options: .mappedIfSafe), data.count == release.size,
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == release.sha256
        else { throw Failure.download }

        let work = files.temporaryDirectory.appendingPathComponent("expat-update-\(UUID().uuidString)")
        let mount = work.appendingPathComponent("image")
        try files.createDirectory(at: mount, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: work) }
        guard Self.run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, dmg.path])
        else { throw Failure.image }
        defer { _ = Self.run("/usr/bin/hdiutil", ["detach", "-force", mount.path]) }

        let new = mount.appendingPathComponent("Expat.app")
        let info = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == bundleID else { throw Failure.contents }
        guard let found = info?["CFBundleShortVersionString"] as? String, found == release.version,
              UpdateRules.isNewer(found, than: version) else { throw Failure.version }

        stage(.installing)
        // Copied next to the old one, so the swap is two renames on the same volume.
        let folder = app.deletingLastPathComponent()
        let staged = folder.appendingPathComponent(".Expat-new-\(UUID().uuidString).app")
        let old = folder.appendingPathComponent(".Expat-old-\(UUID().uuidString).app")
        defer { try? files.removeItem(at: staged) }
        do { try files.copyItem(at: new, to: staged) } catch { throw Failure.replace }
        // Checked on the copy that is going to run.
        guard Self.isValid(staged, requirement) else { throw Failure.signature }
        do { try move(app, old) } catch { throw Failure.replace }
        do {
            try move(staged, app)
        } catch {
            try? files.moveItem(at: old, to: app)
            throw Failure.replace
        }
        try? files.removeItem(at: old)
    }

    static func isValid(_ app: URL, _ requirement: SecRequirement?) -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    /// The running app's own designated requirement. An ad-hoc signature only describes that exact build,
    /// so it gives none.
    static func ownRequirement() -> SecRequirement? {
        var me: SecCode?
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let certificates = (info as? [String: Any])?[kSecCodeInfoCertificates as String] as? [Any],
              !certificates.isEmpty else { return nil }
        var requirement: SecRequirement?
        SecCodeCopyDesignatedRequirement(code, [], &requirement)
        return requirement
    }

    private static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
