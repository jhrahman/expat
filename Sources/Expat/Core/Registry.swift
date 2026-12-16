/// Every utility, in the order it appears in the sidebar and the menu.
enum Registry {
    static let utilities: [Utility] = [
        HoverFocusUtility(),
        WindowSnapUtility(),
        DockClickUtility(),
        ScrollingUtility(),
        TaskbarUtility(),
        WindowSwitcherUtility(),
        QuitOnCloseUtility(),
        KeysUtility(),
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
