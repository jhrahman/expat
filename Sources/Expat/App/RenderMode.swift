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

    private static func save<V: View>(_ view: V, to url: URL) {
        let host = NSHostingView(rootView: view)
        host.frame.size = host.fittingSize
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        // Lets SwiftUI lay out and load images.
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        guard let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: url)
        window.contentView = nil
    }
}
#endif
