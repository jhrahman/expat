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
                save(SettingsView().frame(width: 900, height: 1100), to: out.appendingPathComponent("settings-\(name)-\(tab).png"))
            }
            // The window at other widths: icon rail, sidebar, and the column held in the middle.
            for width in [600, 800, 1000, 1400] {
                for tab in [SettingsRouter.general, "snap", "scroll", "displays"] {
                    SettingsRouter.shared.selection = tab
                    save(SettingsView().frame(width: CGFloat(width), height: 800),
                         to: out.appendingPathComponent("settings-\(name)-\(tab)-w\(width).png"))
                }
            }
            for tab in [PanelView.controls] + Registry.utilities.compactMap({ $0.power.isOn ? $0.panelTab()?.id : nil }) {
                save(PanelView(selection: tab).background(Theme.window), to: out.appendingPathComponent("panel-\(name)-\(tab).png"))
            }
        }
        exit(0)
    }

    /// "--measure": the memory the settings window costs once it has been used. One settings view is laid out
    /// page by page the way a visit would, with no images kept, then let go of the way closing the window does.
    static func measure() -> Never {
        NetworkModel.shared.fill()
        SystemModel.shared.fill()
        MixerModel.shared.fill()
        DisplayModel.shared.fill()
        UninstallerModel.shared.fill()
        malloc_zone_pressure_relief(nil, 0)
        print("idle, before any window: \(footprint()) MB")
        let index = SettingsSearch.makeIndex()
        print("  search index built (\(index.entries.count) entries): \(footprint()) MB")
        _ = Registry.utilities.map(\.name)
        print("  registry touched: \(footprint()) MB")
        var host: NSHostingView<SettingsView>? = NSHostingView(rootView: SettingsView())
        print("  view created: \(footprint()) MB")
        host?.frame = NSRect(x: 0, y: 0, width: Double(ProcessInfo.processInfo.environment["MEASURE_WIDTH"] ?? "") ?? 900, height: 700)
        for tab in [SettingsRouter.general] + Registry.utilities.map(\.id) {
            SettingsRouter.shared.selection = tab
            host?.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            print("  \(tab): \(footprint()) MB")
        }
        print("after visiting every page: \(footprint()) MB")
        host = nil
        SettingsRouter.shared.selection = SettingsRouter.general
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        malloc_zone_pressure_relief(nil, 0)
        print("after closing the window and handing pages back: \(footprint()) MB")
        exit(0)
    }

    /// The memory this process is charged for, in whole megabytes, as Activity Monitor counts it.
    private static func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : -1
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
                save(SettingsView().frame(width: 960, height: 865)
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
