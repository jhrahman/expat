import Cocoa
import ScreenCaptureKit

/// Window images for the switcher's tiles. Reading another app's window needs Screen Recording; without it
/// nothing is asked of macOS and the tiles keep their icons. Pictures are taken only while the panel is open.
enum SwitcherCapture {
    static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Asks once; macOS shows its own prompt. After a refusal the Privacy pane is the only way.
    static func request() {
        if !CGRequestScreenCaptureAccess() { openSystemSettings() }
    }

    static func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Takes each window's picture, at most `width` x `height` points, and hands it over on the main thread as
    /// it arrives. `each` is not called for a window that cannot be captured (minimized, on another Space).
    static func capture(_ windows: [(index: Int, id: CGWindowID)], width: CGFloat, height: CGFloat, scale: CGFloat,
                        each: @escaping (Int, NSImage) -> Void) {
        guard isAllowed, !windows.isEmpty else { return }
        if #available(macOS 14.0, *) {
            Task.detached(priority: .userInitiated) {
                guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return }
                let known = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
                for (index, id) in windows {
                    guard let window = known[id], window.frame.width > 1, window.frame.height > 1 else { continue }
                    let fit = min(width / window.frame.width, height / window.frame.height, 1)
                    let configuration = SCStreamConfiguration()
                    configuration.width = max(1, Int(window.frame.width * fit * scale))
                    configuration.height = max(1, Int(window.frame.height * fit * scale))
                    configuration.showsCursor = false
                    guard let image = try? await SCScreenshotManager.captureImage(
                        contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: configuration)
                    else { continue }
                    let picture = NSImage(cgImage: image, size: NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale))
                    await MainActor.run { each(index, picture) }
                }
            }
        } else {
            // macOS 13 has no screenshot call of its own: the older one is looked up, as it is gone from newer SDKs.
            DispatchQueue.global(qos: .userInitiated).async {
                guard let create = legacy else { return }
                for (index, id) in windows {
                    guard let image = create(.null, .optionIncludingWindow, id, [.boundsIgnoreFraming, .bestResolution])?.takeRetainedValue()
                    else { continue }
                    let fit = min(width * scale / CGFloat(image.width), height * scale / CGFloat(image.height), 1)
                    let size = NSSize(width: CGFloat(image.width) * fit / scale, height: CGFloat(image.height) * fit / scale)
                    let picture = NSImage(cgImage: image, size: size)
                    DispatchQueue.main.async { each(index, picture) }
                }
            }
        }
    }

    private typealias Create = @convention(c) (CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption) -> Unmanaged<CGImage>?
    private static let legacy: Create? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(symbol, to: Create.self)
    }()
}
