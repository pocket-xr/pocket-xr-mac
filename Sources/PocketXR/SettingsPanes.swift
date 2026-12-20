import AppKit
import PocketXRCore
import SwiftUI

// The six panes. Each control is bound straight to the settings (`store.s`), so a change is live in the glasses and
// kept at once; what is true now comes from the app's state; anything the app has to do goes through its actions.

// MARK: Space

struct SettingsSpacePane: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var state: AppState
    let actions: SettingsActionsRef

    var body: some View {
        SettingsPaneScaffold(.space) {
            SettingsSpacePreview(store: store, state: state).settingsArrive(1)
            screensCard.settingsArrive(2)
            flatCard.settingsArrive(3)
            shapeCard.settingsArrive(4)
            SettingsPresetsCard(store: store).settingsArrive(5)
        }
    }

    private var layoutChoices: [ArrangeLayout] {
        SpaceLayout.choices(count: store.s.screens)
    }

    private var screensCard: some View {
        let count: Int = store.s.screens
        return SettingsCard(String(localized: "Screens", comment: "Settings > Space: title of the Screens card.")) {
            SettingsRow(
                String(localized: "Screens", comment: "Settings > Space: number of floating screens."),
                note: String(localized: "Takes effect when Pocket XR opens again.", comment: "Settings > Space: a change needs a restart.")
            ) {
                SettingsSegmented(
                    selection: $store.s.screens,
                    values: Array(SpaceSettings.screensRange),
                    label: String(localized: "Screens", comment: "Settings > Space: accessibility label for the screen count.")
                ) { n in "\(n)" }
            }
            if state.needsRestart {
                SettingsDivider()
                SettingsRow(String(localized: "Open Pocket XR again to use this change.", comment: "Settings > Space: note above the restart button.")) {
                    SettingsButton(
                        String(localized: "Restart Pocket XR", comment: "Settings > Space: restarts the app to apply a change."),
                        symbol: "arrow.clockwise",
                        kind: .primary
                    ) {
                        actions.target?.restartApp()
                    }
                }
            }
            SettingsDivider()
            SettingsStackedRow(String(localized: "Layout", comment: "Settings > Space: how the screens are arranged.")) {
                SettingsSegmented(
                    selection: $store.s.layout,
                    values: layoutChoices,
                    label: String(localized: "Layout", comment: "Settings > Space: accessibility label for the layout picker.")
                ) { layout in
                    SpaceLayoutText.title(layout, count: count)
                }
                .disabled(store.s.flatView)
                .opacity(store.s.flatView ? 0.4 : 1)
            }
            if state.steady {
                SettingsNote(SettingsPanesText.steadyLayout)
            } else if store.s.flatView {
                SettingsNote(String(localized: "Not used in 2D mode: the screens sit side by side in a row, each at its own width, so they never overlap.", comment: "Settings > Space: layout is not used in 2D mode."))
            }
            SettingsDivider()
            SettingsToggleRow(
                String(localized: "Sharper text", comment: "Settings > Space: sharper text switch."),
                note: String(localized: "Gives each screen twice the pixels (HiDPI). Takes effect when Pocket XR opens again.", comment: "Settings > Space: what Sharper text does."),
                isOn: $store.s.sharperText
            )
            SettingsDivider()
            SettingsRow(
                String(localized: "Text size", comment: "Settings > Space: text size control."),
                note: String(localized: "Larger text on every screen, the screens as wide as before, so the side screens do not move further out. Each screen gets fewer points (at 16:9, 125%: 1536 x 864, 150%: 1280 x 720) and is drawn HiDPI, so it stays sharp. Takes effect when Pocket XR opens again. Readability uses its own size.", comment: "Settings > Space: what Text size does.")
            ) {
                SettingsSegmented(
                    selection: $store.s.textScale,
                    values: SpaceSettings.textScales,
                    label: String(localized: "Text size", comment: "Settings > Space: accessibility label for the text size picker.")
                ) { scale in
                    scale == 100 ? String(localized: "Standard", comment: "Settings > Space: standard text size.") : "\(scale)%"
                }
            }
            SettingsDivider()
            SettingsRow(
                String(localized: "Screen ratio", comment: "Settings > Space: the shape of each floating screen, and its accessibility label."),
                note: screenRatioNote
            ) {
                SettingsSegmented(
                    selection: $store.s.screenRatio,
                    values: ScreenRatio.allCases,
                    label: String(localized: "Screen ratio", comment: "Settings > Space: the shape of each floating screen, and its accessibility label.")
                ) { ratio in
                    ratio.rawValue
                }
            }
            SettingsDivider()
            SettingsToggleRow(
                String(localized: "Readability", comment: "Settings > Space: Readability switch."),
                note: readabilityNote,
                isOn: Binding(get: { store.s.readability }, set: { on in store.s.setReadability(on, fovYDeg: state.glassesFovYDeg) })
            )
            SettingsDivider()
            SettingsToggleRow(
                String(localized: "This Mac's screen in the glasses", comment: "Settings > Space: shows the Mac's own screen in the glasses."),
                note: String(localized: "One more screen, to the left of the others, showing your Mac's own screen as it is, so you can read it in the glasses without moving apps over. Takes effect at once. Not yet tried with glasses.", comment: "Settings > Space: what the Mac's own screen option does."),
                isOn: $store.s.ownScreenInGlasses
            )
        }
    }

    private var readabilityNote: String {
        let width = SettingsFormat.degrees(SpaceSettings.readabilityWidthDeg(fovYDeg: state.glassesFovYDeg))
        let format = String(
            localized: "Larger, clearer text: one screen at 1440 x 810, %@ wide, one pixel for each of your glasses' pixels. Turning it off puts your screens and size back as they were. Takes effect when Pocket XR opens again. Not yet tried with glasses.",
            comment: "Settings > Space: what Readability does; %@ is the angular width."
        )
        return String.localizedStringWithFormat(format, width)
    }

    private var screenRatioNote: String {
        String(
            localized: "The shape of each floating screen: 16:9 (1920 x 1080), 16:10 (1920 x 1200), 24:9 (2880 x 1080) or 32:9 (3840 x 1080). A wider ratio shows more desktop at the same Size, with smaller text; raise Text size or Size to read it. Sharper text doubles the pixels. Takes effect when Pocket XR opens again. Readability keeps its own 16:9 shape.",
            comment: "Settings > Space: what Screen ratio does."
        )
    }

    /// 2D mode: one picture for both eyes, each screen its own resolution, a rectangle placed by the head, and no
    /// 3D, curve, glow or edge fade. Its screen size (the 2D scale) is in Size and shape, with the other sizes.
    private var flatCard: some View {
        SettingsCard(String(localized: "2D mode", comment: "Settings > Space: 2D mode card title.")) {
            SettingsToggleRow(
                String(localized: "2D mode", comment: "Settings > Space: 2D mode switch."),
                note: String(localized: "Draws each screen as a flat 2D picture at its own pixels. Body Anchor, Smooth Follow and Head scroll work as in the Space. No 3D, curve, glow or edge fade. The screens keep the format and resolution they already have.", comment: "Settings > Space: what 2D mode does."),
                isOn: $store.s.flatView,
                enabled: !state.steady
            )
            if state.steady {
                SettingsNote(String(localized: "Not in Steady mode: leave Steady mode first, then 2D mode can draw its own picture.", comment: "Settings > Space: 2D mode waits for Steady mode to end."))
            }
        }
    }

    private var shapeCard: some View {
        SettingsCard(String(localized: "Size and shape", comment: "Settings > Space: size and shape card title.")) {
            if state.steady {
                steadyShape
            } else if store.s.flatView {
                flatShape
            } else {
                shape
            }
            SettingsDivider()
            SettingsRow(
                String(localized: "Recentre", comment: "Settings > Space: recentre row and button."),
                note: String(localized: "Puts the middle of the screen you are looking at in the centre of the view, in yaw and pitch, with the screen level.", comment: "Settings > Space: what Recentre does.")
            ) {
                SettingsButton(String(localized: "Recentre", comment: "Settings > Space: recentre button."), symbol: "scope", kind: .primary) {
                    actions.target?.recentre()
                }
            }
        }
    }

    /// In Steady mode the glasses hold one flat picture and the screens sit in a row on it: its own size and gap, as
    /// on the control panel. (0.5.11 showed the sizes for normal tracking here in Steady mode too, and they did
    /// nothing there: a developer with an XREAL 1S, "the display size only works on the main control panel".)
    @ViewBuilder private var steadyShape: some View {
        SettingsNote(SettingsPanesText.steadyShape)
        SettingsDivider()
        SettingsSliderRow(
            String(localized: "Size", comment: "Settings > Space: size slider in Steady mode."),
            value: $store.s.steadyZoom,
            range: SpaceSettings.steadyZoomRange,
            step: 0.05,
            valueText: "\(Int((store.s.steadyZoom * 100).rounded())) %"
        )
        SettingsDivider()
        SettingsSliderRow(
            String(localized: "Screen gap", comment: "Settings > Space: gap between screens in Steady mode."),
            value: $store.s.steadyGapDeg,
            range: SpaceSettings.steadyGapRange,
            step: 0.1,
            valueText: String(format: "%.1f°", store.s.steadyGapDeg)
        )
    }

    /// 2D mode: the screen's size is its own resolution times the 2D scale, not an angular width or a distance.
    @ViewBuilder private var flatShape: some View {
        SettingsNote(String(localized: "2D mode uses the screen's own resolution times the 2D scale. Size, Distance and Curve are not used while it is on.", comment: "Settings > Space: what is used and not used in 2D mode."))
        SettingsDivider()
        SettingsSliderRow(
            String(localized: "2D scale", comment: "Settings > Space: size of a screen in 2D mode."),
            value: $store.s.flatScale,
            range: SpaceSettings.flatScaleRange,
            step: 0.05,
            valueText: String(format: "×%.2f", store.s.flatScale),
            enabled: !state.steady
        )
        SettingsNote(String(localized: "×1.00 is the screen's own logical resolution: a 1920 x 1080 screen fills 1920 x 1080 of the glasses one to one. HiDPI is resampled to this size, so ×1.00 keeps its full height with the 2x buffer; ×2.00 uses the 2x buffer at its own size. Below 1.00 the screen is smaller; above it the screen is larger than the glasses, and turning the head shows its edges. Text size still changes the screen's logical size: at 125%, use ×1.25 to fill as before.", comment: "Settings > Space: what the 2D scale means."))
        SettingsDivider()
        SettingsRow(
            String(localized: "Screen", comment: "Settings > Space: the screen's size in 2D mode."),
            note: String(localized: "The screen's format and resolution come from the Screens card above.", comment: "Settings > Space: where a 2D screen's size comes from.")
        ) {
            Text("\(store.s.screenSize.width) × \(store.s.screenSize.height)")
                .font(Font.system(size: 14, weight: .regular).monospacedDigit())
                .foregroundColor(Color.lookInk2)
        }
    }

    @ViewBuilder private var shape: some View {
        SettingsSliderRow(
            String(localized: "Size", comment: "Settings > Space: angular width of the screens."),
            value: $store.s.widthDeg,
            range: SpaceSettings.widthRange,
            step: 1,
            valueText: SettingsFormat.degrees(store.s.widthDeg)
        )
        SettingsDivider()
        SettingsSliderRow(
            String(localized: "Distance", comment: "Settings > Space: distance of the screens."),
            value: $store.s.distance,
            range: SpaceSettings.distanceRange,
            step: 0.1,
            valueText: SettingsFormat.metres(store.s.distance)
        )
        SettingsDivider()
        SettingsSliderRow(
            String(localized: "Curve", comment: "Settings > Space: curve of the screens."),
            value: $store.s.curve,
            range: SpaceSettings.curveRange,
            step: 0.05,
            valueText: SettingsFormat.curve(store.s.curve)
        )
    }
}

