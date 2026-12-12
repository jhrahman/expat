/// Every utility, in the order it appears in the sidebar and the menu.
enum Registry {
    static let utilities: [Utility] = [
        HoverFocusUtility(),
        WindowSnapUtility(),
        DockClickUtility(),
        ScrollingUtility(),
        TaskbarUtility(),
        QuitOnCloseUtility(),
        KeepAwakeUtility(),
        DisplaysUtility(),
        VolumeMixerUtility(),
        NetworkMonitorUtility(),
        SystemMonitorUtility(),
        ColorPickerUtility(),
        CleanerUtility(),
        UninstallerUtility(),
    ]
}
