import AppKit
import PocketXRCore
import SwiftUI

// Pocket XR's main window: a sidebar with the six panes and a live status block, and the chosen pane on the right.
// Always dark, whatever the Mac's appearance is.

/// The panes of the settings window.
enum SettingsPane: String, CaseIterable {
    case space, picture, tracking, glasses, hands, controls, shortcuts, help

    var title: String {
        switch self {
        case .space: return String(localized: "Space", comment: "Settings sidebar: where the screens float.")
        case .picture: return String(localized: "Picture", comment: "Settings sidebar: 3D and light.")
        case .tracking: return String(localized: "Head tracking", comment: "Settings sidebar: how the screens follow the head.")
        case .glasses: return String(localized: "Glasses", comment: "Settings sidebar: the glasses and what they can do.")
        case .hands: return String(localized: "Hands", comment: "Settings sidebar: hand tracking.")
        case .controls: return String(localized: "Controls", comment: "Settings sidebar: game controller and Pocket mode.")
        case .shortcuts: return String(localized: "Shortcuts", comment: "Settings sidebar: keyboard shortcuts.")
        case .help: return String(localized: "Help", comment: "Settings sidebar: tour, logs and app settings.")
        }
    }

    /// What the pane is for, under its title.
    var subtitle: String {
        switch self {
        case .space: return String(localized: "Where your screens float, how large and how far.", comment: "Settings > Space subtitle.")
        case .picture: return String(localized: "3D, brightness and the light around the screen you look at.", comment: "Settings > Picture subtitle.")
        case .tracking: return String(localized: "How the screens stay put as you turn your head.", comment: "Settings > Head tracking subtitle.")
        case .glasses: return String(localized: "What is plugged in and what Pocket XR can do with it.", comment: "Settings > Glasses subtitle.")
        case .hands: return String(localized: "Point and pinch in the air, seen by your glasses' camera.", comment: "Settings > Hands subtitle.")
        case .controls: return String(localized: "A game controller as a remote for the Space, and Pocket mode.", comment: "Settings > Controls subtitle.")
        case .shortcuts: return String(localized: "Change the Space from the keyboard, in any app.", comment: "Settings > Shortcuts subtitle.")
        case .help: return String(localized: "The tour, logs, your settings as a file, and the app itself.", comment: "Settings > Help subtitle.")
        }
    }

    /// An SF Symbol for the sidebar.
    var symbol: String {
        switch self {
        case .space: return "rectangle.3.group"
        case .picture: return "sun.max"
        case .tracking: return "gyroscope"
        case .glasses: return "eyeglasses"
        case .hands: return "hand.point.up.left"
        case .controls: return "gamecontroller"
        case .shortcuts: return "keyboard"
        case .help: return "questionmark.circle"
        }
    }
}

/// Which pane is showing.
@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var pane: SettingsPane = .space
}

/// The app's actions, held weakly so the window never keeps the controller alive (and nil while pictures are drawn).
@MainActor
final class SettingsActionsRef {
    weak var target: AppActions?

    init(_ target: AppActions?) {
        self.target = target
    }
}

/// Makes and shows the settings window.
@MainActor
final class SettingsWindowController {
    private let store: SettingsStore
    private let state: AppState
    private let actionsRef: SettingsActionsRef
    private let navigation: SettingsNavigation
    private var window: NSWindow?
    private var liveObservers = [NSObjectProtocol]()

    static let defaultSize = NSSize(width: 880, height: 620)
    static let minimumSize = NSSize(width: 760, height: 540)

    init(store: SettingsStore, state: AppState, actions: AppActions) {
        self.store = store
        self.state = state
        self.actionsRef = SettingsActionsRef(actions)
        self.navigation = SettingsNavigation()
    }

    var isVisible: Bool {
        window?.isVisible ?? false
    }

