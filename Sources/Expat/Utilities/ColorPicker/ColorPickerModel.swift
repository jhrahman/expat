import Cocoa

/// Picks a color with the system's magnifier, which needs no screen recording permission, and copies it.
final class ColorPickerModel: ObservableObject {
    static let shared = ColorPickerModel()

    /// What was last put on the clipboard.
    @Published private(set) var copied: String?

    private let settings: ColorSettings
    private var sampler: NSColorSampler?
    /// The clipboard; tests use one of their own.
    var pasteboard = NSPasteboard.general

    init(settings: ColorSettings = .shared) {
        self.settings = settings
    }

    func pick() {
        guard sampler == nil else { return }
        // The panel would be in the way of the color.
        SettingsRouter.shared.closePanel()
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { [weak self] color in
            DispatchQueue.main.async {
                self?.sampler = nil
                guard let self, let rgb = color?.usingColorSpace(.sRGB) else { return }
                self.picked(.init(red: Double(rgb.redComponent), green: Double(rgb.greenComponent), blue: Double(rgb.blueComponent)))
                // Back where it was, showing what was copied.
                SettingsRouter.shared.showPanel("controls", nil)
            }
        }
    }

    func picked(_ color: ColorRules.RGB) {
        settings.remember(color)
        copy(color)
    }

    func copy(_ color: ColorRules.RGB, as format: ColorRules.Format? = nil) {
        let text = ColorRules.text(color, format ?? settings.format, uppercase: settings.uppercase)
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        copied = text
    }
}
