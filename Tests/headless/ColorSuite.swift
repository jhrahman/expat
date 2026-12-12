import Cocoa

func colorSuite() {
    print("-- Color Picker")
    let settings = ColorSettings(defaults: testDefaults)
    let model = ColorPickerModel(settings: settings)
    // A clipboard of its own: the user's is never touched.
    let board = NSPasteboard(name: NSPasteboard.Name("com.hoverfocus.app.dev.test"))
    model.pasteboard = board
    defer { board.releaseGlobally() }
    let blue = ColorRules.RGB(red: 47 / 255, green: 127 / 255, blue: 238 / 255)
    model.picked(blue)
    check(board.string(forType: .string) == "#2F7FEE" && model.copied == "#2F7FEE", "a picked color is copied")
    settings.format = .hsl
    model.copy(blue)
    check(board.string(forType: .string) == "hsl(215, 85%, 56%)", "in the chosen format")
    model.copy(blue, as: .swiftUI)
    check(board.string(forType: .string) == "Color(red: 0.184, green: 0.498, blue: 0.933)", "or the one asked for")
    for i in 0..<20 { model.picked(.init(red: Double(i) / 20, green: 0, blue: 0)) }
    model.picked(.init(red: 0, green: 0, blue: 0))
    check(settings.history.count == ColorSettings.historyLimit && settings.history.first == "#000000"
          && Set(settings.history).count == settings.history.count, "recent colors are kept, newest first, once each")
    check(ColorSettings(defaults: testDefaults).history == settings.history, "and survive a restart")
}
