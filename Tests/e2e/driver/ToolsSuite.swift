import Cocoa

/// The 0.4.2 pages, opened for real with the other utilities on: Network history and speed test settings, the
/// Displays page, and the Uninstaller. Needs no pointer: controls are found and pressed through Accessibility.
func toolsSuite() {
    func launch(_ tab: String) {
        launchDev(["network.enabled": "-bool true", "displays.enabled": "-bool true", "uninstaller.enabled": "-bool true",
                   "snap.enabled": "-bool true", "dock.enabled": "-bool true", "scroll.enabled": "-bool true"], window: tab)
        wait(1.5)
    }

    test("tools: the Network page has history, filters and the speed test settings") {
        launch("network")
        try expect(control("AXButton", "Export as CSV") != nil, "no Export as CSV button")
        try expect(control("AXButton", "Clear history") != nil, "no Clear history button")
        try expect(control("AXRadioGroup", "Range") != nil, "no Days, Months, Years control")
        try expect(control("AXRadioGroup", "Connections") != nil || control("AXRadioGroup", "Test") != nil, "no speed test settings")
    }

    test("tools: the Displays page shows each screen in its own section") {
        launch("displays")
        try expect(control("AXSlider", "Brightness") != nil || control("AXSlider", "Resolution") != nil, "no sliders on the page")
    }

    test("tools: the Uninstaller list has no back arrow, and the page opens") {
        launch("uninstaller")
        try expect(control("AXButton", "Back to the list of apps") == nil, "a back arrow on the list")
        try expect(control("AXCheckBox", "Enable Uninstaller") != nil || control("AXButton", "Enable Uninstaller") != nil, "not on the Uninstaller page")
    }
}