/// What the panes say about controls that Steady mode sets aside.
enum SettingsPanesText {
    static var steadyLayout: String {
        String(localized: "Not used in Steady mode: the screens sit in a row on the glasses' flat picture.", comment: "Settings > Space: layout is not used in Steady mode.")
    }

    static var steadyShape: String {
        String(localized: "Steady mode is on: the glasses show your screens in a row on one flat picture. Size and Screen gap here change that row. Distance, Curve and Layout come back when Steady mode is off.", comment: "Settings > Space: explanation while Steady mode is on.")
    }

    static var steady3D: String {
        String(localized: "Not in Steady mode: the glasses hold one flat picture there, so 3D comes back when Steady mode is off.", comment: "Settings > Picture: 3D is not used in Steady mode.")
    }

    static var steadyPointer: String {
        String(localized: "Not in Steady mode.", comment: "Settings: a control is not used in Steady mode.")
    }

    static var steadyEyes: String {
        String(localized: "Not in Steady mode: both eyes see the same flat picture there, so eye distance comes back when Steady mode is off.", comment: "Settings > Picture: eye distance is not used in Steady mode.")
    }

    static var windowDepth: String {
        String(localized: "Each window on a screen sits a little behind the one in front of it, and the desktop behind them all, so they stand apart as things at different distances do. Only in 3D. Pocket XR reads where your windows are and their order, nothing in them. Not yet tried with glasses.", comment: "Settings > Picture: what Depth between windows does.")
    }

    static var edgeFade: String {
        String(localized: "A fade to black at the edges of what you see, so screens do not end at a hard line.", comment: "Settings > Picture: what edge fade does.")
    }

    static var edgeFadeSteady: String {
        String(localized: "A fade to black at the edges of what you see, so screens do not end at a hard line. Not in Steady mode, where the glasses hold one flat picture.", comment: "Settings > Picture: what edge fade does, in Steady mode.")
    }

    static var steadyNoLink: String {
        String(localized: "The glasses' settings link is not open yet, so Steady mode cannot be turned on or off. It opens a few seconds after the glasses are plugged in.", comment: "Settings > Glasses: Steady mode waits for the settings link.")
    }
}

/// The saved arrangements: use one, rename it, delete it, or save the Space as it is now.
struct SettingsPresetsCard: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        SettingsCard(String(localized: "Saved arrangements", comment: "Settings > Space: saved arrangements card title.")) {
            if store.s.presets.isEmpty {
                SettingsNote(String(localized: "None saved yet. Save the Space as it is now and come back to it with one click, here or from the control panel.", comment: "Settings > Space: no saved arrangements yet."))
                SettingsDivider()
            }
            ForEach(store.s.presets) { preset in
                SettingsPresetRow(
                    preset: preset,
                    detail: detail(preset),
                    isCurrent: matches(preset),
                    onApply: { apply(preset) },
                    onRename: { name in rename(preset.id, to: name) },
                    onDelete: { delete(preset.id) }
                )
                SettingsDivider()
            }
            SettingsRow(
                String(localized: "Save this arrangement", comment: "Settings > Space: saves the current arrangement."),
                note: currentDetail
            ) {
                SettingsButton(String(localized: "Save", comment: "Settings > Space: save button."), symbol: "plus") { saveCurrent() }
            }
        }
    }

    private var currentDetail: String {
        let s: SpaceSettings = store.s
        return describe(layout: s.layout, widthDeg: s.widthDeg, distance: s.distance, curve: s.curve)
    }

    private func detail(_ p: SpacePreset) -> String {
        describe(layout: p.layout, widthDeg: p.widthDeg, distance: p.distance, curve: p.curve)
    }

    private func describe(layout: ArrangeLayout, widthDeg: Double, distance: Double, curve: Double) -> String {
        let name: String = SpaceLayoutText.title(layout, count: store.s.screens)
        let size: String = SettingsFormat.degrees(widthDeg)
        let far: String = SettingsFormat.metres(distance)
        let bend: String
        if curve <= 0.0001 {
            bend = String(localized: "flat", comment: "Settings > Space: an arrangement with no curve.")
        } else {
            let format = String(localized: "curve %@", comment: "Settings > Space: the curve amount.")
            bend = String.localizedStringWithFormat(format, SettingsFormat.curve(curve))
        }
        return "\(name) · \(size) · \(far) · \(bend)"
    }

    private func matches(_ p: SpacePreset) -> Bool { store.s.matches(p) }

    private func apply(_ p: SpacePreset) {
        var s: SpaceSettings = store.s
        s.apply(p)
        store.s = s
    }
    private func rename(_ id: UUID, to name: String) {
        let trimmed: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var s: SpaceSettings = store.s
        guard let i = s.presets.firstIndex(where: { $0.id == id }) else { return }
        s.presets[i].name = trimmed
        store.s = s
    }

    private func delete(_ id: UUID) {
        var s: SpaceSettings = store.s
        s.presets.removeAll { $0.id == id }
        store.s = s
    }

    private func saveCurrent() {
        var s: SpaceSettings = store.s
        s.saveArrangement()
        store.s = s
    }
}

