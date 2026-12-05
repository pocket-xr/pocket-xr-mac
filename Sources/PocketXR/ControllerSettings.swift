import AppKit
import PocketXRCore
import SwiftUI

// The settings for a game controller and for Pocket mode: two cards in the settings window's style.

extension ControllerMode {
    var title: String {
        switch self {
        case .off: return String(localized: "Off", comment: "Settings > Controls: the controller is off for Pocket XR.")
        case .held: return String(localized: "While holding the left stick in", comment: "Settings > Controls: the controller is used while the left stick is held in.")
        case .always: return String(localized: "Always", comment: "Settings > Controls: the controller always changes the screens.")
        }
    }

    var detail: String {
        switch self {
        case .off: return String(localized: "The controller is left to your games.", comment: "Settings > Controls: what Off means.")
        case .held: return String(localized: "Press the left stick in and keep it in to use the controls below. Let go, and the controller is your game's again.", comment: "Settings > Controls: what While holding the left stick in means.")
        case .always: return String(localized: "The controls below work all the time. For when you are not playing a game.", comment: "Settings > Controls: what Always means.")
        }
    }
}

/// The settings for controllers and Pocket mode, as cards for the settings window's Input pane.
struct ControllerSettingsSection: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var state: AppState
    let actions: SettingsActionsRef

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            controllerCard
            pocketCard
        }
    }

    // MARK: game controller

    private var controllerCard: some View {
        let mode: ControllerMode = store.s.controllerMode
        return SettingsCard(String(localized: "Game controller", comment: "Settings > Controls: game controller card title.")) {
            connectedRow
            SettingsDivider()
            ControllerCaption(String(localized: "Use it to move and resize your screens", comment: "Settings > Controls: caption above the controller modes."))
            VStack(alignment: .leading, spacing: 0) {
                ForEach(ControllerMode.allCases, id: \.rawValue) { choice in
                    ControllerChoiceRow(
                        title: choice.title,
                        note: choice.detail,
                        selected: choice == mode,
                        action: { pick(choice) }
                    )
                }
            }
            .padding(.bottom, 6)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(String(localized: "When the controller changes your screens", comment: "Settings > Controls: accessibility label for the controller mode choices.")))
            SettingsDivider()
            ControllerCaption(String(localized: "What each control does", comment: "Settings > Controls: caption above the controller diagram."))
            ControllerDiagram(mode: mode)
                .padding(.horizontal, SettingsMetrics.inset)
                .padding(.top, 2)
                .padding(.bottom, 12)
            SettingsDivider()
            SettingsNote(String(localized: "Not tried with a controller on a Mac yet. It moves, resizes and recentres your screens; it does not click for you.", comment: "Settings > Controls: what the controller does not do."))
        }
    }

    private var connectedNote: String {
        guard state.controllerName != nil else {
            return String(localized: "Connect a DualSense, Xbox or Switch Pro controller, or a pair of Joy-Cons, with Bluetooth or a cable.", comment: "Settings > Controls: no controller connected.")
        }
        switch store.s.controllerMode {
        case .off: return String(localized: "Left to your games.", comment: "Settings > Controls: the controller is left to games.")
        case .held: return String(localized: "Hold the left stick in to use it on your screens.", comment: "Settings > Controls: how to use the controller on the screens.")
        case .always: return String(localized: "Changes your screens all the time.", comment: "Settings > Controls: the controller always changes the screens.")
        }
    }

    private var connectedRow: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "gamecontroller.fill")
                .font(Font.system(size: 15, weight: .regular))
                .foregroundColor(state.controllerName == nil ? Color.lookInk3 : Color.lookHeld)
                .frame(width: 24, alignment: .center)
                .accessibilityHidden(true)
            SettingsRowText(
                title: state.controllerName ?? String(localized: "No controller connected", comment: "Settings > Controls: no controller is connected."),
                note: connectedNote
            )
            Spacer(minLength: 12)
            if state.controllerName != nil {
                SettingsChip(String(localized: "Connected", comment: "Settings > Controls: a controller is connected."), lit: true)
            }
        }
        .padding(.horizontal, SettingsMetrics.inset)
        .padding(.vertical, 10)
        .frame(minHeight: SettingsMetrics.row)
    }

    private func pick(_ choice: ControllerMode) {
        guard store.s.controllerMode != choice else { return }
        withAnimation(Animation.lookEnter(0.22)) { store.s.controllerMode = choice }
    }

    // MARK: Pocket mode

    private var pocketBinding: Binding<Bool> {
        let ref: SettingsActionsRef = actions
        let current: AppState = state
        // Controls only ever call these on the main thread.
        return Binding<Bool>(
            get: {
                MainActor.assumeIsolated { current.pocketMode }
            },
            set: { on in
                MainActor.assumeIsolated {
                    if let target = ref.target { target.setPocketMode(on) }
                }
            }
        )
    }

    private var pocketShortcut: Shortcut? {
        Shortcut.all.first { $0.id == "pocket" }
    }

    private var pocketCard: some View {
        let ready: Bool = state.virtualScreens > 0
        return SettingsCard(String(localized: "Pocket mode", comment: "Settings > Controls: Pocket mode card title.")) {
            SettingsToggleRow(
                String(localized: "Pocket mode", comment: "Settings > Controls: Pocket mode switch."),
                note: String(localized: "Your Mac's own screen goes black and the pointer stays on your floating screens. Everything lives in the glasses: for a train or a plane, and so the pointer never strays onto a screen you are not looking at.", comment: "Settings > Controls: what Pocket mode does."),
                isOn: pocketBinding,
                enabled: ready || state.pocketMode
            )
            if !ready {
                SettingsNote(String(localized: "Plug in your glasses first", comment: "Settings > Controls: Pocket mode needs glasses."), warn: true)
            }
            if let shortcut = pocketShortcut {
                SettingsDivider()
                SettingsRow(
                    String(localized: "Turn it on and off from the keyboard", comment: "Settings > Controls: Pocket mode keyboard shortcut."),
                    note: store.s.shortcuts ? nil : String(localized: "Keyboard shortcuts are switched off, under Shortcuts.", comment: "Settings > Controls: keyboard shortcuts are disabled.")
                ) {
                    SettingsKeys(keys: shortcut.keys)
                        .opacity(store.s.shortcuts ? 1 : 0.45)
                }
            }
            SettingsDivider()
            SettingsRow(
                String(localized: "Leave without the keyboard", comment: "Settings > Controls: leaving Pocket mode without the keyboard."),
                note: String(localized: "Hold the trackpad button and move back onto your Mac's screen, then keep holding for a second.", comment: "Settings > Controls: how to leave Pocket mode without the keyboard.")
            ) {
                PocketHoldGlyph()
            }
            SettingsDivider()
            SettingsNote(String(localized: "It ends by itself when the glasses are unplugged. The screen is covered in black, not switched off, so the backlight of an LCD stays on. Not tried with glasses on a Mac yet.", comment: "Settings > Controls: how Pocket mode ends."))
        }
    }
}