    /// Makes the window on first use and brings it to the front. Pocket XR is a menu bar app, so it has to step
    /// forward itself.
    func show(pane: SettingsPane = .space) {
        navigation.pane = pane
        let w: NSWindow
        if let existing = window {
            w = existing
        } else {
            w = makeWindow()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        w.keepOnOwnScreen("settings")
        watchLiveVisibility(w)
        // The window is on screen now; SwiftUI has not mounted its views yet. Read again once it has, and after the
        // window server has worked out whether another window covers it.
        state.live.visibility.window("settings", visible: true)
        DispatchQueue.main.async { [weak self, weak w] in self?.updateLiveVisibility(w) }
    }

    func keepOnOwnScreen() { window?.keepOnOwnScreen("settings") }

    private func makeWindow() -> NSWindow {
        let rect = NSRect(origin: .zero, size: Self.defaultSize)
        let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        let w = NSWindow(contentRect: rect, styleMask: style, backing: .buffered, defer: false)
        w.title = "Pocket XR"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = NSColor(
            srgbRed: CGFloat(Look.page.r),
            green: CGFloat(Look.page.g),
            blue: CGFloat(Look.page.b),
            alpha: 1
        )
        w.contentMinSize = Self.minimumSize

        let root = SettingsRootView(store: store, state: state, navigation: navigation, actions: actionsRef)
            .ignoresSafeArea()
        let host = NSHostingView(rootView: root)
        // The window keeps its own size; the content does not push it about.
        host.sizingOptions = []
        w.contentView = host
        w.setContentSize(Self.defaultSize)
        w.centre(on: NSScreen.own)
        w.setFrameAutosaveName("PocketXRSettingsWindow")
        return w
    }

    /// Tells the live readings whether this window can be seen. A covered, hidden or minimised window must not keep
    /// redrawing its preview.
    private func watchLiveVisibility(_ w: NSWindow) {
        guard liveObservers.isEmpty else { return }
        let centre = NotificationCenter.default
        let update: @Sendable (Notification) -> Void = { [weak self, weak w] _ in
            Task { @MainActor in self?.updateLiveVisibility(w) }
        }
        let gone: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor in self?.state.live.visibility.window("settings", visible: false) }
        }
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didDeminiaturizeNotification] {
            liveObservers.append(centre.addObserver(forName: name, object: w, queue: .main, using: update))
        }
        for name in [NSWindow.didMiniaturizeNotification, NSWindow.willCloseNotification] {
            liveObservers.append(centre.addObserver(forName: name, object: w, queue: .main, using: gone))
        }
    }

    private func updateLiveVisibility(_ w: NSWindow?) {
        let visible = w?.isVisible == true && (w?.occlusionState.contains(.visible) ?? false)
        state.live.visibility.window("settings", visible: visible)
    }
}

// MARK: the shell

/// The whole window: the sidebar, a hairline, the pane.
struct SettingsRootView: View {
    let store: SettingsStore
    let state: AppState
    let navigation: SettingsNavigation
    let actions: SettingsActionsRef

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(state: state, navigation: navigation)
            Rectangle()
                .fill(Color.lookRim)
                .frame(width: 1)
            SettingsPaneHost(store: store, state: state, navigation: navigation, actions: actions)
        }
        .background(Color.lookPage)
        .environment(\.colorScheme, .dark)
    }
}

/// The left side: the app's name, the panes, and what is happening now.
struct SettingsSidebar: View {
    /// What the status block shows comes from its own observations; the sidebar only passes it on.
    let state: AppState
    @ObservedObject var navigation: SettingsNavigation
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(state: AppState, navigation: SettingsNavigation) {
        self.state = state
        self.navigation = navigation
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            name
            list
            Spacer(minLength: 16)
            SettingsStatusBlock(state: state, live: state.live)
        }
        .padding(.horizontal, 10)
        .padding(.top, 50)
        .padding(.bottom, 12)
        .frame(width: SettingsMetrics.sidebarWidth)
        .frame(maxHeight: .infinity)
        .background(Look.pad.color)
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Pocket XR")
                .font(Font.system(size: 17, weight: .medium))
                .foregroundColor(Color.lookInk)
            Text(String(localized: "for Mac", comment: "Settings sidebar: the app name under Pocket XR."))
                .font(Font.lookNote)
                .foregroundColor(Color.lookInk3)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 18)
        .accessibilityElement(children: .combine)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsPane.allCases, id: \.rawValue) { pane in
                SettingsSidebarRow(
                    pane: pane,
                    selected: navigation.pane == pane,
                    space: space,
                    action: { choose(pane) }
                )
            }
        }
    }

    private func choose(_ pane: SettingsPane) {
        guard navigation.pane != pane else { return }
        if reduceMotion {
            navigation.pane = pane
        } else {
            withAnimation(Animation.lookEnter()) { navigation.pane = pane }
        }
    }
}

struct SettingsSidebarRow: View {
    let pane: SettingsPane
    let selected: Bool
    let space: Namespace.ID
    let action: () -> Void
    @State private var hover: Bool = false
    @FocusState private var focused: Bool

    init(pane: SettingsPane, selected: Bool, space: Namespace.ID, action: @escaping () -> Void) {
        self.pane = pane
        self.selected = selected
        self.space = space
        self.action = action
    }

    var body: some View {
        Button(action: action) { face }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .focused($focused)
            .onHover { hover = $0 }
            .accessibilityLabel(Text(pane.title))
            .accessibilityValue(Text(selected ? String(localized: "Selected", comment: "Settings sidebar: the selected pane.") : ""))
    }

    private var face: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: pane.symbol)
                .font(Font.system(size: 13, weight: .regular))
                .foregroundColor(selected ? Color.lookHeld : Color.lookInk2)
                .frame(width: 20, alignment: .center)
            Text(pane.title)
                .font(Font.system(size: 14, weight: selected ? .medium : .regular))
                .foregroundColor(selected ? Color.lookInk : Color.lookInk2)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(highlight)
        .overlay(
            RoundedRectangle(cornerRadius: SettingsMetrics.controlRadius, style: .continuous)
                .strokeBorder(Color.lookAccent, lineWidth: 2)
                .opacity(focused ? 1 : 0)
        )
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var highlight: some View {
        if selected {
            RoundedRectangle(cornerRadius: SettingsMetrics.controlRadius, style: .continuous)
                .fill(Color.lookAccent.opacity(0.20))
                .overlay(
                    RoundedRectangle(cornerRadius: SettingsMetrics.controlRadius, style: .continuous)
                        .strokeBorder(Color.lookAccent.opacity(0.45), lineWidth: 1)
                )
                .matchedGeometryEffect(id: "pane", in: space)
        } else {
            RoundedRectangle(cornerRadius: SettingsMetrics.controlRadius, style: .continuous)
                .fill(Color.lookGlassHover)
                .opacity(hover ? 0.7 : 0)
        }
    }
}