struct SettingsPresetRow: View {
    let preset: SpacePreset
    let detail: String
    let isCurrent: Bool
    let onApply: () -> Void
    let onRename: (String) -> Void
    let onDelete: () -> Void
    @State private var editing: Bool = false
    @State private var draft: String = ""
    @FocusState private var nameFocused: Bool

    init(preset: SpacePreset, detail: String, isCurrent: Bool, onApply: @escaping () -> Void,
         onRename: @escaping (String) -> Void, onDelete: @escaping () -> Void) {
        self.preset = preset
        self.detail = detail
        self.isCurrent = isCurrent
        self.onApply = onApply
        self.onRename = onRename
        self.onDelete = onDelete
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            if editing {
                nameField
                SettingsButton(String(localized: "Done", comment: "Settings > Space: finishes renaming an arrangement."), kind: .primary) { finish() }
            } else {
                SettingsRowText(title: preset.name, note: detail)
                Spacer(minLength: 12)
                if isCurrent { SettingsChip(String(localized: "In use", comment: "Settings > Space: the current arrangement."), lit: true) }
                SettingsButton(String(localized: "Use", comment: "Settings > Space: applies a saved arrangement."), enabled: !isCurrent) { onApply() }
                SettingsIconButton(
                    symbol: "pencil",
                    label: String.localizedStringWithFormat(String(localized: "Rename %@", comment: "Settings > Space: accessibility label for renaming an arrangement."), preset.name)
                ) { begin() }
                SettingsIconButton(
                    symbol: "trash",
                    label: String.localizedStringWithFormat(String(localized: "Delete %@", comment: "Settings > Space: accessibility label for deleting an arrangement."), preset.name)
                ) { onDelete() }
            }
        }
        .padding(.horizontal, SettingsMetrics.inset)
        .padding(.vertical, 8)
        .frame(minHeight: SettingsMetrics.row)
    }

    private var nameField: some View {
        TextField(String(localized: "Name", comment: "Settings > Space: arrangement name field."), text: $draft)
            .textFieldStyle(.plain)
            .font(Font.lookLine)
            .foregroundColor(Color.lookInk)
            .padding(.horizontal, 10)
            .frame(height: SettingsMetrics.button)
            .background(
                RoundedRectangle(cornerRadius: SettingsMetrics.controlRadius, style: .continuous)
                    .fill(Color.lookPad)
            )
            .overlay(
                RoundedRectangle(cornerRadius: SettingsMetrics.controlRadius, style: .continuous)
                    .strokeBorder(Color.lookAccent, lineWidth: 1.5)
            )
            .focused($nameFocused)
            .onSubmit { finish() }
            .accessibilityLabel(Text(String(localized: "Arrangement name", comment: "Settings > Space: accessibility label for the arrangement name field.")))
    }

    private func begin() {
        draft = preset.name
        editing = true
        DispatchQueue.main.async { nameFocused = true }
    }

    private func finish() {
        onRename(draft)
        editing = false
    }
}

// MARK: Picture

struct SettingsPicturePane: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var state: AppState

    var body: some View {
        SettingsPaneScaffold(.picture) {
            depthCard.settingsArrive(1)
            lightCard.settingsArrive(2)
        }
    }

    private var depthNote: String {
        if store.s.flatView {
            return String(localized: "2D mode draws one picture for both eyes.", comment: "Settings > Picture: 2D mode uses one picture.")
        }
        if state.glassesName == nil {
            return String(localized: "Each eye gets its own picture, so the screens sit at a depth.", comment: "Settings > Picture: 3D explanation with no glasses.")
        }
        return state.stereo
            ? String(localized: "The glasses are in 3D now.", comment: "Settings > Picture: the glasses are in 3D.")
            : String(localized: "The glasses are in 2D now.", comment: "Settings > Picture: the glasses are in 2D.")
    }

    private var depthCard: some View {
        SettingsCard(String(localized: "3D", comment: "Settings > Picture: 3D card title.")) {
            SettingsRow(
                String(localized: "3D side by side", comment: "Settings > Picture: 3D side by side switch."),
                note: depthNote
            ) {
                HStack(alignment: .center, spacing: 10) {
                    if state.glassesName != nil {
                        SettingsChip(state.stereo ? "3D" : "2D", lit: state.stereo)
                    }
                    SettingsToggle(
                        isOn: $store.s.want3D,
                        label: String(localized: "3D side by side", comment: "Settings > Picture: 3D switch accessibility label."),
                        enabled: !state.steady && !store.s.flatView
                    )
                }
            }
            if state.steady {
                SettingsNote(SettingsPanesText.steady3D)
            }
            if store.s.flatView {
                SettingsNote(String(localized: "Not in 2D mode: one flat picture for both eyes. 3D comes back when 2D mode is off.", comment: "Settings > Picture: 3D is not used in 2D mode."))
            }
            if let note = state.stereoNote {
                SettingsNote(note, warn: true)
            }
            SettingsDivider()
            SettingsSliderRow(
                String(localized: "Eye distance", comment: "Settings > Picture: distance between the eyes."),
                value: $store.s.ipdMm,
                range: SpaceSettings.ipdRange,
                step: 0.5,
                valueText: SettingsFormat.millimetres(store.s.ipdMm),
                enabled: !state.steady && !store.s.flatView
            )
            if state.steady {
                SettingsNote(SettingsPanesText.steadyEyes)
            } else if store.s.flatView {
                SettingsNote(String(localized: "Not in 2D mode: both eyes see the same flat picture.", comment: "Settings > Picture: eye distance is not used in 2D mode."))
            }
            SettingsDivider()
            SettingsRow(
                String(localized: "Depth between windows", comment: "Settings > Picture: depth between windows switch."),
                note: store.s.flatView
                    ? String(localized: "Not in 2D mode: the picture is flat, with no depth between windows.", comment: "Settings > Picture: depth between windows is not used in 2D mode.")
                    : SettingsPanesText.windowDepth
            ) {
                SettingsToggle(
                    isOn: $store.s.windowDepth,
                    label: String(localized: "Depth between windows", comment: "Settings > Picture: depth between windows accessibility label."),
                    enabled: !state.steady && !store.s.flatView
                )
            }
            if store.s.windowDepth && !store.s.flatView {
                SettingsDivider()
                SettingsSliderRow(
                    String(localized: "How much depth", comment: "Settings > Picture: strength of the depth between windows."),
                    value: $store.s.windowDepthAmount,
                    range: WindowDepth.amountRange,
                    step: 0.05,
                    valueText: SettingsFormat.percent(store.s.windowDepthAmount),
                    enabled: !state.steady
                )
            }
        }
    }

    private var lightCard: some View {
        SettingsCard(String(localized: "Light", comment: "Settings > Picture: light card title.")) {
            SettingsSliderRow(
                String(localized: "Brightness", comment: "Settings > Picture: brightness slider."),
                value: $store.s.brightness,
                range: SpaceSettings.brightnessRange,
                step: 0.01,
                valueText: SettingsFormat.percent(store.s.brightness)
            )
            SettingsDivider()
            SettingsSliderRow(
                String(localized: "Window glow", comment: "Settings > Picture: glow around the focused screen."),
                value: $store.s.glow,
                range: 0.0...1.0,
                step: 0.05,
                valueText: SettingsFormat.glow(store.s.glow),
                enabled: !store.s.flatView
            )
            SettingsDivider()
            SettingsRow(
                String(localized: "Glow colour", comment: "Settings > Picture: colour of the focused screen's outline."),
                note: String(localized: "The outline of the screen you are looking at.", comment: "Settings > Picture: what the glow colour does.")
            ) {
                SettingsGlowSwatches(selection: $store.s.glowColor)
            }
            .disabled(store.s.flatView)
            .opacity(store.s.flatView ? 0.4 : 1)
            SettingsDivider()
            SettingsRow(
                String(localized: "Edge fade", comment: "Settings > Picture: fade at the edges of the view."),
                note: store.s.flatView
                    ? String(localized: "Not in 2D mode: the picture ends where its own pixels end, with no fade.", comment: "Settings > Picture: edge fade is not used in 2D mode.")
                    : (state.steady ? SettingsPanesText.edgeFadeSteady : SettingsPanesText.edgeFade)
            ) {
                SettingsSegmented(
                    selection: $store.s.edgeFade,
                    values: EdgeFade.allCases,
                    label: String(localized: "Edge fade", comment: "Settings > Picture: edge fade accessibility label.")
                ) { fade in
                    fade.localizedTitle
                }
                .disabled(state.steady || store.s.flatView)
                .opacity((state.steady || store.s.flatView) ? 0.4 : 1)
            }
            if store.s.flatView {
                SettingsNote(String(localized: "Not in 2D mode: no glow or edge fade. Brightness still applies.", comment: "Settings > Picture: 2D mode has no glow or edge fade."))
            }
        }
    }
}

