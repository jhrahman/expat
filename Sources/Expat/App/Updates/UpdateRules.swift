import Foundation

/// A published version, as GitHub describes it.
struct Release: Equatable {
    let version: String
    let notes: String
    let page: URL
    let download: URL
    let size: Int
    /// Hex, from the asset's digest.
    let sha256: String
}

enum UpdateRules {
    static let assetName = "Expat.dmg"
    /// Checks run about every 12 hours and a notice may follow each one, so two a day at most. The gap is a
    /// little under 12 hours because the system schedules checks with some give.
    static let checkInterval: TimeInterval = 12 * 3600
    static let noticeGap: TimeInterval = 11 * 3600

    /// Whether to put up the notice for a release the scheduled check has just found.
    static func shouldNotify(now: Date, lastNotice: Date?, skipped: String?, version: String) -> Bool {
        if skipped == version { return false }
        guard let lastNotice else { return true }
        return now.timeIntervalSince(lastNotice) >= noticeGap
    }

    /// "4.2 of 6.1 MB, 68%" while a download runs.
    static func progressText(received: Int64, total: Int64) -> String {
        let percent = percent(received: received, total: total)
        let mb = { (n: Int64) in String(format: "%.1f", Double(n) / 1_000_000) }
        return total > 0 ? "\(mb(received)) of \(mb(total)) MB, \(percent)%" : "\(mb(received)) MB"
    }

    static func percent(received: Int64, total: Int64) -> Int {
        total > 0 ? max(0, min(100, Int((Double(received) / Double(total) * 100).rounded(.down)))) : 0
    }

    /// The answer of GitHub's "latest release" call. nil unless it has a DMG that can be verified.
    static func release(from data: Data) -> Release? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["draft"] as? Bool != true, json["prerelease"] as? Bool != true,
              let tag = json["tag_name"] as? String, let version = version(tag),
              let page = (json["html_url"] as? String).flatMap(URL.init(string:)),
              let asset = (json["assets"] as? [[String: Any]])?.first(where: { $0["name"] as? String == assetName }),
              let download = (asset["browser_download_url"] as? String).flatMap(URL.init(string:)),
              let size = asset["size"] as? Int,
              let digest = asset["digest"] as? String, digest.hasPrefix("sha256:") else { return nil }
        return Release(version: version, notes: json["body"] as? String ?? "", page: page,
                       download: download, size: size, sha256: String(digest.dropFirst(7)).lowercased())
    }

    /// "v0.4.1" or "0.4.1" as "0.4.1"; nil for anything that is not a dotted number.
    static func version(_ tag: String) -> String? {
        let number = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let parts = number.split(separator: ".", omittingEmptySubsequences: false)
        return !parts.isEmpty && parts.allSatisfy { Int($0) != nil } ? number : nil
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let parts = { (v: String) in v.split(separator: ".").map { Int($0) ?? 0 } }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let (left, right) = (i < x.count ? x[i] : 0, i < y.count ? y[i] : 0)
            if left != right { return left > right }
        }
        return false
    }
}
