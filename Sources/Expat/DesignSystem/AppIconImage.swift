import Cocoa

/// The icons of other apps, for lists. Asking the system costs a little each time and its images carry
/// every size up to 1024 points, so one small copy of each is kept, and let go when memory is short.
enum AppIconImage {
    private static let kept: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 80
        return cache
    }()
    static let side: CGFloat = 24

    static func of(_ path: String) -> NSImage {
        if let found = kept.object(forKey: path as NSString) { return found }
        let full = NSWorkspace.shared.icon(forFile: path)
        let pixels = Int(side * 2)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return full }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        full.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        let small = NSImage(size: NSSize(width: side, height: side))
        small.addRepresentation(rep)
        kept.setObject(small, forKey: path as NSString)
        return small
    }
}