struct SettingsGlowSwatches: View {
    @Binding var selection: GlowColor

    var body: some View {
        HStack(spacing: 2) {
            ForEach(GlowColor.allCases, id: \.rawValue) { glow in
                SettingsSwatch(
                    color: glow.color.color,
                    name: glow.localizedTitle,
                    selected: glow == selection,
                    action: { selection = glow }
                )
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(String(localized: "Glow colour", comment: "Settings > Picture: glow colour accessibility label.")))
    }
}

// MARK: Head tracking

struct SettingsTrackingPane: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var state: AppState

    var body: some View {
        SettingsPaneScaffold(.tracking) {
            mainCard.settingsArrive(1)
            SettingsTrackingLive(state: state).settingsArrive(2)
            // Tall card after the live readings: keep its ideal height so its rows do not compress.
            SettingsMotionSensorCard(store: store, state: state).fixedSize(horizontal: false, vertical: true).settingsArrive(3)
            advancedCard.settingsArrive(4)
        }
    }

    private var mainCard: some View {
        SettingsCard {
            SettingsToggleRow(
                String(localized: "Head tracking", comment: "Settings > Head tracking: enables head tracking."),
                note: String(localized: "The screens hold their place as you turn your head.", comment: "Settings > Head tracking: what head tracking does."),
                isOn: $store.s.headTracking
            )
            SettingsDivider()
            SettingsRow(
                String(localized: "Tracking mode", comment: "Settings > Head tracking: how the screens follow the head."),
                note: store.s.trackingMode.localizedDetail
            ) {
                SettingsSegmented(
                    selection: $store.s.trackingMode,
                    values: TrackingMode.allCases,
                    label: String(localized: "Tracking mode", comment: "Settings > Head tracking: tracking mode accessibility label.")
                ) { mode in
                    mode.localizedTitle
                }
            }
            if store.s.trackingMode == .smoothFollow {
                SettingsDivider()
                SettingsSliderRow(
                    String(localized: "Smooth Follow speed", comment: "Settings > Head tracking: how fast Smooth Follow brings the screens back in front."),
                    value: $store.s.followSpeed,
                    range: SpaceSettings.followSpeedRange,
                    step: 1,
                    valueText: "\(Int(store.s.followSpeed.rounded()))%",
                    enabled: store.s.headTracking && !state.steady
                )
                SettingsNote(String(localized: "How fast Smooth Follow brings the screens back in front. 100% is the usual speed; below is slower.", comment: "Settings > Head tracking: what the Smooth Follow speed does."))
            }
            SettingsDivider()
            SettingsToggleRow(
                String(localized: "Head scroll", comment: "Settings > Head tracking: head scroll switch."),
                note: String(localized: "Turn your head a little past the screen in front and the row slides that way. Works in Smooth Follow and in Steady mode, not in Body Anchor, where the screens already stay put.", comment: "Settings > Head tracking: what head scroll does."),
                isOn: $store.s.headScroll
            )
            SettingsDivider()
            SettingsToggleRow(
                String(localized: "Pointer follows head", comment: "Settings > Head tracking: pointer follows head switch."),
                note: String(localized: "The pointer jumps to the screen you look at when it is on another screen.", comment: "Settings > Head tracking: what pointer follows head does.")
                    + (state.steady ? " " + SettingsPanesText.steadyPointer : ""),
                isOn: $store.s.pointerFollowsHead,
                enabled: !state.steady
            )
            SettingsDivider()
            SettingsToggleRow(
                String(localized: "Quick pointer", comment: "Settings > Head tracking: quick pointer switch."),
                note: String(localized: "Pocket XR draws the pointer itself, so it moves as soon as your mouse does instead of a frame or more late. Not yet tried with glasses.", comment: "Settings > Head tracking: what quick pointer does."),
                isOn: $store.s.quickPointer
            )
            SettingsDivider()
            SettingsToggleRow(
                String(localized: "Taps on the glasses", comment: "Settings > Head tracking: taps on the glasses switch."),
                note: String(localized: "Tap the glasses' frame twice to recentre. Three taps switch the view only when the switch below is on: Steady mode on or off where your glasses have it, else Body Anchor and Smooth Follow in turn. Up to about 2 taps a second. Needs head tracking. Tap sensitivity: higher for softer taps, lower if it acts when you did not tap. Not yet tried on a Mac with glasses: the log says what each jolt was, so send logs if it misses.", comment: "Settings > Head tracking: what taps on the glasses do."),
                isOn: $store.s.glassesTaps
            )
            SettingsDivider()
            SettingsToggleRow(
                String(localized: "Three taps switch view", comment: "Settings > Head tracking: three taps switch view switch."),
                note: String(localized: "Off: three taps do nothing; use the menu or shortcut. On: three taps switch Steady mode where the glasses have it, else Body Anchor and Smooth Follow.", comment: "Settings > Head tracking: what three taps switch view does."),
                isOn: $store.s.glassesTapsSwitchView,
                enabled: store.s.glassesTaps
            )
            SettingsSliderRow(
                String(localized: "Tap sensitivity", comment: "Settings > Head tracking: tap sensitivity slider."),
                value: $store.s.tapSensitivity,
                range: GlassesTaps.sensitivityRange,
                step: 5,
                valueText: "\(Int(store.s.tapSensitivity.rounded()))%"
            )
        }
    }

    private var advancedCard: some View {
        SettingsCard(String(localized: "Advanced", comment: "Settings > Head tracking: advanced card title.")) {
            SettingsToggleRow(
                String(localized: "Draw smoothing", comment: "Settings > Head tracking: draw smoothing switch."),
                note: String(localized: "Evens out the head's movement from one frame to the next.", comment: "Settings > Head tracking: what draw smoothing does."),
                isOn: $store.s.drawSmoothing
            )
            SettingsDivider()
            SettingsToggleRow(
                String(localized: "Still lock", comment: "Settings > Head tracking: still lock switch."),
                note: String(localized: "Holds the screens exactly still while your head is still.", comment: "Settings > Head tracking: what still lock does."),
                isOn: $store.s.stillLock
            )
            SettingsDivider()
            SettingsSliderRow(
                String(localized: "Glasses display delay", comment: "Settings > Head tracking: display delay of the glasses."),
                value: $store.s.displayDelayMs,
                range: SpaceSettings.delayRange,
                step: 1,
                valueText: SettingsFormat.milliseconds(store.s.displayDelayMs)
            )
            SettingsNote(String(localized: "How far ahead Pocket XR works out where your head will be, to make up for the time the glasses take to show a frame.", comment: "Settings > Head tracking: what the display delay means."))
        }
    }
}