/// What is true now, small, at the foot of the sidebar: the glasses, a dot that lights while the head is tracked,
/// frames a second, and whether the picture is 3D or Steady.
struct SettingsStatusBlock: View {
    @ObservedObject var state: AppState
    @ObservedObject var live: LiveReadings

    private var fpsText: String {
        "\(Int(live.fps.rounded())) fps"
    }

    private var spoken: String {
        var parts = [String]()
        parts.append(state.glassesName ?? String(localized: "No glasses", comment: "Settings status: no glasses are plugged in."))
        parts.append(state.trackingOn
            ? String(localized: "head tracking on", comment: "Settings status: head tracking is running.")
            : String(localized: "head tracking off", comment: "Settings status: head tracking is not running."))
        if state.glassesName != nil { parts.append(fpsText) }
        if state.stereo { parts.append("3D") }
        if state.steady { parts.append(String(localized: "Steady mode", comment: "Settings status: Steady mode is on.")) }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 6) {
                SettingsDot(lit: state.trackingOn)
                Text(state.glassesName ?? String(localized: "No glasses", comment: "Settings status: no glasses are plugged in."))
                    .font(Font.system(size: 13, weight: .medium))
                    .foregroundColor(state.glassesName == nil ? Color.lookInk2 : Color.lookInk)
                    .lineLimit(1)
            }
            details
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: SettingsMetrics.controlRadius + 2, style: .continuous)
                .fill(Color.lookCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: SettingsMetrics.controlRadius + 2, style: .continuous)
                .strokeBorder(Color.lookRim, lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(String(localized: "Status", comment: "Settings status block accessibility label.")))
        .accessibilityValue(Text(spoken))
    }

    @ViewBuilder
    private var details: some View {
        if state.glassesName == nil {
            Text(String(localized: L10n.statusPlugInGlasses))
                .font(Font.lookChip)
                .foregroundColor(Color.lookInk3)
        } else {
            HStack(alignment: .center, spacing: 5) {
                Text(fpsText)
                    .font(Font.system(size: 11, weight: .regular).monospacedDigit())
                    .foregroundColor(Color.lookInk2)
                    .frame(minWidth: 40, alignment: .leading)
                SettingsChip("3D", lit: state.stereo)
                SettingsChip(String(localized: "Steady", comment: "Settings status: the short name of Steady mode."), lit: state.steady)
            }
        }
    }
}

/// The right side: the chosen pane. A new pane is a new view, so its cards arrive afresh.
struct SettingsPaneHost: View {
    let store: SettingsStore
    let state: AppState
    @ObservedObject var navigation: SettingsNavigation
    let actions: SettingsActionsRef

    var body: some View {
        pane
            .id(navigation.pane)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.lookPage)
    }

    @ViewBuilder
    private var pane: some View {
        switch navigation.pane {
        case .space: SettingsSpacePane(store: store, state: state, actions: actions)
        case .picture: SettingsPicturePane(store: store, state: state)
        case .tracking: SettingsTrackingPane(store: store, state: state)
        case .glasses: SettingsGlassesPane(store: store, state: state, actions: actions)
        case .hands: SettingsPaneScaffold(.hands) { HandsSettingsSection(store: store, state: state, actions: actions) }
        case .controls: SettingsPaneScaffold(.controls) { ControllerSettingsSection(store: store, state: state, actions: actions).settingsArrive(1) }
        case .shortcuts: SettingsShortcutsPane(store: store, state: state, actions: actions)
        case .help: SettingsHelpPane(store: store, state: state, actions: actions)
        }
    }
}

/// A pane's frame: its large title, a line under it, then its cards, scrolling when the window is short.
struct SettingsPaneScaffold<Content: View>: View {
    let pane: SettingsPane
    let content: Content
    @Environment(\.settingsStatic) private var isStatic

    init(_ pane: SettingsPane, @ViewBuilder content: () -> Content) {
        self.pane = pane
        self.content = content()
    }

    var body: some View {
        if isStatic {
            column
        } else {
            ScrollView(.vertical) { column }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(pane.title)
                .font(Font.lookTitle)
                .foregroundColor(Color.lookInk)
                .accessibilityAddTraits(.isHeader)
            Text(pane.subtitle)
                .font(Font.lookLine)
                .foregroundColor(Color.lookInk2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, 4)
    }

    private var column: some View {
        VStack(alignment: .leading, spacing: 20) {
            header.settingsArrive(0)
            content
        }
        .frame(maxWidth: 680, alignment: .leading)
        .padding(.horizontal, 28)
        .padding(.top, 46)
        .padding(.bottom, 28)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