/// A small heading inside a card, above a group of rows.
struct ControllerCaption: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(Font.lookLine)
            .foregroundColor(Color.lookInk)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, SettingsMetrics.inset)
            .padding(.top, 12)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One of a few choices, each with a line saying what it means; the chosen one wears the accent.
struct ControllerChoiceRow: View {
    let title: String
    let note: String
    let selected: Bool
    let action: () -> Void
    @State private var hover: Bool = false
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) { face }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .focused($focused)
            .onHover { hover = $0 }
            .accessibilityLabel(Text(title))
            .accessibilityHint(Text(note))
            .accessibilityValue(Text(selected ? "Selected" : ""))
    }

    private var mark: some View {
        ZStack {
            Circle()
                .strokeBorder(selected ? Color.lookAccent : Color.lookRimFocus, lineWidth: 1.5)
            Circle()
                .fill(Color.lookAccent)
                .frame(width: 8, height: 8)
                .opacity(selected ? 1 : 0)
        }
        .frame(width: 18, height: 18)
        .frame(width: 24, alignment: .center)
    }

    private var face: some View {
        HStack(alignment: .top, spacing: 12) {
            mark
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Font.system(size: 14, weight: selected ? .medium : .regular))
                    .foregroundColor(Color.lookInk)
                    .fixedSize(horizontal: false, vertical: true)
                Text(note)
                    .font(Font.lookNote)
                    .foregroundColor(Color.lookInk2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, SettingsMetrics.inset - 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: SettingsMetrics.controlRadius, style: .continuous)
                .fill(Color.lookGlassHover)
                .opacity(hover && !selected ? 0.6 : 0)
        )
        .overlay(
            RoundedRectangle(cornerRadius: SettingsMetrics.controlRadius, style: .continuous)
                .strokeBorder(Color.lookAccent, lineWidth: 2)
                .opacity(focused ? 1 : 0)
        )
        .padding(.horizontal, 8)
        .contentShape(Rectangle())
        .animation(Animation.lookEnter(Look.quick), value: hover)
    }
}

/// The black screen's lock in its ring, small, part filled: what holding to leave looks like.
struct PocketHoldGlyph: View {
    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.14), lineWidth: 1.5)
            Circle()
                .trim(from: 0, to: 0.62)
                .stroke(Color.lookHeld, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                .rotationEffect(Angle(degrees: -90))
            Image(systemName: "lock.fill")
                .font(Font.system(size: 10, weight: .regular))
                .foregroundColor(Color.lookInk2)
        }
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
    }
}