/// What the head tracking is doing now.
struct SettingsTrackingLive: View {
    @ObservedObject var state: AppState

    private var biasText: String {
        if !state.trackingOn { return String(localized: "Waiting", comment: "Settings > Head tracking: waiting for head tracking.") }
        return state.biasReady
            ? String(localized: "Learnt", comment: "Settings > Head tracking: the glasses' drift has been learnt.")
            : String(localized: "Learning", comment: "Settings > Head tracking: learning the glasses' drift.")
    }

    var body: some View {
        SettingsCard(String(localized: "Live movement visualisation", comment: "Settings > Head tracking: the live movement card.")) {
            HStack(alignment: .center, spacing: 20) {
                SettingsHeadGauge(headingDeg: state.headingDeg, pitchDeg: state.headPitchDeg, rollDeg: state.headRollDeg, live: state.trackingOn)
                readings
                Spacer(minLength: 0)
            }
            .padding(SettingsMetrics.inset)
            if !state.trackingOn {
                SettingsDivider()
                SettingsNote(String(localized: "No head tracking reports are arriving.", comment: "Settings > Head tracking: no reports."))
            } else if !state.biasReady {
                SettingsDivider()
                SettingsNote(String(localized: "Keep your head still for two seconds so Pocket XR can learn the glasses' drift.", comment: "Settings > Head tracking: asks the user to keep still."))
            }
        }
    }

    private var readings: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 20) {
                SettingsReading(title: String(localized: "Yaw", comment: "Settings > Head tracking: yaw reading."), value: SettingsFormat.signedDegrees(state.headingDeg))
                SettingsReading(title: String(localized: "Pitch", comment: "Settings > Head tracking: pitch reading."), value: SettingsFormat.signedDegrees(state.headPitchDeg))
                SettingsReading(title: String(localized: "Roll", comment: "Settings > Head tracking: roll reading."), value: SettingsFormat.signedDegrees(state.headRollDeg))
            }
            HStack(alignment: .top, spacing: 20) {
                SettingsReading(title: String(localized: "Drift", comment: "Settings > Head tracking: drift reading."), value: biasText)
                SettingsReading(title: String(localized: "Reports a second", comment: "Settings > Head tracking: IMU reports a second."), value: "\(state.imuHz)")
                SettingsReading(title: String(localized: "Frames a second", comment: "Settings > Head tracking: frames a second."), value: "\(Int(state.fps.rounded()))")
            }
        }
    }
}

// MARK: Glasses

struct SettingsGlassesPane: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var state: AppState
    let actions: SettingsActionsRef

    var body: some View {
        SettingsPaneScaffold(.glasses) {
            connectedCard.settingsArrive(1)
            steadyCard.settingsArrive(2)
            recordingCard.settingsArrive(3)
            experimentalCard.settingsArrive(4)
            SettingsSupportCard().settingsArrive(5)
            toolsCard.settingsArrive(6)
        }
    }

    private var connectedNote: String {
        if state.glassesName == nil { return String(localized: L10n.statusPlugInGlasses) }
        if state.busy { return String(localized: "Changing the glasses' settings…", comment: "Settings > Glasses: the settings are being changed.") }
        return state.displayText ?? String(localized: "Waiting for the glasses' display.", comment: "Settings > Glasses: waiting for the display.")
    }

    private var connectedCard: some View {
        SettingsCard(String(localized: "Connected", comment: "Settings > Glasses: connected card title.")) {
            SettingsRow(
                state.glassesName ?? String(localized: "No glasses", comment: "Settings > Glasses: no glasses are plugged in."),
                note: connectedNote
            ) {
                HStack(alignment: .center, spacing: 6) {
                    if state.glassesName != nil {
                        SettingsChip(
                            state.linkOpen
                                ? String(localized: "Settings link open", comment: "Settings > Glasses: the settings link is open.")
                                : String(localized: "No settings link", comment: "Settings > Glasses: the settings link is not open."),
                            lit: state.linkOpen
                        )
                        SettingsChip(
                            state.trackingOn
                                ? String(localized: "Head tracking on", comment: "Settings > Glasses: head tracking is on.")
                                : String(localized: "No head tracking", comment: "Settings > Glasses: head tracking is off."),
                            lit: state.trackingOn
                        )
                    }
                }
            }
        }
    }

    private var steadyBinding: Binding<Bool> {
        let ref: SettingsActionsRef = actions
        let current: AppState = state
        // Controls only ever call these on the main thread.
        return Binding<Bool>(
            get: {
                MainActor.assumeIsolated { current.steady }
            },
            set: { on in
                MainActor.assumeIsolated {
                    if let target = ref.target { target.setSteady(on) }
                }
            }
        )
    }

    private var steadyCard: some View {
        SettingsCard(String(localized: "Steady mode", comment: "Settings > Glasses: Steady mode card title.")) {
            SettingsToggleRow(
                String(localized: "Steady mode", comment: "Settings > Glasses: Steady mode switch."),
                note: String(localized: "For reading and working: the glasses hold the picture completely still themselves. Works with the Aura; the One series is not tried on a Mac yet.", comment: "Settings > Glasses: what Steady mode does."),
                isOn: steadyBinding,
                // As the control panel and the menu: with no settings link the change cannot be sent, and the switch
                // would only spring back.
                enabled: state.steadyAvailable && state.linkOpen
            )
            if state.steadyAvailable && !state.linkOpen {
                SettingsNote(SettingsPanesText.steadyNoLink, warn: true)
            }
            if !state.steadyAvailable {
                SettingsNote(
                    state.glassesName == nil
                        ? String(localized: "Steady mode needs glasses that can hold the picture themselves. None are plugged in.", comment: "Settings > Glasses: Steady mode with no glasses.")
                        : String(localized: "These glasses cannot do Steady mode.", comment: "Settings > Glasses: Steady mode is unavailable."),
                    warn: state.glassesName != nil
                )
            }
            SettingsDivider()
            SettingsToggleRow(
                String(localized: "Steady mode in 6DoF", comment: "Settings > Glasses: Steady mode in 6DoF switch."),
                note: String(localized: "Uses the glasses' Spatial Anchor where they have it, so the picture also stays put when you lean or move.", comment: "Settings > Glasses: what Steady mode in 6DoF does."),
                isOn: $store.s.steadySixDof
            )
        }
    }

    private var recordingNote: String {
        state.screenRecordingAllowed
            ? String(localized: "Allowed. Pocket XR can show your screens in the glasses.", comment: "Settings > Glasses: Screen Recording is allowed.")
            : String(localized: "Not allowed yet. Pocket XR needs it to show your screens in the glasses.", comment: "Settings > Glasses: Screen Recording is not allowed yet.")
    }

    private var recordingCard: some View {
        SettingsCard(String(localized: "Permission", comment: "Settings > Glasses: permission card title.")) {
            SettingsRow(
                String(localized: "Screen Recording", comment: "Settings > Glasses: macOS Screen Recording permission."),
                note: recordingNote
            ) {
                HStack(alignment: .center, spacing: 8) {
                    if state.screenRecordingAllowed {
                        SettingsChip(String(localized: "Allowed", comment: "Settings > Glasses: a permission is allowed."), lit: true)
                    } else {
                        SettingsButton(String(localized: "Allow", comment: "Settings > Glasses: asks for a permission."), kind: .primary) { actions.target?.requestScreenRecording() }
                    }
                    SettingsButton(String(localized: "Open System Settings", comment: "Settings > Glasses: opens the relevant System Settings pane.")) { actions.target?.openScreenRecordingSettings() }
                }
            }
        }
    }

    private var experimentalCard: some View {
        SettingsCard(String(localized: "Experimental", comment: "Settings > Glasses: experimental card title.")) {
            SettingsToggleRow(
                String(localized: "Head tracking for XREAL Air and VITURE (USB HID)", comment: "Settings > Glasses: experimental USB HID head tracking switch."),
                note: String(localized: "The VITURE Pro 2 needs this switch too. Other Air and VITURE models are untested on a Mac. macOS may ask you to allow Input Monitoring.", comment: "Settings > Glasses: warning for experimental head tracking, including the VITURE Pro 2."),
                isOn: $store.s.hidTracking
            )
        }
    }

    private var toolsCard: some View {
        SettingsCard(String(localized: "Tools", comment: "Settings > Glasses: tools card title.")) {
            SettingsRow(
                String(localized: "Glasses report", comment: "Settings > Glasses: Glasses report tool."),
                note: String(localized: "Saves what Pocket XR knows about your glasses to a file, to send when something is wrong.", comment: "Settings > Glasses: what the Glasses report is for.")
            ) {
                SettingsButton(String(localized: "Save a Glasses report", comment: "Settings > Glasses: saves the Glasses report."), symbol: "doc.text") { actions.target?.saveGlassesReport() }
            }
            SettingsDivider()
            SettingsRow(
                String(localized: "Displays", comment: "Settings > Glasses: macOS Displays settings."),
                note: String(localized: "Where macOS places your virtual screens.", comment: "Settings > Glasses: what the Displays settings show.")
            ) {
                SettingsButton(String(localized: "Open Displays settings", comment: "Settings > Glasses: opens Displays settings."), symbol: "display") { actions.target?.openDisplaySettings() }
            }
        }
    }
}

