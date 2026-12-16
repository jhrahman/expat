import Foundation

/// What the generated search index cannot know: the other words people use for a page, and the rows whose
/// titles are worked out at run time. Page ids are the utilities' ids.
enum SearchExtras {
    static let keywords: [String: String] = [
        "general": "startup login dock icon menu bar appearance dark mode light theme permissions accessibility updates export import backup transfer",
        "hover": "focus follows mouse hover raise autoraise",
        "snap": "tile maximize half quarter corner edge shortcut win arrow green button full screen dual display monitor",
        "dock": "minimize click dock icon",
        "scroll": "mouse wheel smooth natural direction reverse inertia glide",
        "taskbar": "windows bar task bar panel",
        "quitOnClose": "close last window quit",
        "keepAwake": "caffeine sleep lid clamshell prevent awake",
        "displays": "monitor brightness hidpi resolution dimming ddc dither night",
        "mixer": "volume per app audio boost sound",
        "network": "speed test traffic bandwidth usage data download upload",
        "system": "cpu memory temperature battery fan gpu monitor activity",
        "colorPicker": "eyedropper hex rgb screen color",
        "cleaner": "cache logs junk clean disk space",
        "uninstaller": "remove app delete leftovers",
        "switcher": "alt tab window switcher app switcher cmd tab",
        "keys": "keyboard finder cut paste quit guard command q accidental f2 rename",
    ]

    /// More words for single settings, keyed "page|title".
    static let rowKeywords: [String: String] = [
        "general|Appearance": "dark mode light mode theme night",
        "general|Launch at Login": "startup boot autostart",
        "general|Show Dock icon": "hide dock icon",
        "snap|Show preview overlay": "outline highlight",
        "switcher|Show window previews": "thumbnails screenshot screen recording permission images",
        "general|Check for updates automatically": "new version upgrade download release",
        "general|Skip this version": "ignore notice popup update",
    ]

    /// Rows that exist on a page but are not written out as a string there.
    static let rows: [SearchEntry] = [
        SearchEntry(page: "general", title: "General", detail: "Startup, visibility and permissions"),
        SearchEntry(page: "system", title: "Metrics", detail: "Choose what the menu bar item shows"),
        SearchEntry(page: "cleaner", title: "Categories", detail: "Caches, logs and other clutter to clear"),
    ]
}
