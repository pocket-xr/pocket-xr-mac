# Localization

Pocket XR for Mac follows Apple's localization rules, but the app is built with `swift build` and assembled by
`scripts/make-app.sh`, not by an Xcode project. This document records the arrangement that makes that possible.

## Source, generated files, and the app bundle

- **Source of truth:** `Resources/Localization/Source/*.xcstrings` (String Catalogs).
- **Supported locales:** `Resources/Localization/locales.txt` is the one list used by the build, the checker and the
  documentation.
- **Generated and committed:** `Resources/Localization/Generated/<language>.lproj/` contains the `.strings` and
  `.stringsdict` files that the app reads at runtime.
- **Never edit `Generated/` by hand.** It is produced by `scripts/localize.sh`; `scripts/localize-check.sh` fails when
  it does not match `Source/`.

Why the generated files are committed: `swift build` does not compile String Catalogs, and `xcstringstool` comes with
Xcode, not with the Command Line Tools. `scripts/make-app.sh direct` must keep working on a Mac with only the Command
Line Tools, so the app bundle is assembled from the committed `.lproj` files. Regenerating translations requires Xcode
15 or later; the release notes should record the Xcode version used.

`Bundle.main` is the bundle used by `String(localized:)`, `LocalizedStringResource` and SwiftUI `Text`. Do not add
localized resources to the SwiftPM target: `swift build` would create a separate resource bundle and the manually
assembled `.app` would not find it.

## Supported languages

The target is parity with Pocket XR on Android:

| Android | Apple `.lproj` |
| --- | --- |
| `values` | `en` |
| `values-fr` | `fr` |
| `values-de` | `de` |
| `values-es` | `es` |
| `values-it` | `it` |
| `values-ja` | `ja` |
| `values-ko` | `ko` |
| `values-pt` | `pt-PT` (confirm whether the Android file is European Portuguese) |
| `values-pt-rBR` | `pt-BR` |
| `values-ru` | `ru` |
| `values-zh-rCN` / `values-b+zh+Hans` | `zh-Hans` |
| `values-zh-rTW` / `values-b+zh+Hant` | `zh-Hant` |

`en` is the source language. The English copy uses British spelling. A later `en-US` localization can be added without
changing keys.

The Android translations are a terminology reference, not a source to copy blindly: Mac concepts such as the menu bar,
System Settings, Screen Recording and virtual displays need new, reviewed copy.

None of the target languages is right-to-left. Keep `leading`/`trailing` for UI chrome; the Space's left and right are
physical directions and stay physical.

## Adding or changing a string

Most one-off copy uses its English sentence as the key:

```swift
String(localized: "Screens", comment: "Title of the Screens card in Settings > Space.")
```

Use `L10n` for a stable semantic key when the string is a plural, a dynamic sentence, or copy reused in several
places:

```swift
static let floatingScreens = LocalizedStringResource(
    "controlPanel.screens.floatingCount",
    defaultValue: "\(count) floating screens",
    comment: "Number of floating screens. Vary by plural."
)
```

Then use `Text(L10n.floatingScreens)` in SwiftUI, or `String(localized: L10n.floatingScreens)` in AppKit.

1. Run `scripts/localize-extract.sh` to add the new keys to `Localizable.xcstrings`. Review the diff: extraction covers
   `String(localized:)` and `LocalizedStringResource`, not `Text("literal")` passed through a custom component.
2. Add the translations in `Localizable.xcstrings` (or `InfoPlist.xcstrings` for permission prompts).
3. Run `scripts/localize.sh` to regenerate `Generated/`.
4. Run `scripts/localize-check.sh`.

Keys are stable. Changing the English wording changes the catalog value, not the key, so translations are kept.

### Dynamic strings

- Use one key per sentence. Do not concatenate translated fragments.
- Use interpolation (`\(count)`, `\(name)`) and let the catalog produce the format string.
- For two or more arguments, use positional placeholders (`%1$@`, `%2$lld`) in the translations so they can be
  reordered.
- Use plural variations for counts, never `count == 1 ? ... : ...`. French and Russian have categories that English
  does not; the catalog is the place for them.
- User data (app names, display names, preset names, paths) stays verbatim. Use `Text(verbatim:)` or `%@`.
- Use `Text(L10n...)` or `String(localized:)`; a raw `Text(string)` is verbatim and will not be translated.

### Numbers, dates, and measurements

- Use `FormatStyle`, `DateFormatter`, `NumberFormatter`, `MeasurementFormatter` and `ListFormatter` for user-facing
  values.
- Do not hard-code decimal points, unit spacing or date order.
- Logs, file names, reports and protocol messages use `en_US_POSIX` and stay in English.

## Not localized

- `plog`, `GlassesReport`, `SendLogs`, diagnostics copied into a report.
- Network protocol strings, including `HostPermissions.refusalText`, which is shown by the phone.
- Technical identifiers, USB ids, display ids, file names, UserDefaults keys and notification names.
- App names, glasses model names, screen names from macOS, and user-created names.
- Brand names: Pocket XR, XREAL, VITURE, Moonlight, macOS feature names as they appear in the glasses' own menu.

Add `// Not localized: ...` beside an exception, and update this list when a new category appears.

## Info.plist

`Resources/Info.plist` keeps the English fallback. `InfoPlist.xcstrings` carries the localized values for:

- `CFBundleDisplayName`
- `NSCameraUsageDescription`
- `NSLocalNetworkUsageDescription`
- `NSHumanReadableCopyright`

`CFBundleDevelopmentRegion` is `en`. Do not add `CFBundleLocalizations`; the `.lproj` directories declare the
languages. Use Apple's exact localized names for System Settings panes in the permission text.

macOS caches permission decisions. A changed prompt may not appear again until the app is tested on a fresh macOS user
or the relevant privacy permission is reset.

## Testing

```bash
# Regenerate and validate
scripts/localize.sh
scripts/localize-check.sh

# Run in French
"build/Pocket XR.app/Contents/MacOS/PocketXR" -AppleLanguages '(fr)' -AppleLocale fr_FR

# Text expansion
"build/Pocket XR.app/Contents/MacOS/PocketXR" -NSDoubleLocalizedStrings YES

# Strings that were not localized show in capitals
"build/Pocket XR.app/Contents/MacOS/PocketXR" -NSShowNonLocalizedStrings YES

# RTL, only if an RTL language is added later
"build/Pocket XR.app/Contents/MacOS/PocketXR" -NSForceRightToLeftWritingDirection YES -AppleTextDirection YES
```

Check the Settings window (minimum 760 x 540), the tour (minimum 860 x 580), the control panel, the launcher and the
controller diagram with the longest translation of each language. `--render-ui` produces the tour, settings, control
panel, launcher, controller and hands pictures without glasses; `LauncherRender` must use the requested locale rather
than a fixed `en_GB`.

VoiceOver, tooltips and accessibility values must be checked in at least French, German and Japanese.

## Release

1. `scripts/localize-check.sh`
2. `scripts/core-check.sh` and `swift test`
3. `scripts/make-app.sh universal` or `scripts/make-app.sh direct-universal`
4. `scripts/notarise.sh`
5. Confirm the `.app` contains the expected `Contents/Resources/<language>.lproj` directories.
6. Confirm `codesign --verify --strict` passes.