/// Motion sensor tuning for the glasses plugged in: a custom axis map and the gyro sensitivity. Kept per model, so
/// another pair keeps its own.
struct SettingsMotionSensorCard: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var state: AppState

    var body: some View {
        if let key = state.glassesKey {
            card(key: key)
        } else {
            SettingsCard(String(localized: "Motion sensor", comment: "Settings > Head tracking: motion sensor card title.")) {
                SettingsNote(String(localized: "Plug in your glasses to set their motion sensor.", comment: "Settings > Head tracking: motion sensor needs glasses."))
            }
        }
    }

    private func card(key: String) -> some View {
        SettingsCard(String(localized: "Motion sensor", comment: "Settings > Head tracking: motion sensor card title.")) {
            SettingsRow(
                String(localized: "Settings for", comment: "Settings > Head tracking: which model the motion sensor settings are for."),
                note: String(localized: "Kept for this model (\(key)). Other glasses keep their own.", comment: "Settings > Head tracking: motion sensor settings are kept per model.")
            ) {
                SettingsChip(state.glassesName ?? String(localized: "Glasses", comment: "Settings > Head tracking: fallback name for the glasses."), lit: true)
            }
            SettingsDivider()
            SettingsToggleRow(
                String(localized: "Show sensor settings", comment: "Settings > Head tracking: shows the axes and sensitivity."),
                note: String(localized: "Turn off to hide the axes and sensitivity; the values are kept.", comment: "Settings > Head tracking: what hiding the sensor settings does."),
                isOn: $store.s.imuSettingsShown
            )
            if store.s.imuSettingsShown {
                SettingsDivider()
                SettingsToggleRow(
                    String(localized: "Use this model's axes", comment: "Settings > Head tracking: use the model's automatic axes."),
                    note: String(localized: "On: \(axesLabel(state.glassesAxes)). Off: choose which sensor axis each app axis reads.", comment: "Settings > Head tracking: what the axes switch does."),
                    isOn: automatic
                )
                if tuning.wrappedValue.axes != nil {
                    SettingsDivider()
                    axisRow(.x)
                    SettingsDivider()
                    axisRow(.y)
                    SettingsDivider()
                    axisRow(.z)
                    SettingsNote(String(localized: "Choosing an axis another row uses swaps the two, so every app axis keeps its own sensor axis.", comment: "Settings > Head tracking: choosing an axis swaps with the row that had it."))
                    SettingsNote(String(localized: "A single sign change would mirror the map: the gyro and gravity would disagree. Pocket XR flips one more sign with it, so the map stays a real rotation.", comment: "Settings > Head tracking: a sign change flips a second one to keep a rotation."))
                }
                SettingsDivider()
                SettingsSliderRow(
                    String(localized: "Yaw sensitivity", comment: "Settings > Head tracking: sensitivity for yaw."),
                    value: tuning.yawSensitivity,
                    range: ImuTuning.yawSensitivityRange,
                    step: 5,
                    valueText: percent(tuning.wrappedValue.yawSensitivity)
                )
                SettingsNote(String(localized: "Yaw sensitivity changes how far the view turns for a left or right head turn. Pitch and roll stay at 100% so gravity keeps the view upright. Changing the axes restarts head tracking, so the view may recentre.", comment: "Settings > Head tracking: what yaw sensitivity does."))
                SettingsDivider()
                SettingsRow(
                    String(localized: "Default sensitivity", comment: "Settings > Head tracking: default sensitivity row."),
                    note: String(localized: "Back to 100% for yaw sensitivity.", comment: "Settings > Head tracking: what resetting the sensitivity does.")
                ) {
                    SettingsButton(String(localized: "Reset to default sensitivity", comment: "Settings > Head tracking: resets the sensitivity.")) {
                        var t = tuning.wrappedValue
                        t.yawSensitivity = 100
                        tuning.wrappedValue = t
                    }
                }
            }
            if state.steady {
                SettingsNote(String(localized: "Steady mode uses the glasses' own tracking; these settings do not change it.", comment: "Settings > Head tracking: motion sensor settings do not apply in Steady mode."))
            }
        }
    }

    private func axisRow(_ app: ImuAxisMap.AppAxis) -> some View {
        let title = axisTitle(app)
        return SettingsStackedRow(title) {
            SettingsSegmented(selection: source(app), values: ImuAxisMap.Source.all, label: title) { source in
                source.label
            }
        }
    }

    private func axisTitle(_ app: ImuAxisMap.AppAxis) -> String {
        switch app {
        case .x: return String(localized: "Right axis (X)", comment: "Settings > Head tracking: the app's right axis, X.")
        case .y: return String(localized: "Up axis (Y)", comment: "Settings > Head tracking: the app's up axis, Y.")
        case .z: return String(localized: "Back axis (Z)", comment: "Settings > Head tracking: the app's back axis, Z.")
        }
    }

    private func axesLabel(_ axes: ImuAxisMap) -> String {
        if axes == .aura { return String(localized: "x right, y up, z back", comment: "Settings > Head tracking: the Aura's sensor axes.") }
        if axes == .one { return String(localized: "x right, y down, z front", comment: "Settings > Head tracking: the One family's sensor axes.") }
        if axes == .viturePro2 { return String(localized: "x left, y back, z up", comment: "Settings > Head tracking: the VITURE Pro 2's sensor axes.") }
        return axes.label
    }

    private var tuning: Binding<ImuTuning> {
        let key = state.glassesKey ?? ""
        return Binding(
            get: { store.s.imuTuning(for: key) },
            set: { store.s.setImuTuning($0, for: key) }
        )
    }

    private var automatic: Binding<Bool> {
        Binding(
            get: { tuning.wrappedValue.axes == nil },
            set: { automatic in
                var t = tuning.wrappedValue
                t.axes = automatic ? nil : (t.axes ?? state.glassesAxes)
                tuning.wrappedValue = t
            }
        )
    }

    private func source(_ app: ImuAxisMap.AppAxis) -> Binding<ImuAxisMap.Source> {
        Binding(
            get: { (tuning.wrappedValue.axes ?? state.glassesAxes)[app] },
            set: { source in
                var axes = tuning.wrappedValue.axes ?? state.glassesAxes
                axes.set(source, for: app)
                var t = tuning.wrappedValue
                t.axes = axes
                tuning.wrappedValue = t
            }
        )
    }

    private func percent(_ v: Double) -> String { "\(Int(v.rounded()))%" }
}

