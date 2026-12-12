import Foundation

/// Which app a running program belongs to.
enum AppBundle {
    /// The outermost .app on a path, so helpers count for their app. A program outside one stands for itself.
    static func outermost(_ path: String) -> (name: String, path: String) {
        var bundle = ""
        for part in path.split(separator: "/") {
            bundle += "/" + part
            if part.hasSuffix(".app") { return (String(part.dropLast(4)), bundle) }
        }
        return (String(path.split(separator: "/").last ?? ""), path)
    }
}
