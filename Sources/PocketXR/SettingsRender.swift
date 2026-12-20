import AppKit
import PocketXRCore
import SwiftUI

/// Draws every pane of the settings window to a picture file, without showing a window, so the design can be looked
/// over away from the Mac.
@MainActor
enum SettingsRender {
    /// Renders every pane to PNG files in `folder` (settings-space.png, ...) at 2x with sample state. A pane taller
    /// than the window is drawn whole, so nothing is hidden below a scroll. Returns the files written.
    static func renderAll(to folder: URL) -> [URL] {
        _ = try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store: SettingsStore = sampleStore()
        let state: AppState = sampleState()
        let actions = SettingsActionsRef(nil)
        var written = [URL]()
        for pane in SettingsPane.allCases {
            let url: URL = folder.appendingPathComponent("settings-\(pane.rawValue).png")
            if render(pane, store: store, state: state, actions: actions, to: url) {
                written.append(url)
            }
        }
        // In Steady mode some controls change or rest (settings-space-steady.png, ...).
        let steady: AppState = sampleState()
        steady.steady = true
        steady.statusLine = "XREAL Aura · \(String(localized: "Steady mode", comment: "Render sample: Steady mode is on."))"
        for pane in [SettingsPane.space, .picture, .tracking] {
            let url: URL = folder.appendingPathComponent("settings-\(pane.rawValue)-steady.png")
            if render(pane, store: store, state: steady, actions: actions, to: url) {
                written.append(url)
            }
        }
        // Glasses plugged in before their settings link opens: Steady mode rests with a note
        // (settings-glasses-nolink.png).
        let noLink: AppState = sampleState()
        noLink.linkOpen = false
        let url: URL = folder.appendingPathComponent("settings-glasses-nolink.png")
        if render(.glasses, store: store, state: noLink, actions: actions, to: url) {
            written.append(url)
        }
        // Two 32:9 screens: the wide shape's picture (settings-space-wide.png).
        let wideStore = SettingsStore(defaults: nil)
        var wide: SpaceSettings = wideStore.s
        wide.screenRatio = .ratio32x9
        wide.widthDeg = 60
        wide.curve = 1.0
        wideStore.s = wide
        let wideURL: URL = folder.appendingPathComponent("settings-space-wide.png")
        if render(.space, store: wideStore, state: sampleState(), actions: actions, to: wideURL) {
            written.append(wideURL)
        }
        // Night Shift in the glasses on, but the private API not readable (settings-picture-nightshift-unavailable.png).
        let noNightShift: AppState = sampleState()
        noNightShift.nightShiftAvailable = false
        noNightShift.nightShiftActive = false
        noNightShift.nightShiftCCT = 0
        noNightShift.nightShiftNote = String(localized: "Pocket XR cannot read Night Shift on this Mac; the glasses stay as they are.",
                                             comment: "Settings > Picture: Night Shift cannot be read, so the glasses stay neutral.")
        let noNightShiftURL: URL = folder.appendingPathComponent("settings-picture-nightshift-unavailable.png")
        if render(.picture, store: store, state: noNightShift, actions: actions, to: noNightShiftURL) {
            written.append(noNightShiftURL)
        }
        return written
    }

    private static func render(_ pane: SettingsPane, store: SettingsStore, state: AppState, actions: SettingsActionsRef,
                               to url: URL) -> Bool {
        let navigation = SettingsNavigation()
        navigation.pane = pane
        let size: NSSize = SettingsWindowController.defaultSize
        let view = SettingsRootView(store: store, state: state, navigation: navigation, actions: actions)
            .environment(\.settingsStatic, true)
            .environment(\.colorScheme, .dark)
            .frame(width: size.width)
            .frame(minHeight: size.height)
            .fixedSize(horizontal: false, vertical: true)
            .background(Color.lookPage)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image: CGImage = renderer.cgImage else { return false }
        let rep = NSBitmapImageRep(cgImage: image)
        guard let png: Data = rep.representation(using: .png, properties: [:]) else { return false }
        do {
            try png.write(to: url)
            return true
        } catch {
            return false
        }
    }

    /// The settings as they come, with two presets so the Presets card has something to show.
    private static func sampleStore() -> SettingsStore {
        let store = SettingsStore(defaults: nil)
        var s: SpaceSettings = store.s
        s.curve = 1.0
        s.followNightShift = true
        s.presets = [
            SpacePreset(name: "Work", layout: .row, widthDeg: 40, distance: 1.4, curve: 1.0),
            SpacePreset(name: "Film", layout: .theater, widthDeg: 70, distance: 4.0, curve: 0),
        ]
        // The Motion sensor card shows its custom controls, so the design can be looked over.
        s.imuSettingsShown = true
        s.setImuTuning(ImuTuning(axes: .aura, yawSensitivity: 150), for: "3318:0439")
        store.s = s
        return store
    }

    /// An XREAL Aura plugged in and working: tracking on, 3D, 60 frames a second.
    private static func sampleState() -> AppState {
        let state = AppState()
        state.glassesName = "XREAL Aura"
        state.glassesKey = "3318:0439"
        state.glassesFamily = .aura
        state.glassesAxes = .aura
        state.displayText = "3840 x 1080, 60 Hz"
        state.stereo = true
        state.fps = 60
        state.trackingOn = true
        state.imuHz = 1000
        state.biasReady = true
        state.yawDeg = -12
        state.pitchDeg = -4
        state.headYawDeg = -12
        state.headPitchDeg = -4
        state.headRollDeg = 8
        state.linkOpen = true
        state.steadyAvailable = true
        state.screenRecordingAllowed = true
        state.nightShiftAvailable = true
        state.nightShiftActive = true
        state.nightShiftCCT = 2700
        state.virtualScreens = 2
        state.capturing = 2
        state.statusLine = "XREAL Aura · \(String(localized: "head tracking on", comment: "Render sample: head tracking is on.")) · 3D"
        return state
    }
}
