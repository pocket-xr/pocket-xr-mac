import Foundation

/// The strings that need a stable semantic key: plural counts, dynamic sentences, or copy reused across files.
/// Most one-off UI copy uses its English sentence as the key directly, e.g.
/// `String(localized: "Screens", comment: "...")`, which keeps the call site readable and lets translators work from
/// the English text.
///
/// The source of truth is `Resources/Localization/Source/Localizable.xcstrings`; `scripts/localize.sh` compiles it
/// into the `.lproj` files that `scripts/make-app.sh` puts in the app bundle. Use `Text(L10n.foo)` in SwiftUI and
/// `String(localized: L10n.foo)` at AppKit boundaries.
enum L10n {
    /// Shorter launcher labels: the round buttons are only 84 points wide.
    static let launcherOtherComputer = LocalizedStringResource(
        "launcher.otherComputer",
        defaultValue: "Other computer",
        comment: "Launcher: opens a PC screen from another computer."
    )

    static let launcherControlPanel = LocalizedStringResource(
        "launcher.controlPanel",
        defaultValue: "Control panel",
        comment: "Launcher: opens the control panel."
    )

    /// Apart from "Space", the Settings page where the screens float: some languages have two words for them.
    static let keySpace = LocalizedStringResource(
        "key.space",
        defaultValue: "Space",
        comment: "The Space key's name in a shortcut."
    )

    static let menuQuit = LocalizedStringResource(
        "menu.quit",
        defaultValue: "Quit and put the glasses back",
        comment: "Menu item that quits Pocket XR and restores the glasses' settings."
    )

    static let menuSettings = LocalizedStringResource(
        "menu.settings",
        defaultValue: "Settings…",
        comment: "Menu item that opens Pocket XR's settings window."
    )

    static let menuTour = LocalizedStringResource(
        "menu.tour",
        defaultValue: "Tour of Pocket XR",
        comment: "Menu item that opens the tour of Pocket XR."
    )

    static let statusPlugInGlasses = LocalizedStringResource(
        "status.plugInGlasses",
        defaultValue: "Plug in your glasses.",
        comment: "Menu bar status when no glasses are plugged in."
    )

    /// The number of floating screens, with the plural forms of each language.
    static func controlPanelFloatingScreens(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "controlPanel.screens.floatingCount",
            defaultValue: "\(count) floating screens",
            comment: "Number of floating screens in the control panel. Vary by plural."
        )
    }
}