/// Which glasses do what on a Mac, said exactly: only the Aura has been run on one.
struct SettingsSupportCard: View {
    var body: some View {
        SettingsCard(String(localized: "Which glasses work", comment: "Settings > Glasses: support table card title.")) {
            SettingsRow(
                "XREAL Aura",
                note: String(localized: "Works on a Mac: 3D and head tracking.", comment: "Settings > Glasses: what works with the Aura.")
            ) {
                SettingsChip(String(localized: "Works", comment: "Settings > Glasses: a feature works."), lit: true)
            }
            SettingsDivider()
            SettingsRow(
                "XREAL One, One Pro, One Pro+, 1S",
                note: String(localized: "The same head tracking as the Aura. The 1S reported working on an M4 Pro Mac; the others not tried on a Mac yet.", comment: "Settings > Glasses: what is known about the One series.")
            ) {
                SettingsChip(String(localized: "Not tried yet", comment: "Settings > Glasses: not tested on a Mac yet."))
            }
            SettingsDivider()
            SettingsRow(
                "VITURE Pro 2 XR",
                note: String(localized: "Works on a Mac: 3D, and head tracking with the USB HID switch above.", comment: "Settings > Glasses: what works with the VITURE Pro 2.")
            ) {
                SettingsChip(String(localized: "Works", comment: "Settings > Glasses: a feature works."), lit: true)
            }
            SettingsDivider()
            SettingsRow(
                String(localized: "XREAL Air family and other VITURE models", comment: "Settings > Glasses: Air family and other VITURE support row."),
                note: String(localized: "Head tracking with the experimental switch above. Untested on a Mac.", comment: "Settings > Glasses: what is known about the Air family and other VITURE models.")
            ) {
                SettingsChip(String(localized: "Experimental", comment: "Settings > Glasses: experimental support."))
            }
            SettingsDivider()
            SettingsRow(
                String(localized: "Other glasses", comment: "Settings > Glasses: other glasses support row."),
                note: String(localized: "Screens shown without head tracking.", comment: "Settings > Glasses: what works with other glasses.")
            ) {
                SettingsChip(String(localized: "Screens only", comment: "Settings > Glasses: screens without head tracking."))
            }
        }
    }
}

// MARK: Shortcuts

struct SettingsShortcutsPane: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var state: AppState
    let actions: SettingsActionsRef
    /// The shortcut whose new keys are being waited for.
    @State private var recording: String? = nil
    /// What was said about a shortcut's last change (it was refused, and why), by id.
    @State private var said: [String: String] = [:]
    @State private var monitor: Any? = nil

    var body: some View {
        SettingsPaneScaffold(.shortcuts) {
            switchCard.settingsArrive(1)
            listCard.settingsArrive(2)
        }
        .onDisappear { stopRecording() }
    }

    private var switchCard: some View {
        SettingsCard {
            SettingsToggleRow(
                String(localized: "Keyboard shortcuts", comment: "Settings > Shortcuts: keyboard shortcuts switch."),
                note: String(localized: "They work in any app while Pocket XR is open.", comment: "Settings > Shortcuts: what keyboard shortcuts do."),
                isOn: $store.s.shortcuts
            )
            SettingsToggleRow(
                String(localized: "Move and resize with the pointer", comment: "Settings > Shortcuts: pointer grab switch."),
                note: String(localized: "Hold Control and Option: moving the pointer carries the screens with it, scrolling makes them larger or smaller.", comment: "Settings > Shortcuts: what pointer grab does."),
                isOn: $store.s.grabKeys
            )
            SettingsToggleRow(
                String(localized: "Open the control panel when Pocket XR starts", comment: "Settings > Shortcuts: open the control panel at start."),
                note: String(localized: "It is always in the menu bar, under the glasses icon.", comment: "Settings > Shortcuts: where the control panel lives."),
                isOn: $store.s.panelAtStart
            )
        }
    }

    private var listCard: some View {
        // Read so the list is drawn again when a shortcut's keys change.
        let version: Int = state.shortcutsVersion
        let all: [Shortcut] = Shortcut.all
        let anyChosen: Bool = ShortcutChoices.anyChosen
        return SettingsCard(String(localized: "Shortcuts", comment: "Settings > Shortcuts: card title.")) {
            ForEach(all) { shortcut in
                shortcutRow(shortcut)
                if shortcut.id != all.last?.id || anyChosen { SettingsDivider() }
            }
            if anyChosen {
                SettingsRow(String(localized: "Changed keys", comment: "Settings > Shortcuts: a shortcut's keys have changed.")) {
                    SettingsButton(String(localized: "Use the usual keys for all", comment: "Settings > Shortcuts: resets every shortcut."), symbol: "arrow.uturn.backward") {
                        said = [:]
                        actions.target?.resetShortcut(nil)
                    }
                }
            }
        }
        .id(version)
        .opacity(store.s.shortcuts ? 1 : 0.45)
        .animation(Animation.lookEnter(), value: store.s.shortcuts)
    }

    private func shortcutRow(_ shortcut: Shortcut) -> some View {
        let listening: Bool = recording == shortcut.id
        var note: String? = nil
        var warn: Bool = false
        if listening {
            note = said[shortcut.id] ?? String(localized: "With Control, Option or Command. Esc cancels.", comment: "Settings > Shortcuts: waits for keys with a modifier.")
            warn = said[shortcut.id] != nil
        } else if let text = said[shortcut.id] {
            note = text
            warn = true
        } else if state.shortcutsTaken.contains(shortcut.id) {
            note = String(localized: "macOS would not give Pocket XR these keys, so this one does not work.", comment: "Settings > Shortcuts: another app holds the keys.")
            warn = true
        }
        return SettingsShortcutRowLayout(title: shortcut.title, note: note, warn: warn) {
            HStack(spacing: 8) {
                if listening {
                    Text(String(localized: "Press the new keys…", comment: "Settings > Shortcuts: waiting for the new keys."))
                        .font(Font.lookLine)
                        .foregroundColor(Color.lookHeld)
                } else {
                    SettingsKeys(keys: shortcut.keys)
                }
                SettingsButton(
                    listening
                        ? String(localized: "Cancel", comment: "Settings > Shortcuts: cancel changing a shortcut.")
                        : String(localized: "Change", comment: "Settings > Shortcuts: change a shortcut's keys.")
                ) {
                    if listening { stopRecording() } else { startRecording(shortcut.id) }
                }
                if shortcut.changed && !listening {
                    SettingsIconButton(
                        symbol: "arrow.uturn.backward",
                        label: String.localizedStringWithFormat(
                            String(localized: "Use %@ again", comment: "Settings > Shortcuts: resets one shortcut to its usual keys."),
                            shortcut.usualKeys
                        )
                    ) {
                        said[shortcut.id] = nil
                        actions.target?.resetShortcut(shortcut.id)
                    }
                }
            }
        }
    }

    /// Waits for the next keys pressed in this window. Pocket XR lets go of its own shortcuts meanwhile, so they can
    /// be pressed here too (macOS would hand them to Pocket XR's shortcuts first).
    private func startRecording(_ id: String) {
        stopRecording()
        said[id] = nil
        recording = id
        actions.target?.pauseShortcuts(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            take(event, for: id)
        }
    }

    private func stopRecording() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        if recording != nil {
            recording = nil
            actions.target?.pauseShortcuts(false)
        }
    }

    /// One key press while waiting: Esc cancels, a key with Control, Option or Command is taken. Returns nil, so the
    /// press goes no further.
    private func take(_ event: NSEvent, for id: String) -> NSEvent? {
        if event.keyCode == 53 {
            stopRecording()
            return nil
        }
        let flags: NSEvent.ModifierFlags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        var mods: UInt32 = 0
        if flags.contains(.control) { mods |= Shortcut.control }
        if flags.contains(.option) { mods |= Shortcut.option }
        if flags.contains(.shift) { mods |= Shortcut.shift }
        if flags.contains(.command) { mods |= Shortcut.command }
        let label: String = ShortcutKeyName.symbols(mods) + ShortcutKeyName.name(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers)
        guard mods & (Shortcut.control | Shortcut.option | Shortcut.command) != 0 else {
            said[id] = String.localizedStringWithFormat(
                String(localized: "%@ on its own would stop that key typing. Add Control, Option or Command. Esc cancels.", comment: "Settings > Shortcuts: a key without a modifier would stop typing."),
                label
            )
            return nil
        }
        stopRecording()
        if let why = actions.target?.changeShortcut(id: id, keyCode: UInt32(event.keyCode), modifiers: mods, label: label) {
            said[id] = why
        }
        return nil
    }
}

