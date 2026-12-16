import SwiftUI

/// How much room the settings window has. Read once at its root, so no page measures anything itself.
enum SettingsSize: Equatable {
    /// An icon rail instead of the sidebar.
    case compact
    case regular
    /// Wide enough that the page is held to a readable column.
    case wide

    static let compactBelow: CGFloat = 760
    static let wideFrom: CGFloat = 1100
    static let sidebarWidth: CGFloat = 210
    static let railWidth: CGFloat = 60
    static let columnWidth: CGFloat = 720
    /// Rows put their control under the text when the page is narrower than this.
    static let stackBelow: CGFloat = 470

    static func of(width: CGFloat) -> SettingsSize {
        width < compactBelow ? .compact : width >= wideFrom ? .wide : .regular
    }

    var navigationWidth: CGFloat { self == .compact ? Self.railWidth : Self.sidebarWidth }

    /// The width a page has, given the window's.
    static func pageWidth(window: CGFloat) -> CGFloat {
        let size = of(width: window)
        let room = window - size.navigationWidth - 40
        return size == .wide ? min(room, columnWidth) : room
    }
}

private struct SettingsSizeKey: EnvironmentKey { static let defaultValue = SettingsSize.regular }
private struct StackRowsKey: EnvironmentKey { static let defaultValue = false }
private struct FlashedSettingKey: EnvironmentKey { static let defaultValue: String? = nil }

extension EnvironmentValues {
    var settingsSize: SettingsSize {
        get { self[SettingsSizeKey.self] }
        set { self[SettingsSizeKey.self] = newValue }
    }
    /// True on a narrow page, where a row puts its control under its text.
    var stackRows: Bool {
        get { self[StackRowsKey.self] }
        set { self[StackRowsKey.self] = newValue }
    }
    /// The title of the setting search just opened, which lights up for a moment.
    var flashedSetting: String? {
        get { self[FlashedSettingKey.self] }
        set { self[FlashedSettingKey.self] = newValue }
    }
}

/// Anchor id for a setting, so search can scroll to it.
func settingAnchor(_ title: String) -> String { "setting:" + title }
