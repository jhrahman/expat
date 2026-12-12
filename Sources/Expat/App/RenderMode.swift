#if DEV
import SwiftUI

/// "--render <folder>": draws every settings tab and panel tab to PNG without showing a window, for checks
/// that must not get in the way of whoever is using the Mac. Exits when done.
enum RenderMode {
    static func run(into path: String) -> Never {
        let out = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        NetworkModel.shared.fill()
        SystemModel.shared.fill()
        MixerModel.shared.fill()
        DisplayModel.shared.fill()
        ColorSettings.shared.history = ["#2F7FEE", "#1E1E2E", "#F38BA8"]
        for (name, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            NSApp.appearance = NSAppearance(named: appearance)
            for tab in [SettingsRouter.general] + Registry.utilities.map(\.id) {
                SettingsRouter.shared.selection = tab
                save(SettingsView().frame(height: 1100), to: out.appendingPathComponent("settings-\(name)-\(tab).png"))
            }
            for tab in [PanelView.controls] + Registry.utilities.compactMap({ $0.power.isOn ? $0.panelTab()?.id : nil }) {
                save(PanelView(selection: tab).background(Theme.window), to: out.appendingPathComponent("panel-\(name)-\(tab).png"))
            }
        }
        exit(0)
    }

    /// "--shots <folder>": the settings window as it looks on screen, one per tab and appearance, with demo
    /// data only, for the product page. Pass the switch keys as arguments to show utilities on.
    static func shots(into path: String) -> Never {
        let out = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        NetworkModel.shared.fill()
        SystemModel.shared.fill()
        MixerModel.shared.fill()
        DisplayModel.shared.fill()
        UninstallerModel.shared.fill()
        SwitchControl.drawnForShots = true
        ColorSettings.shared.history = ["#2F7FEE", "#1E1E2E", "#F38BA8"]
        for (name, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            NSApp.appearance = NSAppearance(named: appearance)
            for tab in Registry.utilities.map(\.id) {
                SettingsRouter.shared.selection = tab
                save(SettingsView().frame(height: 640)
                        .environment(\.controlActiveState, .key)
                        .overlay(TrafficLights(), alignment: .topLeading)
                        .clipShape(RoundedRectangle(cornerRadius: 11)),
                     to: out.appendingPathComponent("\(tab)-\(name).png"), scale: 2)
            }
        }
        exit(0)
    }

    private struct TrafficLights: View {
        var body: some View {
            HStack(spacing: 8) {
                ForEach([0xFF5F57, 0xFEBC2E, 0x28C840], id: \.self) { rgb in
                    Circle().fill(Color(red: Double(rgb >> 16 & 0xFF) / 255, green: Double(rgb >> 8 & 0xFF) / 255,
                                        blue: Double(rgb & 0xFF) / 255))
                        .frame(width: 12, height: 12)
                }
            }
            .padding(14)
        }
    }

    /// Controls draw as they do in the window in use, without it being shown or taking focus.
    private final class KeyLookingWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
        @objc func _hasActiveAppearance() -> Bool { true }
        @objc func _hasKeyAppearance() -> Bool { true }
    }

    private static func save<V: View>(_ view: V, to url: URL, scale: CGFloat? = nil) {
        let host = NSHostingView(rootView: view)
        host.frame.size = host.fittingSize
        let window = KeyLookingWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        // Lets SwiftUI lay out and load images.
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        // The window is on no screen, so a sharp picture has to be asked for.
        let sharp = scale.flatMap {
            NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(host.bounds.width * $0), pixelsHigh: Int(host.bounds.height * $0),
                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        }
        sharp?.size = host.bounds.size
        guard let image = sharp ?? host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: url)
        window.contentView = nil
    }
}
#endif