/// A settings row whose note can be a warning (amber), with its control on the right. The same sizes as SettingsRow.
struct SettingsShortcutRowLayout<Trailing: View>: View {
    let title: String
    let note: String?
    let warn: Bool
    let trailing: Trailing

    init(title: String, note: String?, warn: Bool, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.note = note
        self.warn = warn
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Font.lookLine)
                    .foregroundColor(Color.lookInk)
                    .fixedSize(horizontal: false, vertical: true)
                if let note {
                    Text(note)
                        .font(Font.lookNote)
                        .foregroundColor(warn ? Color.lookWarn : Color.lookInk2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, SettingsMetrics.inset)
        .padding(.vertical, note == nil ? 6 : 10)
        .frame(minHeight: SettingsMetrics.row)
    }
}

// MARK: Help

struct SettingsHelpPane: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var state: AppState
    let actions: SettingsActionsRef
    @State private var confirmingReset: Bool = false

    var body: some View {
        SettingsPaneScaffold(.help) {
            helpCard.settingsArrive(1)
            fileCard.settingsArrive(2)
            appCard.settingsArrive(3)
        }
    }

    private var helpCard: some View {
        SettingsCard {
            SettingsRow(
                String(localized: "Tour of Pocket XR", comment: "Settings > Help: opens the tour."),
                note: String(localized: "Two minutes: setup, your screens, Recentre, 3D and Steady mode", comment: "Settings > Help: what the tour covers.")
            ) {
                SettingsButton(String(localized: "Open the tour", comment: "Settings > Help: opens the tour."), symbol: "play.fill", kind: .primary) { actions.target?.openTour() }
            }
            SettingsDivider()
            SettingsRow(
                String(localized: "Send logs to Mike", comment: "Settings > Help: sends the log to the developer."),
                note: String(localized: "Makes a zip of the log, with emails, Wi-Fi names and other addresses taken out, and opens an email.", comment: "Settings > Help: what Send logs does.")
            ) {
                SettingsButton(String(localized: "Send logs to Mike", comment: "Settings > Help: sends the log."), symbol: "paperplane") { actions.target?.sendLogs() }
            }
        }
    }

    private var fileCard: some View {
        SettingsCard(String(localized: "Your settings", comment: "Settings > Help: settings file card title.")) {
            SettingsRow(String(localized: "Save settings to a file", comment: "Settings > Help: saves settings to a file.")) {
                SettingsButton(String(localized: "Save…", comment: "Settings > Help: save settings."), symbol: "square.and.arrow.down") { actions.target?.exportSettings() }
            }
            SettingsDivider()
            SettingsRow(String(localized: "Restore settings from a file", comment: "Settings > Help: restores settings from a file.")) {
                SettingsButton(String(localized: "Restore…", comment: "Settings > Help: restore settings."), symbol: "square.and.arrow.up") { actions.target?.importSettings() }
            }
            SettingsDivider()
            resetRow
        }
    }

    private var resetRow: some View {
        SettingsRow(
            String(localized: "Reset to defaults", comment: "Settings > Help: resets every setting."),
            note: confirmingReset ? String(localized: "Every setting goes back to how it came, saved arrangements included. This cannot be undone.", comment: "Settings > Help: warning before resetting.") : nil
        ) {
            HStack(alignment: .center, spacing: 8) {
                if confirmingReset {
                    SettingsButton(String(localized: "Cancel", comment: "Settings > Help: cancels the reset.")) { setConfirming(false) }
                    SettingsButton(String(localized: "Reset everything", comment: "Settings > Help: confirms the reset."), kind: .danger) {
                        store.reset()
                        setConfirming(false)
                    }
                } else {
                    SettingsButton(String(localized: "Reset…", comment: "Settings > Help: starts the reset."), kind: .danger) { setConfirming(true) }
                }
            }
        }
    }

    private func setConfirming(_ on: Bool) {
        withAnimation(Animation.lookEnter(Look.quick)) { confirmingReset = on }
    }

    private var appCard: some View {
        SettingsCard("Pocket XR") {
            SettingsToggleRow(
                String(localized: "Open at login", comment: "Settings > Help: opens Pocket XR at login."),
                note: String(localized: "Pocket XR waits in the menu bar for your glasses.", comment: "Settings > Help: what Open at login means."),
                isOn: $store.s.launchAtLogin
            )
            SettingsDivider()
            SettingsToggleRow(
                String(localized: "Stay awake on the power adapter", comment: "Settings > Help: keeps the Mac awake on its adapter."),
                note: String(localized: "So your phone can reach this Mac from anywhere, over Tailscale or the like, without waking it. While plugged in, this Mac does not sleep when left idle; its screen still can. Uses some power. Closing a MacBook's lid still sleeps it, unless a display is connected. On battery it sleeps as usual.", comment: "Settings > Help: what Stay awake on the power adapter does."),
                isOn: $store.s.stayAwakeOnAdapter
            )
            SettingsDivider()
            SettingsRow(
                String(localized: "Screens for your phone", comment: "Settings > Help: number of screens offered to the phone."),
                note: String(localized: "How many of this Mac's screens Pocket XR on your phone can show at once. Changes at once; a screen your phone is showing stays until it closes it.", comment: "Settings > Help: what Screens for your phone means.")
            ) {
                SettingsSegmented(
                    selection: $store.s.phoneScreens,
                    values: Array(HostOffer.range),
                    label: String(localized: "Screens for your phone", comment: "Settings > Help: accessibility label for the phone screens picker.")
                ) { n in "\(n)" }
            }
            SettingsDivider()
            SettingsToggleRow(
                String(localized: "Screen 1 is this Mac's own screen", comment: "Settings > Help: the phone's first screen shows this Mac's own screen."),
                note: String(localized: "Your phone's first PC screen shows this Mac's main screen, the one with the menu bar, instead of an extra screen. With Pocket XR 1.6.51 on your phone, each PC screen can choose this itself (Screen, Its own), and PC screens 2 and on then show your other monitors. Takes effect the next time your phone opens the screen.", comment: "Settings > Help: what Screen 1 is this Mac's own screen does."),
                isOn: $store.s.phoneOwnScreen
            )
            SettingsDivider()
            SettingsRow(
                String(localized: "Version", comment: "Settings > Help: app version."),
                note: String(localized: "Free and open source, GPL-3.0.", comment: "Settings > Help: licence line.")
            ) {
                Text(state.version)
                    .font(Font.system(size: 14, weight: .regular).monospacedDigit())
                    .foregroundColor(Color.lookInk2)
                    .textSelection(.enabled)
            }
            SettingsDivider()
            SettingsRow(
                String(localized: "Quit", comment: "Settings > Help: quits Pocket XR."),
                note: String(localized: "Gives the glasses back the settings Pocket XR changed, then closes.", comment: "Settings > Help: what quitting does.")
            ) {
                SettingsButton(String(localized: L10n.menuQuit), symbol: "power") { actions.target?.quit() }
            }
        }
    }
}
