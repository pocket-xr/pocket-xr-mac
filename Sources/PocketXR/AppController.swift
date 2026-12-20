import AVFoundation
import AppKit
import Combine
import Metal
import PocketXRCore
import ServiceManagement

/// Pocket XR on the Mac: finds the glasses, makes the virtual displays, captures them, tracks the head and draws the
/// Space on the glasses. Lives in the menu bar, with a settings window and the tour.
@MainActor
final class AppController: NSObject, NSMenuDelegate, AppActions {
    let store = SettingsStore()
    let state = AppState()
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private lazy var settingsWindow = SettingsWindowController(store: store, state: state, actions: self)
    private lazy var tourWindow = TourWindowController(store: store, state: state, actions: self)
    private lazy var controlPanel = ControlPanelController(store: store, state: state, actions: self)
    private lazy var launcher = LauncherController(store: store, state: state, actions: self)
    private let pcScreens = PcScreens()
    /// This Mac as the PC end of the phone's PC screens (HostServer): on unless turned off in the menu.
    private let host = HostService()
    private let taps = TapReader()
    private static let hostKey = "host.on"
    private lazy var pocket = PocketMode(state: state, actions: self)
    private lazy var controllerInput = ControllerInput(store: store, state: state, actions: self)
    private lazy var hands = HandTracking(store: store, state: state, actions: self)
    private var panelShownBeforePocket = false
    private var arrangeSoon: DispatchWorkItem?
    private var edgeHint: EdgeHint?
    private var grab: SpaceGrab?

    private let device: MTLDevice
    private var renderer: Renderer?
    /// 2D mode: the 2D rectangle renderer. Made with the 3D one; only used while 2D mode is on.
    private var flatRenderer: FlatRenderer?
    private var window: GlassesWindow?
    private var displays: VirtualDisplays?
    private var captures = [DisplayCapture]()
    /// "This Mac's screen in the glasses": the capture of the Mac's own screen, shown as the screen after the floating
    /// ones (OwnScreenPanel), and which display it is.
    private var ownCapture: DisplayCapture?
    /// Depth between windows: each screen's windows, asked for before each frame.
    private let windowDepth = WindowDepthLive()
    private var ownCaptureID: CGDirectDisplayID?
    /// The pointer's ring (PointerLocator): since when, and on which floating screen.
    private var locatorSince: Double?
    private var locatorScreen: Int?
    /// Quick pointer: the pointer drawn here at each frame, made on first use.
    private lazy var quickPointer = QuickPointer(device: device)
    private var glasses: Glasses?
    private var fusion: HeadFusion?
    private var headPose: HeadPose?
    private var imu: ImuReader?
    private var hidImu: HidImuReader?
    // Rates counted on the tick, not per drawn frame (RateMeter), and what the USB HID diagnostic has logged.
    private var framesDrawn = 0
    /// What the renderer last drew, for the log: the drawable's size and whether it was side by side.
    private var drawnShape = ""
    /// The glasses display's modes as last logged, so each list is logged once.
    private var loggedModes = ""
    /// The side by side mode last asked for, and when, so a refusal is not asked again and again.
    private var stereoModeAsked: (mode: String, at: Double)?
    /// A check that the glasses' 3D picture can be shown, a few seconds after they said 3D (their display re-plugs).
    private var stereoCannotCheck: DispatchWorkItem?
    private var fusedRate = RateMeter()
    private var hidRate = RateMeter()
    private var frameRate = RateMeter()
    private var hidReadingSince: Double?
    private var hidSummaryLogged = false
    private var hidStallLogged = false
    private var settings: SettingsControl?
    private var settingsState = SettingsControl.State()
    private var hotKeys = [HotKey]()
    private var watchers = Set<AnyCancellable>()
    private var statusTimer: Timer?
    private var quitting = false
    private var displaysWereRemoved = false
    /// When the glasses' display was last seen to go, nil while it is there.
    private var glassesGoneSince: Double?
    /// Looks again at a screen named "Air" while no Air is on USB yet (see screensChanged).
    private var airRechecks = 0
    /// Set by Pocket XR 0.3.0 and earlier when it started itself again with Steady mode on. Now the saved
    /// `steadyOn` setting does that job; a key left behind is read once at start and taken into it.
    private nonisolated static let resumeSteadyKey = "resume_steady"
    /// Steady mode is to come back on for these glasses (the user left it on) and has not been asked yet. Read on the
    /// settings thread too: while it is set, the glasses are left in 2D.
    private let steadyPending = SteadyPending()
    private var resumingSteady = false
    /// When the glasses were last asked to change mode (3D, Steady mode), or Pocket XR started: for a while after,
    /// their display and even their USB connection come and go, and none of that is an unplugging.
    private var modeAskedAt = ProcessInfo.processInfo.systemUptime
    /// Head scroll in Steady mode: the row's slide along the canvas, in the canvas's own degrees.
    private let steadyScroll = HeadScroll()
    private var steadyScrollYaw = 0.0
    /// The canvas is drawn through a narrow lens (see recompute), so a real degree of slide is fewer of its degrees.
    private let steadyScrollScale = 0.6

    /// Head scroll in Steady mode starts from "looking at the middle" again.
    private func resetSteadyScroll() {
        steadyScroll.stop()
        steadyScrollYaw = 0
        headPose?.recentre(yawDeg: 0)
    }
    private static let displayGoneGraceS = 8.0

    // What a frame needs, worked out when the settings change and not on every frame.
    private var placements = [PanelPlacement]()
    private var trackingOptions = TrackingOptions(SpaceSettings())
    private var renderOptions = RenderOptions()
    private var framePeriod = 1.0 / 60
    /// 2D mode's last drawn state: the layout's generation, the screens' frame counts, the head's yaw and pitch,
    /// the Still lock and Head scroll. The display link asks shouldDraw before taking a drawable, so a still head
    /// and a still picture draw nothing at all.
    private var flatLayoutGeneration = 0
    private var flatLastLayoutGeneration = -1
    private var flatCaptureGenerations = [Int]()
    private var flatLastLook = (yaw: 0.0, pitch: 0.0)
    private var flatLastScroll = 0.0
    private var flatLastHeld = false
    private var flatLook = (yaw: 0.0, pitch: 0.0)
    private var flatScroll = 0.0
    private var flatHeld = true
    /// The screen count, shape and text sharpness the virtual displays were made with.
    private var madeScreens = 0
    private var madeSharper = false
    private var madeWidth = 0
    private var madeHeight = 0
    /// The screen the pointer is on (an index into the virtual displays), nil while it is on the Mac's own screen.
    private var pointerScreen: Int?
    /// Where the head has been pointing, for "Pointer follows head": the screen and since when.
    private var lookedAt: (index: Int, since: Double)?

    init(device: MTLDevice) {
        self.device = device
        super.init()
    }

    // MARK: start and stop

    func start() {
        plog("Pocket XR for Mac \(state.version) starting, macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        if UserDefaults.standard.bool(forKey: Self.resumeSteadyKey) {
            UserDefaults.standard.removeObject(forKey: Self.resumeSteadyKey)
            store.s.steadyOn = true
        }
        buildMenu()
        registerShortcuts()
        StayAwake.set(store.s.stayAwakeOnAdapter)
        taps.onTaps = { [weak self] n in self?.glassesTapped(n) }
        taps.setSensitivity(store.s.tapSensitivity)
        taps.enabled = store.s.glassesTaps
        host.setScreens(store.s.phoneScreens)
        host.setOwnScreen(store.s.phoneOwnScreen)
        LaunchFollower.shared.start()
        if UserDefaults.standard.object(forKey: Self.hostKey) as? Bool ?? true {
            host.start()
            // Moving over from the separate PC helper app: asked once; the menu offers it after that.
            if HostService.oldHelperRunning, !UserDefaults.standard.bool(forKey: "host.moveOverAsked") {
                UserDefaults.standard.set(true, forKey: "host.moveOverAsked")
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MainActor.assumeIsolated { HostService.offerMoveOver() } }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.screensChanged() }
        }
        store.$s
            .removeDuplicates()
            .scan((SpaceSettings(), store.s)) { ($0.1, $1) }
            .sink { [weak self] pair in
                // The new value is applied after the store has taken it.
                DispatchQueue.main.async { self?.settingsChanged(from: pair.0, to: pair.1) }
            }
            .store(in: &watchers)
        state.screenRecordingAllowed = CGPreflightScreenCaptureAccess()
        if !state.screenRecordingAllowed {
            plog("screen recording: not allowed yet")
            // A new copy is asked in the tour, where it is explained; one that has seen the tour is asked here.
            if store.s.tourSeen { CGRequestScreenCaptureAccess() }
        }
        recompute()
        screensChanged()
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        statusTimer = t
        if store.s.panelAtStart { openControlPanel() }
        controllerInput.start()
        // The launcher's list of apps is read now, so its first opening is instant.
        _ = launcher.isOpen
        grab = SpaceGrab(
            enabled: { [weak self] in (self?.store.s.grabKeys ?? false) && self?.displays != nil },
            move: { [weak self] yaw, pitch in self?.nudgeSpace(yawDeg: yaw, pitchDeg: pitch) },
            resize: { [weak self] by in
                guard let self else { return }
                var s = self.store.s
                if self.state.steady {
                    s.steadyZoom += by / 40
                } else if s.flatView {
                    s.flatScale += by / 40
                } else {
                    s.widthDeg += by
                }
                self.store.s = s.clamped
            })
        if Tour.opensByItself(tourSeen: store.s.tourSeen) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.openTour() }
        }
    }

    /// The glasses' display came, went, or changed mode (a 3D switch re-plugs it).
    private func screensChanged() {
        guard !quitting else { return }
        BuiltInMode.remember()
        // Pocket XR's own windows stay on the Mac's screen, now and once macOS has finished moving things.
        keepWindowsOnOwnScreen()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.keepWindowsOnOwnScreen() }
        let usb = UsbDevices.list()
        let found = Glasses.detect(usb)
        if displaysWereRemoved, found != nil, Bundle.main.bundleURL.pathExtension == "app" {
            // Virtual displays made a second time in one session mislead capture (FB17797423, see VirtualDisplays), so
            // the glasses coming back starts Pocket XR afresh. 0.5.24 (Mike, 11 Dec 2026: 5-6 blinks on a replug): as
            // soon as they are on USB, before this copy takes them out of mirroring or sets their mode. Those were
            // undone by the quit a moment later (macOS mirrored them again) and done again by the new copy, two
            // display changes more each time.
            plog("glasses: back on USB; starting Pocket XR again for new virtual displays")
            relaunch()
            return
        }
        if found != glasses {
            plog("glasses: \(found?.name ?? "none") (USB: \(UsbDevices.describe(usb.filter { $0.vendor == Glasses.xreal || $0.vendor == Glasses.viture })))")
            glassesChanged(to: found)
        }
        NSScreen.airOnUsb = found?.family == .air
        NSScreen.glassesUsbName = Glasses.usbName(of: found, in: usb)
        if NSScreen.glasses == nil, !NSScreen.airOnUsb,
           NSScreen.screens.contains(where: { Glasses.isAirScreenName($0.localizedName) }) {
            // A screen named "Air" with no Air on USB: the display can come a moment before the USB devices are listed,
            // so look again a few times before taking it for an unrelated monitor.
            if airRechecks < 5 {
                airRechecks += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in MainActor.assumeIsolated { self?.screensChanged() } }
            } else if airRechecks == 5 {
                airRechecks += 1
                plog("glasses display: a screen named \"Air\" is not taken for the glasses, no Air-family glasses are on USB")
            }
        } else {
            airRechecks = 0
        }
        if NSScreen.glasses == nil, found != nil, unmirrorScreens() {
            // Glasses hidden in the Mac's mirror set: macOS lists them as a screen once they are out of it, and says
            // so with another screen change.
            return
        }
        guard let screen = NSScreen.glasses else {
            if window != nil { plog("glasses display: gone") }
            window?.shut()
            window = nil
            windowDepth.stop()
            state.displayText = nil
            // 16 Nov 2026 (Mike unplugged the Aura and "the apps wont open on my mac screen anymore as if theres still
            // another monitor connected"): with no glasses the virtual displays cannot be seen, so they go, and macOS
            // moves their windows back to the Mac's own screen. Not at once: a 3D switch takes the glasses' display
            // away for about 4 s (3.6 s seen on the Aura).
            if glassesGoneSince == nil { glassesGoneSince = ProcessInfo.processInfo.systemUptime }
            if displays != nil { checkGlassesStillGone(after: Self.displayGoneGraceS) }
            updateStatus()
            return
        }
        glassesGoneSince = nil
        unmirrorScreens()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in MainActor.assumeIsolated { _ = self?.unmirrorScreens() } }
        if displaysWereRemoved, Bundle.main.bundleURL.pathExtension == "app" {
            // The same, for glasses whose display came back without them being seen on USB.
            plog("glasses display: back; starting Pocket XR again for new virtual displays")
            relaunch()
            return
        }
        let size = screen.frame.size
        let scale = screen.backingScaleFactor
        let wide = Int(size.width * scale), high = Int(size.height * scale)
        framePeriod = 1.0 / Double(max(screen.maximumFramesPerSecond, 30))
        state.displayText = "\(wide) x \(high), \(screen.maximumFramesPerSecond) Hz"
        state.stereo = GlassesOptics.isSideBySide(width: wide, height: high)
        matchStereoMode(screen, why: "display changed")
        if let w = window, w.screen == screen, w.frame.size == size {
            // The same display moved (arranged, or back from a re-plug elsewhere): the picture goes with it, rather
            // than hanging part off its edge with the glasses' empty desktop beside it.
            if w.frame.origin != screen.frame.origin {
                plog("glasses display: moved to \(Int(screen.frame.minX)),\(Int(screen.frame.minY)); the picture follows it")
                w.setFrame(screen.frame, display: true)
            }
            return
        }
        window?.shut()
        plog("glasses display: \"\(screen.localizedName)\" \(wide)x\(high), \(screen.maximumFramesPerSecond) Hz, at \(Int(screen.frame.minX)),\(Int(screen.frame.minY))" + (CGDisplayIsInMirrorSet(screen.displayID ?? 0) != 0 ? ", in a mirror set" : ""))
        ensureDisplays(glassesID: screen.displayID)
        if renderer == nil { renderer = Renderer(device: device, pixelFormat: .bgra8Unorm) }
        if flatRenderer == nil { flatRenderer = FlatRenderer(device: device, pixelFormat: .bgra8Unorm) }
        let w = GlassesWindow(screen: screen, device: device)
        w.glassesView.onFrame = { [weak self] drawable in self?.frame(drawable) }
        w.glassesView.shouldDraw = { [weak self] in self?.shouldDraw() ?? true }
        w.orderFrontRegardless()
        window = w
        captures.forEach { $0.leaveOut(windowNumber: w.windowNumber) }
        ownCapture?.leaveOut(windowNumber: w.windowNumber)
        recompute()
        updateStatus()
    }

    /// Takes the glasses, and any floating screen, out of mirroring (DisplayMirror). 0.5.13 (XREAL 1S on an M4 Pro:
    /// one screen showed itself inside itself) took the floating screens out. 0.5.22 (the same tester's 1S, set to
    /// mirror the Mac's screen when plugged in): mirrored glasses either were not listed as a screen at all or put
    /// Pocket XR's picture on the Mac's own screen as well, so they are taken out too. Only while Pocket XR runs
    /// (.forAppOnly): macOS puts the mirroring back when it quits. True when anything was changed.
    @discardableResult
    private func unmirrorScreens() -> Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &n)
        let ours = Set(displays?.screens.map(\.id) ?? [])
        // The PC screens host's displays carry the same maker number and mirror the Mac's screen while idle, on
        // purpose (HostScreens): they are left out.
        let all: [DisplayMirror.Display] = ids.prefix(Int(n))
            .filter { ours.contains($0) || CGDisplayVendorNumber($0) != VirtualDisplays.vendor }
            .map { id in
                DisplayMirror.Display(id: id, mirrorsOf: CGDisplayMirrorsDisplay(id), builtIn: CGDisplayIsBuiltin(id) != 0,
                                      ours: ours.contains(id))
            }
        let glassesID = NSScreen.glasses?.displayID
        let out = DisplayMirror.toUnmirror(all, glassesID: glassesID, glassesOnUsb: glasses != nil)
        guard !out.isEmpty else { return false }
        var configRef: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configRef) == .success, let config = configRef else { return false }
        let was = out.map { id -> String in
            let kind = ours.contains(id) ? "floating screen" : (id == glassesID ? "glasses" : (CGDisplayIsBuiltin(id) != 0 ? "Mac's screen" : "display"))
            return "\(kind) \(id) (mirroring \(CGDisplayMirrorsDisplay(id)))"
        }
        for id in out { CGConfigureDisplayMirrorOfDisplay(config, id, kCGNullDirectDisplay) }
        // 0.5.24 (Mike's MacBook Air, 11 Dec 2026): taken out of mirroring, the Mac's screen came back at 1280x800
        // instead of the 1440x900 it had before the glasses were plugged in. Its own mode goes back in the same change.
        let ownMode = BuiltInMode.restoring()
        if let m = ownMode { CGConfigureDisplayWithDisplayMode(config, m.id, m.mode, nil) }
        let r = CGCompleteDisplayConfiguration(config, .forAppOnly)
        plog("mirroring: \(was.joined(separator: ", ")) taken out while Pocket XR runs (\(r == .success ? "done" : "error \(r.rawValue)"))"
             + (ownMode.map { ", the Mac's screen back to \($0.mode.width)x\($0.mode.height)" } ?? ""))
        return r == .success
    }

    private func glassesChanged(to g: Glasses?) {
        stopTracking()
        settings?.stop()
        settings = nil
        settingsState = SettingsControl.State()
        glasses = g
        state.glassesName = g?.name
        state.glassesFamily = g?.family
        state.glassesKey = g?.key
        state.glassesAxes = g?.axes ?? .aura
        let fovY = GlassesOptics.fovYDeg(glasses: g)
        state.glassesFovYDeg = fovY
        // Readability on from other glasses (or from before 0.5.18): its width follows these ones.
        if g != nil {
            let was = store.s.widthDeg
            var s = store.s
            if s.fitReadability(fovYDeg: fovY) {
                store.s = s
                plog("Readability: width \(String(format: "%.0f", was)) -> \(String(format: "%.0f", s.widthDeg)) degrees for \(g?.name ?? "these glasses")")
            }
        }
        state.steadyAvailable = g?.steadyCapable ?? false
        state.steady = false
        state.linkOpen = false
        // Steady mode as the user left it comes back once for each connection of glasses that can do it.
        steadyPending.value = store.s.steadyOn && (g?.steadyCapable ?? false) && (g?.controlLink ?? false)
        recompute()
        guard let g else { hands.stop(); return }
        startTracking(g)
        if store.s.handsOn { hands.start() }
        if g.controlLink {
            let s = SettingsControl(glasses: g) { [weak self] st in
                Task { @MainActor in
                    guard let self else { return }
                    let wasSteady = self.settingsState.steady
                    let wasStereo = self.settingsState.stereo
                    self.settingsState = st
                    if wasStereo != st.stereo {
                        plog("glasses report: \(st.stereo == 1 ? "3D side by side" : st.stereo == 0 ? "2D" : "2D / 3D not known")")
                        if let screen = NSScreen.glasses { self.matchStereoMode(screen, why: "the glasses said") }
                    }
                    self.state.linkOpen = st.link
                    self.state.busy = st.busy
                    self.state.steady = st.steady
                    if wasSteady != st.steady {
                        plog("Steady mode: \(st.steady ? "on" : "off")")
                        self.resetSteadyScroll()
                        self.recompute()
                    }
                    // The user left Steady mode on (before a quit, an unplug, or Pocket XR starting itself again when
                    // a screen is added or removed): back on, once the glasses have settled.
                    if st.steady, self.steadyPending.value, !self.resumingSteady {
                        self.steadyPending.value = false // already on
                    }
                    if st.link, !st.busy, !st.steady, !self.resumingSteady, self.steadyPending.value {
                        self.resumingSteady = true
                        plog("Steady mode: coming back on as it was left, once the glasses have settled")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                            MainActor.assumeIsolated {
                                guard let self else { return }
                                self.resumingSteady = false
                                guard self.steadyPending.value, !self.quitting else { return }
                                self.steadyPending.value = false
                                // Turned off meanwhile: stays off.
                                if self.store.s.steadyOn { self.setSteady(true) }
                            }
                        }
                    }
                    self.updateStatus()
                }
            }
            // Read on the settings thread; the settings live in UserDefaults, which is thread safe.
            // While Steady mode is waiting to come back on, the glasses are left in 2D: a switch to 3D and straight on
            // to Steady mode was too much for the Aura (16 Nov 2026: it answered 5001 three times, then dropped off
            // USB altogether).
            let pending: SteadyPending = steadyPending
            s.want3D = {
                let saved = Self.savedSettings()
                return saved.want3D && !saved.flatView && !pending.value
            }
            s.steadySixDof = { Self.savedSettings().steadySixDof }
            s.start()
            settings = s
        }
    }

    /// The settings as last saved, readable from any thread.
    private nonisolated static func savedSettings() -> SpaceSettings {
        guard let data = UserDefaults.standard.data(forKey: SettingsStore.key),
              let s = try? JSONDecoder().decode(SpaceSettings.self, from: data) else { return SpaceSettings() }
        return s
    }

    private func startTracking(_ g: Glasses) {
        let useHid = !g.networkImu && g.hidImu && store.s.hidTracking
        guard g.trackingOnMac || useHid else {
            plog(g.hidImu
                ? "head tracking: \(g.name) uses USB HID, which is an untested switch in Settings; the screens are shown flat"
                : "head tracking: none on the Mac for \(g.name); the screens are shown flat")
            return
        }
        let tuning = store.s.imuTuning(for: g.key)
        plog("head tracking: \(g.name) (\(g.key)), \(tuning.logLine)")
        let f = HeadFusion(axes: tuning.axes ?? g.axes, gain: tuning.gains)
        fusion = f
        headPose = HeadPose(fusion: f)
        if let a = placements.map(\.yawDeg).min(), let b = placements.map(\.yawDeg).max() { headPose?.setScrollRange(lowDeg: a, highDeg: b) }
        headPose?.setFollowStops(placements.map(\.yawDeg))
        let tapFeed: TapReader = taps
        tapFeed.restart()
        if useHid {
            let r = HidImuReader(glasses: g) { f.report($0); tapFeed.feed($0) }
            r.start()
            hidImu = r
        } else {
            let r = ImuReader { f.report($0); tapFeed.feed($0) }
            r.start()
            imu = r
        }
    }

    private func stopTracking() {
        imu?.stop()
        imu = nil
        hidImu?.stop()
        hidImu = nil
        fusion = nil
        headPose = nil
        state.trackingOn = false
        state.imuHz = 0
    }

    /// Removes the virtual displays once the glasses' display has stayed away long enough: 8 s when the glasses are
    /// unplugged, 25 s while they are still on USB. A change of mode takes their display away and brings it back
    /// more than once (turning Steady mode on, 16 Nov 2026: gone 3 s, back 3 s, gone 4 s), and counting from the
    /// first "gone" alone removed the displays in the middle of it, which started Pocket XR again and undid the mode.
    private func checkGlassesStillGone(after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.quitting, self.displays != nil, NSScreen.glasses == nil,
                      let since = self.glassesGoneSince else { return }
                let gone = ProcessInfo.processInfo.systemUptime - since
                let pluggedIn = Glasses.detect(UsbDevices.list()) != nil
                let changingMode = self.state.busy || ProcessInfo.processInfo.systemUptime - self.modeAskedAt < 45
                let limit = (pluggedIn || changingMode) ? 25.0 : Self.displayGoneGraceS
                if gone < limit - 0.2 {
                    self.checkGlassesStillGone(after: min(2, limit - gone))
                    return
                }
                plog("virtual displays: removed, the glasses' display has been gone \(Int(gone)) s")
                // A PC screen would land on the Mac's own screen.
                self.pcScreens.closeAll()
                self.captures.forEach { $0.stop() }
                self.captures = []
                self.stopOwnCapture(why: "the glasses are gone")
                // No frames are drawn now, so nothing would tell it the depth is no longer wanted.
                self.windowDepth.stop()
                self.displays = nil
                self.displaysWereRemoved = true
                self.state.virtualScreens = 0
                self.state.capturing = 0
            }
        }
    }

    /// The virtual displays and their captures, made once a session (see VirtualDisplays).
    private func ensureDisplays(glassesID: CGDirectDisplayID?) {
        if displays == nil {
            let size = store.s.screenSize
            madeScreens = store.s.screens
            madeSharper = store.s.hiDPI
            madeWidth = size.width
            madeHeight = size.height
            // As fast as the glasses can show (their fastest mode at any size), so apps and the pointer are not held to 60.
            var offered = [Double]()
            if let g = glassesID {
                let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
                offered = ((CGDisplayCopyAllDisplayModes(g, options) as? [CGDisplayMode]) ?? []).map(\.refreshRate)
            }
            let hz = StereoMode.screensHz(offered: offered)
            let d = VirtualDisplays(count: madeScreens, width: size.width, height: size.height, hiDPI: madeSharper, hz: hz)
            displays = d
            updateOwnCapture()
            recompute()
            d.arrange(glasses: glassesID, panels: floatingPlacements)
            displays = d
            state.virtualScreens = d.screens.count
            state.needsRestart = false
            for s in d.screens {
                let c = DisplayCapture(displayID: s.id, device: device)
                c.setShowsCursor(!store.s.quickPointer)
                if let w = window { c.leaveOut(windowNumber: w.windowNumber) }
                captures.append(c)
                // At the pixels macOS really gave the display (0.5.24, issue #33), not twice the asked size.
                let px = d.pixels(of: s)
                Task {
                    do { try await c.start(width: px.width, height: px.height, hz: hz) } catch {
                        plog("capture: display \(s.id) did not start: \(error)")
                    }
                }
            }
        } else {
            displays?.arrange(glasses: glassesID, panels: floatingPlacements)
        }
    }

    /// The floating screens' placements: without the Mac's own screen, which comes after them when it is shown.
    private var floatingPlacements: [PanelPlacement] {
        Array(placements.prefix(displays?.screens.count ?? placements.count))
    }

    /// The Mac's own screen, for "This Mac's screen in the glasses": the built-in one, else the first real monitor.
    private var ownScreenID: CGDirectDisplayID? { NSScreen.own?.displayID }

    /// Starts or stops the capture of the Mac's own screen to match the setting (and a change of which screen that is).
    private func updateOwnCapture() {
        guard store.s.ownScreenInGlasses, displays != nil, !quitting else {
            stopOwnCapture(why: store.s.ownScreenInGlasses ? "no floating screens" : "turned off")
            return
        }
        guard let id = ownScreenID else {
            stopOwnCapture(why: "no screen of the Mac's own found")
            return
        }
        if ownCapture != nil, ownCaptureID == id { return }
        stopOwnCapture(why: "the Mac's screen changed")
        // Its picture at the screen's own pixels (2x on a Retina screen), so it is as sharp as the screen.
        let mode = CGDisplayCopyDisplayMode(id)
        let bounds = CGDisplayBounds(id)
        let wide = mode?.pixelWidth ?? Int(bounds.width), high = mode?.pixelHeight ?? Int(bounds.height)
        let rate = mode?.refreshRate ?? 0
        let hz = rate > 0 ? Int(min(max(rate, 30), 120).rounded()) : 60
        let c = DisplayCapture(displayID: id, device: device)
        if let w = window { c.leaveOut(windowNumber: w.windowNumber) }
        ownCapture = c
        ownCaptureID = id
        plog("this Mac's screen in the glasses: on, display \(id) \(Int(bounds.width))x\(Int(bounds.height)) points, captured at \(wide)x\(high)")
        Task {
            do { try await c.start(width: wide, height: high, hz: hz) } catch {
                plog("this Mac's screen in the glasses: capture did not start: \(error)")
            }
        }
    }

    private func stopOwnCapture(why: String) {
        guard let c = ownCapture else { return }
        c.stop()
        ownCapture = nil
        ownCaptureID = nil
        plog("this Mac's screen in the glasses: off (\(why))")
    }

    /// The Mac's own screen's shape, when it is shown in the glasses.
    private var ownAspect: Double? {
        guard ownCapture != nil, let id = ownCaptureID else { return nil }
        let b = CGDisplayBounds(id)
        return b.height > 0 ? Double(b.width / b.height) : nil
    }

    // MARK: settings

    private func settingsChanged(from old: SpaceSettings, to new: SpaceSettings) {
        // Turning 2D mode on while Smooth Follow is the chosen tracking mode starts it on Body Anchor. After that the
        // tracking mode is selectable in 2D mode as in the Space, and stays through a change of screen ratio.
        if !old.flatView && new.flatView && new.trackingMode == .smoothFollow {
            plog("2D mode: Smooth Follow switched to Body Anchor when 2D mode was turned on")
            store.s.trackingMode = .bodyAnchor
        }
        // Screens moved by hand belong to the layout they were moved in: another layout starts tidy. (A saved
        // arrangement brings its own moves with its layout, and those are kept.)
        if old.layout != new.layout, new.screensMoved, old.screenYawDeg == new.screenYawDeg, old.screenPitchDeg == new.screenPitchDeg {
            resetScreenMoves()
            return
        }
        recompute()
        // The saved choice turned off while Steady mode is on or waiting to come back (Reset to defaults, a restored
        // settings file): Steady mode goes off too. Before 0.5.22 a Reset left the glasses in Steady mode, and a
        // restart then saved it as on again.
        if old.steadyOn, !new.steadyOn, state.steady || steadyPending.value {
            plog("Steady mode: the saved choice is now off; turning it off")
            steadyPending.value = false
            if state.steady { settings?.setSteady(false) }
        }
        if old.want3D != new.want3D {
            plog("3D side by side: \(new.want3D ? "on" : "off")")
            if new.want3D { state.stereoNote = nil }
            modeAskedAt = ProcessInfo.processInfo.systemUptime
            settings?.apply()
        }
        if old.flatView != new.flatView {
            plog("2D mode: \(new.flatView ? "on" : "off")")
            if new.flatView {
                state.stereoNote = nil
                // 2D mode draws one flat picture; Steady mode's canvas is another view, so it goes first.
                if state.steady || steadyPending.value {
                    steadyPending.value = false
                    if state.steady { settings?.setSteady(false) }
                }
            }
            settings?.apply()
            if let screen = NSScreen.glasses { matchStereoMode(screen, why: "2D mode") }
            updateMenu()
        }
        if displays != nil {
            let size = new.screenSize
            state.needsRestart = new.screens != madeScreens || new.hiDPI != madeSharper
                || size.width != madeWidth || size.height != madeHeight
        }
        if old.readability != new.readability { plog(SpaceSettings.readabilityLine(from: old, to: new)) }
        if old.screenRatio != new.screenRatio {
            let size = new.screenSize, pixels = new.screenPixels
            plog("screen ratio: \(old.screenRatio.rawValue) -> \(new.screenRatio.rawValue), asking \(size.width)x\(size.height) points, \(pixels.width)x\(pixels.height) pixels\(new.hiDPI ? " HiDPI" : "") from the next start")
        }
        if old.textScale != new.textScale {
            let pixels = new.screenPixels
            plog("text size: \(old.textScale)% -> \(new.textScale)%, asking \(new.screenSize.width)x\(new.screenSize.height) points, \(pixels.width)x\(pixels.height) pixels\(new.hiDPI ? " HiDPI" : "") from the next start")
        }
        if old.quickPointer != new.quickPointer {
            plog("quick pointer: \(new.quickPointer ? "on, drawn by Pocket XR" : "off, the one in the captured picture")")
            captures.forEach { $0.setShowsCursor(!new.quickPointer) }
        }
        if old.shortcuts != new.shortcuts { registerShortcuts() }
        if old.launchAtLogin != new.launchAtLogin { setLaunchAtLogin(new.launchAtLogin) }
        if old.stayAwakeOnAdapter != new.stayAwakeOnAdapter { StayAwake.set(new.stayAwakeOnAdapter) }
        if old.phoneScreens != new.phoneScreens { host.setScreens(new.phoneScreens) }
        if old.phoneOwnScreen != new.phoneOwnScreen { host.setOwnScreen(new.phoneOwnScreen) }
        if old.ownScreenInGlasses != new.ownScreenInGlasses {
            updateOwnCapture()
            recompute()
        }
        if old.tapSensitivity != new.tapSensitivity {
            taps.setSensitivity(new.tapSensitivity)
            plog("tap sensitivity: \(Int(new.tapSensitivity.rounded()))%")
        }
        if old.glassesTaps != new.glassesTaps {
            plog("taps on the glasses: \(new.glassesTaps ? "on" : "off")")
            taps.enabled = new.glassesTaps
        }
        if let g = glasses {
            let oldTuning = old.imuTuning(for: g.key)
            let newTuning = new.imuTuning(for: g.key)
            let axesChanged = oldTuning.axes != newTuning.axes
            let gainsChanged = oldTuning.gains != newTuning.gains
            let hidChanged = old.hidTracking != new.hidTracking && !g.networkImu
            if axesChanged {
                plog("head tracking axes for \(g.name) (\(g.key)): \(newTuning.axes?.detail ?? "automatic, \(g.axes.label)")")
            }
            if gainsChanged {
                plog("head tracking yaw sensitivity for \(g.name) (\(g.key)): \(newTuning.text)")
            }
            if hidChanged {
                plog("head tracking over USB HID: \(new.hidTracking ? "on" : "off")")
            }
            if axesChanged || hidChanged {
                // A new axis map needs a fresh fusion: its bias was learnt in the old head axes.
                stopTracking()
                startTracking(g)
            } else {
                // The gain reaches the output at once; the bias stays as it is.
                if gainsChanged { fusion?.setRateGain(newTuning.gains) }
            }
        } else if old.hidTracking != new.hidTracking {
            plog("head tracking over USB HID: \(new.hidTracking ? "on" : "off")")
        }
        updateMenu()
    }

    /// The glasses' picture in pixels, the size the 2D mode view maps its rectangles onto. Side by side (3D) is not
    /// a Flat picture: Flat asks for 2D and uses the 1920 x 1080 reference until the display has changed.
    private var glassesViewportPixels: (width: Int, height: Int) {
        guard let screen = NSScreen.glasses else { return (1920, 1080) }
        let w = Int((screen.frame.width * screen.backingScaleFactor).rounded())
        let h = Int((screen.frame.height * screen.backingScaleFactor).rounded())
        guard w > 0, h > 0, !GlassesOptics.isSideBySide(width: w, height: h) else { return (1920, 1080) }
        return (w, h)
    }

    /// The 2D mode view's pixels a degree and the glasses' picture size, from the glasses' vertical field. One
    /// function for the layout's effective width and the rectangles' positions, so they cannot disagree.
    private func flatMetrics(fovYDeg: Double) -> (ppdX: Double, ppdY: Double, viewport: (width: Int, height: Int)) {
        let v = glassesViewportPixels
        let ppd = FlatLayout.pixelsPerDegree(fovYDeg: fovYDeg, viewportWidth: v.width, viewportHeight: v.height)
        return (ppd.x, ppd.y, v)
    }

    /// A screen's logical size, in points: what macOS presents for it, before HiDPI. The floating screens come first,
    /// the Mac's own screen last (2D mode uses the same order as panels).
    private func flatLogicalSize(for index: Int) -> (width: Int, height: Int) {
        if let displays, index >= 0, index < displays.screens.count {
            return displays.size(of: displays.screens[index])
        }
        if let id = ownCaptureID {
            let b = CGDisplayBounds(id)
            if b.width >= 1, b.height >= 1 { return (Int(b.width), Int(b.height)) }
        }
        return store.s.screenSize
    }

    /// Works out the screens' places and how a frame is drawn, from the settings and the glasses.
    private func recompute() {
        let s = store.s
        flatLayoutGeneration &+= 1
        trackingOptions = TrackingOptions(s)
        // The shape macOS really gave each display (0.5.24), else the settings' while there are none.
        let floating: [Double] = displays.map { d in
            d.screens.map { screen in
                let size = d.size(of: screen)
                return Double(size.width) / Double(size.height)
            }
        } ?? Array(repeating: s.screenAspect, count: s.screens)
        // This Mac's screen in the glasses: laid out first (on the left, where macOS has it), kept last.
        let own = ownAspect
        let aspects = OwnScreenPanel.aspects(floating: floating, own: own)
        var fov = GlassesOptics.fovYDeg(glasses: glasses)
        // 2D mode is a picture of its own: while the glasses hold a Steady canvas, Steady has the view.
        let flat = s.flatView && !state.steady
        if state.steady {
            // The glasses hold one flat picture themselves, the whole display as one wide canvas (seen on the Aura,
            // 16 Nov 2026: 3840x1080 in Ultrawide, and a left and right eye picture showed every screen twice). The
            // screens are laid in a row that fills it, drawn once, through a narrow lens so they stay near flat.
            fov = 12
            let viewAspect: Double = window.map { Double($0.frame.width / max($0.frame.height, 1)) } ?? 16.0 / 9
            let hfov = 2 * atan(tan(fov * .pi / 360) * viewAspect) * 180 / .pi
            let n = Double(max(aspects.count, 1))
            let gap = s.steadyGapDeg
            // Bigger and smaller in Steady mode: the row drawn larger or smaller on the glasses' picture.
            let each = max(2, (hfov * 0.96 - gap * (n - 1)) / n * s.steadyZoom)
            placements = OwnScreenPanel.ownLast(
                SpaceLayout.row(aspects: aspects, widthDeg: each, distance: SpaceLayout.defaultDistance, gapDeg: gap), hasOwn: own != nil)
        } else if flat {
            // 2D mode lays the screens side by side in a row, each at its own angular width (its own logical pixels
            // at the 2D scale) with a clear gap between neighbours. The Mac's own screen has a different shape and
            // width from the floating screens; using one width for every screen let the larger one overlap the other.
            // SpaceLayout's 3D layouts (main + side, stacked, theater) are for the Space, not for this picture.
            let metrics = flatMetrics(fovYDeg: fov)
            let floatingSizes: [(width: Int, height: Int)] = displays.map { d in
                d.screens.map { d.size(of: $0) }
            } ?? []
            var layoutSizes: [(width: Int, height: Int)] = []
            if own != nil {
                // The Mac's own screen comes first in the layout, on the left; its logical size is its bounds in
                // points, before the 2x of a Retina display.
                if let id = ownCaptureID {
                    let b = CGDisplayBounds(id)
                    layoutSizes.append(b.width >= 1 && b.height >= 1 ? (Int(b.width), Int(b.height)) : s.screenSize)
                } else {
                    layoutSizes.append(s.screenSize)
                }
            }
            layoutSizes += floatingSizes.isEmpty ? Array(repeating: s.screenSize, count: max(s.screens, 1)) : floatingSizes
            let layoutWidths = layoutSizes.map {
                FlatLayout.widthDeg(logicalWidth: $0.width, scale: s.flatScale, ppdX: metrics.ppdX)
            }
            let layoutAspects = layoutSizes.map { Double($0.width) / Double(max($0.height, 1)) }
            placements = OwnScreenPanel.ownLast(
                FlatLayout.row(widthsDeg: layoutWidths, aspects: layoutAspects, distance: s.distance),
                hasOwn: own != nil)
            // Moved by hand: the whole Space turned about the head.
            for i in placements.indices {
                placements[i].yawDeg += s.offsetYawDeg + (i < s.screenYawDeg.count ? s.screenYawDeg[i] : 0)
                placements[i].pitchDeg += s.offsetPitchDeg + (i < s.screenPitchDeg.count ? s.screenPitchDeg[i] : 0)
            }
            // The placements are floating screens first, the Mac's own last: give each the width and shape it is
            // drawn at, so the pointer, the map and Recentre agree with the picture.
            let finalSizes: [(width: Int, height: Int)] = own != nil && layoutSizes.count > 1
                ? Array(layoutSizes.dropFirst()) + [layoutSizes[0]] : layoutSizes
            for i in placements.indices where i < finalSizes.count {
                let size = finalSizes[i]
                placements[i].widthDeg = FlatLayout.widthDeg(logicalWidth: size.width, scale: s.flatScale, ppdX: metrics.ppdX)
                placements[i].aspect = Double(size.width) / Double(max(size.height, 1))
                placements[i].curve = 0
            }
        } else {
            placements = OwnScreenPanel.ownLast(
                SpaceLayout.arrange(layout: s.layout, aspects: aspects, widthDeg: s.widthDeg, distance: s.distance, curve: s.curve),
                hasOwn: own != nil)
            // Moved by hand: the whole Space turned about the head.
            for i in placements.indices {
                placements[i].yawDeg += s.offsetYawDeg + (i < s.screenYawDeg.count ? s.screenYawDeg[i] : 0)
                placements[i].pitchDeg += s.offsetPitchDeg + (i < s.screenPitchDeg.count ? s.screenPitchDeg[i] : 0)
            }
        }
        state.panels = placements
        state.viewFovYDeg = fov
        let wholeAspect: Double = window.map { Double($0.frame.width / max($0.frame.height, 1)) } ?? 16.0 / 9
        state.viewAspect = (!state.steady && wholeAspect >= 3.2) ? wholeAspect / 2 : wholeAspect
        // The pointer crosses between the displays the way the screens now look (a no-op when nothing moved).
        // Not while a screen is being dragged about: macOS takes half a second to move displays, so it is done
        // once the screens have been still for a moment.
        arrangeSoon?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.quitting else { return }
                self.displays?.arrange(glasses: NSScreen.glasses?.displayID, panels: self.floatingPlacements)
            }
        }
        arrangeSoon = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
        // Head scroll slides the row no further than its first and last screens.
        if let a = placements.map(\.yawDeg).min(), let b = placements.map(\.yawDeg).max() { headPose?.setScrollRange(lowDeg: a, highDeg: b) }
        headPose?.setFollowStops(placements.map(\.yawDeg))
        var o = RenderOptions()
        o.fovYDeg = fov
        o.ipd = s.ipdMm / 1000
        o.brightness = s.brightness
        o.glow = flat ? 0 : s.glow
        o.glowColor = s.glowColor.color
        o.edgeFade = (state.steady || flat) ? .off : s.edgeFade
        o.mono = state.steady || flat
        o.focused = flat ? nil : pointerScreen
        o.windowDepth = flat ? 0 : (s.windowDepth ? s.windowDepthAmount : 0)
        o.flat = flat
        o.flatScale = FlatLayout.clampedScale(s.flatScale)
        renderOptions = o
    }

    // MARK: drawing

    /// Whether the display link should take a drawable and draw this refresh. Every other mode draws each refresh;
    /// 2D mode draws only when the layout, a screen's picture, the head's look, the Still lock or Head scroll has
    /// changed. The head pose is still run on every refresh, so the head is ready the moment it moves.
    private func shouldDraw() -> Bool {
        guard renderOptions.flat, !state.steady else { return true }
        var changed = false
        if flatLayoutGeneration != flatLastLayoutGeneration {
            flatLastLayoutGeneration = flatLayoutGeneration
            changed = true
        }
        var generations = captures.map { $0.generation }
        if let ownCapture { generations.append(ownCapture.generation) }
        if generations != flatCaptureGenerations {
            flatCaptureGenerations = generations
            changed = true
        }
        if let pose = headPose {
            _ = pose.drawPose(now: ProcessInfo.processInfo.systemUptime, framePeriod: framePeriod, options: trackingOptions)
            let look = pose.yawPitchDeg
            let scroll = pose.scrollYawDeg
            // With head tracking off the Still lock is not what holds the picture: the pose is always straight
            // ahead, so it is always drawn at whole pixels.
            let held = !store.s.headTracking || pose.held
            if abs(look.yaw - flatLastLook.yaw) > 0.005 || abs(look.pitch - flatLastLook.pitch) > 0.005
                || abs(scroll - flatLastScroll) > 0.001 || held != flatLastHeld {
                flatLastLook = look
                flatLastScroll = scroll
                flatLastHeld = held
                changed = true
            }
            flatLook = look
            flatScroll = scroll
            flatHeld = held
        } else {
            flatLook = (yaw: 0, pitch: 0)
            flatScroll = 0
            flatHeld = true
        }
        return changed
    }

    private func frame(_ drawable: CAMetalDrawable) {
        guard let renderer, displays != nil else { return }
        framesDrawn += 1
        var head = Quat.identity
        var shown = placements
        // 2D mode's head pose was run in shouldDraw, the moment before: reuse its look and scroll rather than
        // running the pose twice for one frame.
        if renderOptions.flat {
            if flatScroll != 0 {
                for i in shown.indices { shown[i].yawDeg += flatScroll }
            }
        } else if !state.steady, let pose = headPose {
            head = pose.drawPose(now: ProcessInfo.processInfo.systemUptime, framePeriod: framePeriod, options: trackingOptions)
            let scroll = pose.scrollYawDeg
            if scroll != 0 {
                for i in shown.indices { shown[i].yawDeg += scroll }
            }
        } else if state.steady, let pose = headPose, store.s.headScroll, store.s.headTracking, shown.count > 1 {
            // Head scroll in Steady mode: the glasses hold the canvas, and the app still knows which way the head
            // has turned since Steady mode came on (or the last Recentre). Past the dead zone the row slides along
            // the canvas, as it does in Smooth Follow. The pose is worked out only to read the turn from it.
            _ = pose.drawPose(now: ProcessInfo.processInfo.systemUptime, framePeriod: framePeriod, options: trackingOptions)
            let look = pose.yawPitchDeg
            let delta = steadyScroll.step(offsetYawDeg: -look.yaw, pitchDeg: look.pitch, dtS: framePeriod) * steadyScrollScale
            // The row's two ends. Not its first and last screens once this Mac's screen is shown: that one is kept last
            // and sits on the left, so from those two alone the floating screens right of the first were out of reach.
            let ends = OwnScreenPanel.yawRange(shown) ?? (lowDeg: 0, highDeg: 0)
            steadyScrollYaw = HeadScroll.clamp(viewYawDeg: steadyScrollYaw, deltaDeg: delta, lowDeg: ends.lowDeg, highDeg: ends.highDeg)
            if steadyScrollYaw != 0 {
                for i in shown.indices { shown[i].yawDeg += steadyScrollYaw }
            }
        } else if steadyScrollYaw != 0 {
            steadyScrollYaw = 0
            steadyScroll.stop()
        }
        var panels = [(PanelPlacement, MTLTexture?)]()
        panels.reserveCapacity(shown.count)
        for (i, p) in shown.enumerated() where i < captures.count {
            panels.append((p, captures[i].texture))
        }
        // This Mac's screen in the glasses: the panel after the floating screens.
        if let c = ownCapture, shown.count == captures.count + 1, let p = shown.last {
            panels.append((p, c.texture))
        }
        let w = drawable.texture.width, h = drawable.texture.height
        if renderOptions.flat, let flatRenderer {
            if GlassesOptics.isSideBySide(width: w, height: h) {
                // 2D mode is one picture for both eyes. The glasses are still side by side: the display mode is
                // being changed. Black until it is 2D, rather than one flat picture split between the eyes.
                flatRenderer.draw(drawable: drawable, sprites: [])
                let shape = "\(w)x\(h) flat 2D waiting for the glasses to leave side by side"
                if shape != drawnShape {
                    drawnShape = shape
                    plog("drawing: \(shape)")
                }
                return
            }
            let ppd = FlatLayout.pixelsPerDegree(fovYDeg: renderOptions.fovYDeg, viewportWidth: w, viewportHeight: h)
            // shouldDraw ran the pose for this refresh and kept its look and Still lock.
            let look = flatLook
            let held = flatHeld
            var sprites = [FlatSprite]()
            sprites.reserveCapacity(panels.count)
            for (i, panel) in panels.enumerated() {
                guard let texture = panel.1 else { continue }
                let logical = flatLogicalSize(for: i)
                let rect = FlatLayout.rect(placementYawDeg: panel.0.yawDeg, placementPitchDeg: panel.0.pitchDeg,
                                           headYawDeg: look.yaw, headPitchDeg: look.pitch,
                                           logical: logical, scale: renderOptions.flatScale,
                                           ppd: ppd, viewport: (w, h))
                sprites.append(FlatSprite(texture: texture,
                                          rect: SIMD4<Float>(Float(rect.x), Float(rect.y), Float(rect.z), Float(rect.w)),
                                          brightness: Float(renderOptions.brightness), snap: held))
            }
            flatRenderer.draw(drawable: drawable, sprites: sprites)
            let shape = "\(w)x\(h) flat 2D, \(sprites.count) screen(s), scale \(String(format: "%.2f", renderOptions.flatScale))"
            if shape != drawnShape {
                drawnShape = shape
                plog("drawing: \(shape)")
            }
            return
        }
        let sbs = !renderOptions.mono && GlassesOptics.isSideBySide(width: w, height: h)
        let shape = "\(w)x\(h) \(sbs ? "side by side, one picture for each eye" : "one picture for both eyes")"
        if shape != drawnShape {
            drawnShape = shape
            plog("drawing: \(shape) (glasses report \(settingsState.stereo.map { "\($0)" } ?? "nothing") for 3D)")
        }
        var options = renderOptions
        if store.s.quickPointer, let d = displays {
            options.pointer = quickPointer.spot(screens: d.screens.map(\.id))
            options.pointerTexture = quickPointer.texture
        }
        options.locator = locatorRing()
        // Depth between windows: each panel's display as the desktop has it, in the panels' order. Drawn only with a
        // picture for each eye (not in 2D, nor in Steady mode's one picture), and then alone are the windows looked at.
        var screens = [CGRect]()
        for (i, _) in shown.enumerated() where i < captures.count { screens.append(CGDisplayBounds(captures[i].displayID)) }
        if let c = ownCapture, shown.count == captures.count + 1 { screens.append(CGDisplayBounds(c.displayID)) }
        renderer.layers = windowDepth.frame(wanted: sbs && options.windowDepth > 0, screens: screens, panels: panels.count,
                                            leavingOut: window?.windowNumber ?? 0)
        renderer.draw(drawable: drawable, head: head, panels: panels, options: options)
    }

    /// The faster mode last left alone for 3D, so it is logged once.
    private var stereoModeSkipLogged: String?

    /// Makes the glasses' display mode match their 2D / 3D state (see StereoMode): in 3D the glasses split the picture
    /// into two halves, so the display must be side by side (3840 x 1080) for the app to draw one for each eye. macOS
    /// may keep the glasses at 1920 x 1080 when they switch; then this picks their side by side mode, as Pocket XR on
    /// the phone does. If none is offered, 3D is turned off and the Settings say why, rather than a broken picture.
    private func matchStereoMode(_ screen: NSScreen, why: String) {
        guard let id = screen.displayID, !state.steady else { return }
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        let list = (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]) ?? []
        func info(_ m: CGDisplayMode) -> DisplayModeInfo {
            DisplayModeInfo(width: m.width, height: m.height, pixelWidth: m.pixelWidth, pixelHeight: m.pixelHeight, hz: m.refreshRate)
        }
        let modes = list.map(info)
        let current = CGDisplayCopyDisplayMode(id).map(info)
        let line = StereoMode.modesLine(modes, current: current)
        if line != loggedModes {
            loggedModes = line
            plog(line)
        }
        if store.s.flatView {
            // 2D mode draws one 1920 x 1080 picture. A side by side display would split it between the eyes; ask
            // for a plain 2D mode instead, once.
            guard let current, current.sideBySide, let i = StereoMode.pick2D(modes) else { return }
            let target = modes[i].text
            let now = ProcessInfo.processInfo.systemUptime
            if let asked = stereoModeAsked, asked.mode == target, now - asked.at < 15 { return }
            stereoModeAsked = (target, now)
            var config: CGDisplayConfigRef?
            var r = CGBeginDisplayConfiguration(&config)
            if r == .success {
                CGConfigureDisplayWithDisplayMode(config, id, list[i], nil)
                r = CGCompleteDisplayConfiguration(config, .forAppOnly)
            }
            plog("flat 2D: the glasses are side by side; switching the display to \(target): \(r == .success ? "done" : "refused (\(r.rawValue))")")
            return
        }
        let need = StereoMode.need(glassesStereo: settingsState.stereo, want3D: store.s.want3D, current: current, modes: modes)
        switch need {
        case .fine:
            stereoCannotCheck?.cancel()
            stereoCannotCheck = nil
        case .switchTo(let i):
            stereoCannotCheck?.cancel()
            stereoCannotCheck = nil
            // 0.5.24 (Mike, 11 Dec 2026: 5-6 blinks on a plug-in): a faster 2D mode is not switched to while 3D is
            // wanted from glasses that are asked for it over their link. Their 3D mode comes a few seconds later
            // and replaces it, so the switch was one display change (a blink) for nothing.
            if !modes[i].sideBySide, current?.sideBySide != true, store.s.want3D, glasses?.controlLink == true,
               settingsState.stereo != 0 {
                if stereoModeSkipLogged != modes[i].text {
                    stereoModeSkipLogged = modes[i].text
                    plog("glasses display: \(current?.text ?? "not known") left as it is (\(why)): 3D side by side is on its way")
                }
                return
            }
            let target = modes[i].text
            let now = ProcessInfo.processInfo.systemUptime
            if let asked = stereoModeAsked, asked.mode == target, now - asked.at < 15 { return }
            stereoModeAsked = (target, now)
            var config: CGDisplayConfigRef?
            var r = CGBeginDisplayConfiguration(&config)
            if r == .success {
                CGConfigureDisplayWithDisplayMode(config, id, list[i], nil)
                // Only while Pocket XR runs: macOS puts the glasses' own mode back when it quits.
                r = CGCompleteDisplayConfiguration(config, .forAppOnly)
            }
            let result = r == .success ? "done" : "refused (\(r.rawValue))"
            if let c = current, c.sideBySide == modes[i].sideBySide, c.pixelWidth == modes[i].pixelWidth, c.pixelHeight == modes[i].pixelHeight {
                plog("glasses display: \(c.text) is offered faster (\(why)): switching it to \(target): \(result)")
            } else {
                plog("3D: the glasses are side by side (\(why), glasses report \(settingsState.stereo.map { "\($0)" } ?? "nothing")) "
                    + "but the display is \(current?.text ?? "not known"): switching it to \(target): \(result)")
            }
        case .cannot:
            guard stereoCannotCheck == nil else { return }
            // The display re-plugs on a 3D switch (about 4 s on the Aura), and its new modes can come late: look again.
            let item = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.stereoCannotCheck = nil
                    guard let screen = NSScreen.glasses, let id = screen.displayID, !self.state.steady else { return }
                    let modes = ((CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]) ?? []).map(info)
                    let current = CGDisplayCopyDisplayMode(id).map(info)
                    guard StereoMode.need(glassesStereo: self.settingsState.stereo, want3D: self.store.s.want3D,
                                          current: current, modes: modes) == .cannot else {
                        self.matchStereoMode(screen, why: "looked again")
                        return
                    }
                    plog("3D: the glasses say 3D, but the display is \(current?.text ?? "not known") and no side by side mode is offered "
                        + "(\(StereoMode.modesLine(modes, current: current))); turning 3D off")
                    self.state.stereoNote = StereoMode.cannotNote
                    self.store.s.want3D = false
                }
            }
            stereoCannotCheck = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: item)
        }
    }

    // MARK: the pointer, and what the windows show

    /// Four times a second: where the pointer is, what the status says.
    private func tick() {
        guard !quitting else { return }
        trackPointer()
        publishDisplayTiles()
        let trusted = AXIsProcessTrusted()
        if trusted != state.accessibilityAllowed { state.accessibilityAllowed = trusted }
        let camera = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        if camera != state.cameraAllowed { state.cameraAllowed = camera }
        updateEdgeHint()
        state.fps = window?.glassesView.fps ?? 0
        state.capturing = captures.filter { $0.texture != nil }.count
        let now = ProcessInfo.processInfo.systemUptime
        frameRate.update(count: framesDrawn, now: now)
        if let pose = headPose, let f = fusion {
            let hz = fusedRate.update(count: pose.sampleCount, now: now)
            state.imuHz = hz
            state.trackingOn = hz > 0
            state.biasReady = f.biasReady
            let yp = pose.yawPitchDeg
            state.yawDeg = yp.yaw
            state.pitchDeg = yp.pitch
            let head = pose.headYawPitchRollDeg
            state.headYawDeg = head.yaw
            state.headPitchDeg = head.pitch
            state.headRollDeg = head.roll
        } else {
            fusedRate = RateMeter()
            state.trackingOn = false
            state.imuHz = 0
        }
        watchHidTracking(now)
        let allowed = CGPreflightScreenCaptureAccess()
        if allowed != state.screenRecordingAllowed { state.screenRecordingAllowed = allowed }
        updateStatus()
    }

    /// The USB HID head tracking diagnostic line, or nil when head tracking is not over USB HID.
    private func hidDiagnostics() -> String? {
        guard let h = hidImu, let f = fusion else { return nil }
        return TrackingDiagnostics.line(hidPerSecond: hidRate.perSecond, fusedPerSecond: fusedRate.perSecond,
                                        steps: f.steps, clock: h.clockWords, framesPerSecond: frameRate.perSecond)
    }

    /// Logs the diagnostic once 10 s after USB HID samples start, and once each time the reader reads samples that
    /// the fusion does not use. It only reads and logs.
    private func watchHidTracking(_ now: Double) {
        guard let h = hidImu else {
            hidRate = RateMeter()
            hidReadingSince = nil
            hidSummaryLogged = false
            hidStallLogged = false
            return
        }
        let read = hidRate.update(count: h.readCount, now: now)
        guard read > 0 else { return }
        let since = hidReadingSince ?? now
        hidReadingSince = since
        if !hidSummaryLogged && now - since >= 10, let line = hidDiagnostics() {
            hidSummaryLogged = true
            plog("hid imu: after 10 s: \(line)")
        }
        if fusedRate.perSecond > 0 {
            hidStallLogged = false
        } else if !hidStallLogged && now - since >= 3, let line = hidDiagnostics() {
            hidStallLogged = true
            plog("hid imu: samples read but none used: \(line)")
        }
    }

    private func trackPointer() {
        guard let screens = displays?.screens, !screens.isEmpty, let at = CGEvent(source: nil)?.location else {
            if pointerScreen != nil { pointerScreen = nil; renderOptions.focused = nil }
            return
        }
        let on = screens.firstIndex { CGDisplayBounds($0.id).contains(at) }
        if on != pointerScreen {
            if PointerLocator.shows(from: pointerScreen, to: on), let on { showLocator(on) }
            pointerScreen = on
            renderOptions.focused = on
            // Smooth Follow brings the screen the pointer went onto in front.
            if let on { headPose?.setFollowFocus(on) }
        }
        if on != nil, !state.pointerVisitedScreen { state.pointerVisitedScreen = true }
        guard store.s.pointerFollowsHead, !state.steady, let pose = headPose, let on else {
            lookedAt = nil
            return
        }
        // The head has to rest on another screen for a moment before the pointer goes there.
        let now = ProcessInfo.processInfo.systemUptime
        let yp = pose.yawPitchDeg
        let head = Quat.aboutY(yp.yaw * .pi / 180) * Quat.aboutX(yp.pitch * .pi / 180)
        guard let hit = LookTarget.hit(head: head, panels: placements), hit.index != on, hit.index < screens.count else {
            lookedAt = nil
            return
        }
        if let l = lookedAt, l.index == hit.index {
            if now - l.since >= 0.45 {
                warpPointer(toScreen: hit.index, u: 0.5, v: 0.5)
                lookedAt = nil
            }
        } else {
            lookedAt = (hit.index, now)
        }
    }

    private func warpPointer(toScreen index: Int, u: Double, v: Double) {
        guard let screens = displays?.screens, index < screens.count else { return }
        let b = CGDisplayBounds(screens[index].id)
        CGWarpMouseCursorPosition(CGPoint(x: b.minX + b.width * u, y: b.minY + b.height * v))
        // Without this the pointer stays frozen for a quarter second after a warp.
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    /// The pointer's ring on floating screen [index], from now (PointerLocator).
    private func showLocator(_ index: Int) {
        locatorScreen = index
        locatorSince = ProcessInfo.processInfo.systemUptime
    }

    /// The pointer's ring for this frame, where the pointer is now, or nil once it has faded.
    private func locatorRing() -> (panel: Int, u: Float, v: Float, radius: Float, strength: Float)? {
        guard let since = locatorSince, let index = locatorScreen else { return nil }
        let t = ProcessInfo.processInfo.systemUptime - since
        let strength = PointerLocator.strength(sinceS: t)
        guard strength > 0, let screens = displays?.screens, index < screens.count, let at = CGEvent(source: nil)?.location else {
            locatorSince = nil
            locatorScreen = nil
            return nil
        }
        let b = CGDisplayBounds(screens[index].id)
        guard b.width > 0, b.height > 0 else { return nil }
        let u = Float((at.x - b.minX) / b.width), v = Float((at.y - b.minY) / b.height)
        return (index, u, v, Float(PointerLocator.radius(sinceS: t)), Float(strength))
    }

    /// The pointer goes to the screen the head points at, where it points.
    private func pointerToLookedScreen() {
        guard let pose = headPose, !state.steady else { return }
        let yp = pose.yawPitchDeg
        let head = Quat.aboutY(yp.yaw * .pi / 180) * Quat.aboutX(yp.pitch * .pi / 180)
        guard let hit = LookTarget.hit(head: head, panels: placements) else { return }
        warpPointer(toScreen: hit.index, u: hit.u, v: hit.v)
        if hit.index < (displays?.screens.count ?? 0) { showLocator(hit.index) }
    }

    // MARK: actions

    func recentre() {
        if state.steady {
            settings?.recentreCanvas()
            resetSteadyScroll()
        } else {
            // The screen being looked at is the one to centre, not the gap in the middle of a row.
            // Use the drawn pose, as the pointer does, so Smooth Follow's anchor is what is picked.
            let yp = headPose?.yawPitchDeg ?? (yaw: 0, pitch: 0)
            let look = Quat.aboutY(yp.yaw * .pi / 180) * Quat.aboutX(yp.pitch * .pi / 180)
            let lookedAt: Int? = LookTarget.hit(head: look, panels: placements)?.index
                ?? nearestPanel(to: look, in: placements)
            // Recentre is "in front of me, now": a move by hand is undone first.
            if store.s.offsetYawDeg != 0 || store.s.offsetPitchDeg != 0 {
                store.s.offsetYawDeg = 0
                store.s.offsetPitchDeg = 0
                recompute()
            }
            let target: (yawDeg: Double, pitchDeg: Double)
            if let i = lookedAt, i < placements.count {
                target = (placements[i].yawDeg, placements[i].pitchDeg)
            } else {
                target = SpaceLayout.middle(placements)
            }
            headPose?.recentre(yawDeg: target.yawDeg, pitchDeg: target.pitchDeg)
            plog(String(format: "recentre: screen %@ at yaw %+.1f, pitch %+.1f, mode %@",
                        lookedAt.map(String.init) ?? "middle", target.yawDeg, target.pitchDeg, store.s.trackingMode.rawValue))
        }
        state.recentred = true
    }

    /// The panel whose middle is nearest the direction [look], for a recentre between screens.
    private func nearestPanel(to look: Quat, in panels: [PanelPlacement]) -> Int? {
        guard !panels.isEmpty else { return nil }
        let forward = look.rotate(SIMD3<Double>(0, 0, -1))
        var best = 0
        var bestDot = -Double.infinity
        for (i, p) in panels.enumerated() {
            let middle = p.turn.rotate(SIMD3<Double>(0, 0, -1))
            let dot = forward.x * middle.x + forward.y * middle.y + forward.z * middle.z
            if dot > bestDot { bestDot = dot; best = i }
        }
        return best
    }

    func adjust(_ a: SpaceAdjust) {
        var s = store.s
        if state.steady {
            // The glasses hold one flat picture: size is the only thing to change, and nearer or further are the
            // same thing to the eye. Layout and curve do not apply.
            switch a {
            case .bigger, .nearer: s.steadyZoom += 0.1
            case .smaller, .further: s.steadyZoom -= 0.1
            case .moreCurve, .lessCurve, .nextLayout: return
            }
            store.s = s.clamped
            return
        }
        if s.flatView {
            // 2D mode's only size is its scale; there is no distance or curve to change.
            switch a {
            case .bigger, .nearer: s.flatScale += 0.1
            case .smaller, .further: s.flatScale -= 0.1
            case .moreCurve, .lessCurve, .nextLayout: return
            }
            store.s = s.clamped
            return
        }
        switch a {
        case .bigger: s.widthDeg += 5
        case .smaller: s.widthDeg -= 5
        case .nearer: s.distance -= 0.2
        case .further: s.distance += 0.2
        case .moreCurve: s.curve += 0.25
        case .lessCurve: s.curve -= 0.25
        case .nextLayout:
            let choices = SpaceLayout.choices(count: max(state.virtualScreens, 1))
            if let i = choices.firstIndex(of: s.layout) {
                s.layout = choices[(i + 1) % choices.count]
            } else if let first = choices.first {
                s.layout = first
            }
        }
        store.s = s
    }

    /// Every control that turns Steady mode on or off comes here, and the choice is kept for the next start.
    /// Taps on the glasses (GlassesTaps): two recentre; three switch the view when `glassesTapsSwitchView` is on, the
    /// Mac's nearest to the Deck's switch between the Space and Steady mode: Steady mode on or off where the glasses
    /// have it, else Body Anchor and Smooth Follow in turn.
    private func glassesTapped(_ n: Int) {
        guard store.s.glassesTaps, headPose != nil else { return }
        if n == 3 && !store.s.glassesTapsSwitchView {
            plog("taps on the glasses: 3, switch view is off")
            return
        }
        plog("taps on the glasses: \(n), \(GlassesTaps.jobName(n))")
        if n == 2 {
            recentre()
        } else if n == 3 {
            if state.steadyAvailable && state.linkOpen && !store.s.flatView {
                setSteady(!state.steady)
            } else {
                var s = store.s
                s.headTracking = true
                s.trackingMode = s.trackingMode == .bodyAnchor ? .smoothFollow : .bodyAnchor
                plog("taps on the glasses: tracking mode \(s.trackingMode.rawValue)")
                store.s = s
            }
        }
    }

    func setSteady(_ on: Bool) {
        guard let settings, state.steadyAvailable else { return }
        // 2D mode and Steady mode are two different flat pictures: 2D mode has the view while it is on.
        if on, store.s.flatView { return }
        plog("Steady mode: asked \(on ? "on" : "off")")
        modeAskedAt = ProcessInfo.processInfo.systemUptime
        // A choice made while Steady mode was waiting to come back on replaces that.
        steadyPending.value = false
        if store.s.steadyOn != on { store.s.steadyOn = on }
        settings.setSteady(on)
    }

    func openTour() { tourWindow.show() }

    func openControlPanel() { controlPanel.show() }

    // MARK: launcher, Pocket mode, hands

    func toggleLauncher() {
        guard let screens = displays?.screens, !screens.isEmpty else { return }
        let id = screens[min(pointerScreen ?? 0, screens.count - 1)].id
        launcher.toggle(on: NSScreen.screens.first { $0.displayID == id })
    }

    /// Another computer's screen (Apollo or Sunshine there, with Moonlight here) on a floating screen of the glasses
    /// plugged into this Mac. Not for glasses on a phone: the phone opens its PC screens itself.
    func openPcScreen() {
        guard state.glassesName != nil, let screens = displays?.screens, !screens.isEmpty else {
            NSApp.activate(ignoringOtherApps: true)
            let a = NSAlert()
            a.messageText = String(localized: "No glasses are plugged into this Mac", comment: "Alert: PC screens need glasses plugged into the Mac.")
            a.informativeText = String(localized: "This shows another computer's screen in glasses plugged into this Mac. Plug your glasses into this Mac first.\n\nGlasses on your phone? Open PC screens from Pocket XR on the phone; to show this Mac there, use Show this Mac on your phone in this menu.", comment: "Alert: how to use PC screens.")
            a.addButton(withTitle: "OK")
            a.runModal()
            return
        }
        // The floating screen the launcher (or the pointer) is on first.
        pcScreens.openNext(screens: screens, preferred: min(pointerScreen ?? 0, screens.count - 1),
                           say: { [weak self] line in self?.launcher.say(line) },
                           done: { [weak self] in self?.launcher.close() })
    }

    @objc private func menuPcScreen() { openPcScreen() }

    func setPocketMode(_ on: Bool) {
        guard on != state.pocketMode else { return }
        // With no floating screen there is nowhere for the pointer to be.
        if on, displays == nil { return }
        plog("Pocket mode: \(on ? "on" : "off")")
        // The control panel is where it was when the Mac's screen comes back (it was found gone, 16 Nov 2026).
        if on { panelShownBeforePocket = controlPanel.isVisible }
        pocket.set(on)
        if !on, panelShownBeforePocket {
            plog("Pocket mode: the control panel was \(controlPanel.isVisible ? "still open" : "gone"), shown again")
            controlPanel.show()
        }
    }

    func setHands(_ on: Bool) {
        plog("hand tracking: asked \(on ? "on" : "off")")
        if on { hands.start() } else { hands.stop() }
    }

    @discardableResult
    func aimPointer(headYawDeg: Double, headPitchDeg: Double) -> Bool {
        // In Steady mode the glasses place the picture themselves, and the app does not know where it sits.
        guard !state.steady, let pose = headPose else { return false }
        let yp = pose.yawPitchDeg
        let head = Quat.aboutY(yp.yaw * .pi / 180) * Quat.aboutX(yp.pitch * .pi / 180)
        let ray = head * (Quat.aboutY(headYawDeg * .pi / 180) * Quat.aboutX(headPitchDeg * .pi / 180))
        guard let hit = LookTarget.hit(head: ray, panels: placements) else { return false }
        warpPointer(toScreen: hit.index, u: hit.u, v: hit.v)
        return true
    }

    @discardableResult
    func placePointer(u: Double, v: Double) -> Bool {
        guard let screens = displays?.screens, !screens.isEmpty else { return false }
        var index = min(pointerScreen ?? 0, screens.count - 1)
        if !state.steady, let pose = headPose {
            let yp = pose.yawPitchDeg
            let head = Quat.aboutY(yp.yaw * .pi / 180) * Quat.aboutX(yp.pitch * .pi / 180)
            if let hit = LookTarget.hit(head: head, panels: placements), hit.index < screens.count { index = hit.index }
        }
        warpPointer(toScreen: index, u: min(max(u, 0.002), 0.998), v: min(max(v, 0.002), 0.998))
        return true
    }

    func pointerButton(down: Bool) {
        guard AXIsProcessTrusted(), let at = CGEvent(source: nil)?.location else { return }
        let e = CGEvent(mouseEventSource: nil, mouseType: down ? .leftMouseDown : .leftMouseUp, mouseCursorPosition: at, mouseButton: .left)
        e?.post(tap: .cghidEventTap)
    }

    func pointerScroll(dx: Double, dy: Double) {
        guard AXIsProcessTrusted() else { return }
        let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(dy.rounded()), wheel2: Int32(dx.rounded()), wheel3: 0)
        e?.post(tap: .cghidEventTap)
    }

    func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func nudgeSpace(yawDeg: Double, pitchDeg: Double) {
        guard !state.steady else { return }
        var s = store.s
        s.offsetYawDeg += yawDeg
        s.offsetPitchDeg += pitchDeg
        store.s = s.clamped
    }

    func nudgeScreen(_ index: Int, yawDeg: Double, pitchDeg: Double) {
        guard !state.steady else { return }
        var s = store.s
        s.moveScreen(index, yawDeg: yawDeg, pitchDeg: pitchDeg)
        store.s = s
    }

    func resetScreenMoves() {
        var s = store.s
        s.screenYawDeg = []
        s.screenPitchDeg = []
        store.s = s
    }

    func movePointer(toScreen index: Int?) {
        if let index {
            warpPointer(toScreen: index, u: 0.5, v: 0.5)
            showLocator(index)
        } else if let own = NSScreen.own?.displayID {
            let b = CGDisplayBounds(own)
            CGWarpMouseCursorPosition(CGPoint(x: b.midX, y: b.midY))
            CGAssociateMouseAndMouseCursorPosition(1)
        }
    }

    /// Every display as macOS has it now, for the control panel's map.
    private func publishDisplayTiles() {
        var tiles = [DisplayTile]()
        if let screens = displays?.screens, !screens.isEmpty {
            if let own = NSScreen.own?.displayID {
                tiles.append(DisplayTile(id: -1, title: String(localized: "This Mac", comment: "Control panel: the Mac's own screen."), frame: CGDisplayBounds(own)))
            }
            for (i, s) in screens.enumerated() {
                tiles.append(DisplayTile(id: i, title: String.localizedStringWithFormat(String(localized: "Screen %lld", comment: "Control panel: a floating screen by number."), i + 1), frame: CGDisplayBounds(s.id)))
            }
        }
        if tiles != state.displayTiles { state.displayTiles = tiles }
        if state.pointerScreen != pointerScreen { state.pointerScreen = pointerScreen }
    }

    private func keepWindowsOnOwnScreen() {
        controlPanel.keepOnOwnScreen()
        tourWindow.keepOnOwnScreen()
        settingsWindow.keepOnOwnScreen()
    }

    func openSettings() { settingsWindow.show() }

    func sendLogs() { SendLogs.run() }

    func saveGlassesReport() {
        let usb = UsbDevices.list()
        let shown = NSScreen.screens.map { s -> String in
            let scale = s.backingScaleFactor
            return "\(s.localizedName): \(Int(s.frame.width * scale)) x \(Int(s.frame.height * scale)), \(s.maximumFramesPerSecond) Hz"
        }
        var tracking = "\(state.imuHz) reports a second via \(imu?.connectedVia ?? hidImu?.connectedVia ?? "nothing"), bias \(state.biasReady ? "learnt" : "learning")"
        // Why none come, when the HID stream is the link (the reader's own words), and Input Monitoring.
        if state.imuHz == 0, let h = hidImu {
            tracking += ". USB HID: \(h.status). Input Monitoring: \(HidImuReader.inputMonitoring())"
        }
        if let line = hidDiagnostics() {
            tracking += ". Diagnostics: \(line)"
            plog("glasses report: hid imu: \(line)")
        } else if state.imuHz == 0, glasses?.hidImu == true, !store.s.hidTracking {
            tracking += ". USB HID head tracking is off in Settings"
        }
        let text = GlassesReport.text(
            appVersion: state.version, system: ProcessInfo.processInfo.operatingSystemVersionString, glasses: glasses,
            usb: usb, links: GlassesNet.routes().map(\.description), displays: shown,
            state: settings == nil ? nil : settingsState, trackingLine: tracking,
            tuning: glasses.map { store.s.imuTuning(for: $0.key) })
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        let file = folder.appendingPathComponent("Pocket XR glasses report \(stamp).txt")
        do {
            try text.write(to: file, atomically: true, encoding: .utf8)
            plog("glasses report: saved")
            NSWorkspace.shared.activateFileViewerSelecting([file])
        } catch {
            plog("glasses report: not saved: \(error.localizedDescription)")
        }
    }

    func exportSettings() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Pocket XR settings.json"
        panel.canCreateDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try store.exported().write(to: url) } catch { plog("settings: not saved to a file: \(error.localizedDescription)") }
    }

    func importSettings() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        if !store.restore(from: data) {
            let a = NSAlert()
            a.messageText = String(localized: "That is not a Pocket XR settings file.", comment: "Alert: the chosen file is not a settings file.")
            a.runModal()
        }
    }

    func requestScreenRecording() {
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
    }

    func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func openDisplaySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func restartApp() {
        plog("restart asked")
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        // The new copy turns Steady mode back on from the saved choice; Steady mode on now is kept there too.
        if state.steady, !store.s.steadyOn { store.s.steadyOn = true }
        leave { [weak self] in self?.relaunch() }
    }

    func quit() {
        plog("quit")
        leave { NSApp.terminate(nil) }
    }

    /// Stops drawing, puts the glasses back as they were, then calls [then] on the main thread (within 20 s at most).
    private func leave(then: @escaping @MainActor () -> Void) {
        guard !quitting else { return }
        quitting = true
        // Nothing of Pocket XR's is left over the Mac's screen, and the camera is let go.
        pocket.set(false)
        launcher.close()
        pcScreens.closeAll()
        host.stop()
        hands.stop()
        state.statusLine = String(localized: "Putting the glasses back…", comment: "Menu status: restoring the glasses' settings while quitting.")
        updateMenu()
        captures.forEach { $0.stop() }
        ownCapture?.stop()
        windowDepth.stop()
        window?.shut()
        stopTracking()
        var done = false
        let finish: @MainActor () -> Void = {
            guard !done else { return }
            done = true
            then()
        }
        guard let s = settings else { finish(); return }
        s.restore { DispatchQueue.main.async { MainActor.assumeIsolated { finish() } } }
        // Never hang on glasses that stopped answering. Leaving Steady mode takes more steps, so it gets longer.
        DispatchQueue.main.asyncAfter(deadline: .now() + (state.steady ? 30 : 20)) { MainActor.assumeIsolated { finish() } }
    }

    /// Starts a new copy of Pocket XR once this one has quit. 0.5.24 (issue #33, a 2019 Intel MacBook Pro: after a
    /// restart for Text size the screens were clipped and the head was not followed): the new copy was opened before
    /// this one quit, so for a moment both ran. The new one made its virtual displays while this one's were still
    /// there (capture can then pick the wrong display, FB17797423 in VirtualDisplays) and reached for the glasses'
    /// head tracking while this one still held it. A small shell now waits for this process to be gone (30 s at
    /// most) and opens the new copy after it.
    private func relaunch() {
        quitting = true
        pcScreens.closeAll()
        stopTracking()
        settings?.stop()
        let pid = ProcessInfo.processInfo.processIdentifier
        let wait = Process()
        wait.executableURL = URL(fileURLWithPath: "/bin/sh")
        // The app's path goes in as an argument, never into the script text.
        wait.arguments = ["-c", "i=0; while kill -0 \"$1\" 2>/dev/null && [ $i -lt 150 ]; do sleep 0.2; i=$((i+1)); done; "
                          + "sleep 0.5; /usr/bin/open -n \"$2\"", "pocket-xr-restart", String(pid), Bundle.main.bundleURL.path]
        do {
            try wait.run()
            plog("restart: the new copy opens once this one (pid \(pid)) has quit")
        } catch {
            plog("restart: could not wait for this copy to quit (\(error.localizedDescription)); opening the new copy now")
            let open = Process()
            open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            open.arguments = ["-n", Bundle.main.bundleURL.path]
            try? open.run()
        }
        NSApp.terminate(nil)
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            plog("open at login: \(on ? "on" : "off")")
        } catch {
            plog("open at login: macOS refused: \(error.localizedDescription)")
        }
    }

    // MARK: shortcuts

    private func registerShortcuts() {
        hotKeys.removeAll()
        var taken = Set<String>()
        if store.s.shortcuts, !shortcutsPaused {
            for sc in Shortcut.all {
                let id = sc.id
                if let k = HotKey(keyCode: sc.keyCode, modifiers: sc.modifiers, action: { [weak self] in
                    Task { @MainActor in self?.shortcut(id) }
                }) {
                    hotKeys.append(k)
                } else {
                    plog("shortcut \(sc.keys) (\(sc.title)): macOS would not register it")
                    taken.insert(id)
                }
            }
        }
        if !shortcutsPaused, taken != state.shortcutsTaken { state.shortcutsTaken = taken }
    }

    /// True while Settings is waiting for new keys: every shortcut is let go meanwhile.
    private var shortcutsPaused = false

    func pauseShortcuts(_ paused: Bool) {
        guard paused != shortcutsPaused else { return }
        shortcutsPaused = paused
        registerShortcuts()
    }

    func changeShortcut(id: String, keyCode: UInt32, modifiers: UInt32, label: String) -> String? {
        guard let sc = Shortcut.all.first(where: { $0.id == id }) else { return nil }
        guard modifiers & (Shortcut.control | Shortcut.option | Shortcut.command) != 0 else {
            return String(localized: "Use Control, Option or Command with it.", comment: "Settings > Shortcuts: a shortcut needs a modifier.")
        }
        if let clash = Shortcut.all.first(where: { $0.id != id && $0.keyCode == keyCode && $0.modifiers == modifiers }) {
            return String.localizedStringWithFormat(
                String(localized: "%1$@ is already %2$@.", comment: "Settings > Shortcuts: the keys are already used."),
                label,
                clash.title
            )
        }
        // Pocket XR's own keys are let go first, so a refusal here is someone else's. The test key goes as soon as it
        // is made (HotKey lets go of its keys when it goes).
        hotKeys.removeAll()
        let free: Bool = HotKey(keyCode: keyCode, modifiers: modifiers, action: {}) != nil
        if !free {
            registerShortcuts()
            return String.localizedStringWithFormat(
                String(localized: "macOS would not give Pocket XR %@: another app may use it. Choose other keys.", comment: "Settings > Shortcuts: macOS refused the keys."),
                label
            )
        }
        let usual: Bool = keyCode == sc.usualKeyCode && modifiers == (Shortcut.control | Shortcut.option)
        ShortcutChoices.set(id, usual ? nil : ShortcutChoice(keyCode: keyCode, modifiers: modifiers, label: label))
        plog("shortcut \(sc.title): now \(label)")
        registerShortcuts()
        state.shortcutsVersion += 1
        updateMenu()
        return nil
    }

    func resetShortcut(_ id: String?) {
        if let id {
            ShortcutChoices.set(id, nil)
        } else {
            ShortcutChoices.resetAll()
        }
        plog("shortcut \(id ?? "every one"): back to the usual keys")
        registerShortcuts()
        state.shortcutsVersion += 1
        updateMenu()
    }

    private func shortcut(_ id: String) {
        switch id {
        case "recentre": recentre()
        case "steady": setSteady(!state.steady)
        case "launcher": toggleLauncher()
        case "pocket": setPocketMode(!state.pocketMode)
        case "hands": setHands(!state.handsRunning)
        case "bigger": adjust(.bigger)
        case "smaller": adjust(.smaller)
        case "nearer": adjust(.nearer)
        case "further": adjust(.further)
        case "moreCurve": adjust(.moreCurve)
        case "lessCurve": adjust(.lessCurve)
        case "layout": adjust(.nextLayout)
        case "depth": store.s.want3D.toggle()
        case "pointer": pointerToLookedScreen()
        default: break
        }
    }

    // MARK: menu

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "visionpro", accessibilityDescription: "Pocket XR")
            ?? NSImage(systemSymbolName: "eyeglasses", accessibilityDescription: "Pocket XR")
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        updateMenu()
    }

    func menuWillOpen(_ menu: NSMenu) {
        updateStatus()
        updateMenu()
    }

    private func item(_ title: String, _ action: Selector?, key: String = "", on: Bool? = nil, enabled: Bool = true) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        i.isEnabled = enabled && action != nil
        if let on { i.state = on ? .on : .off }
        return i
    }

    private func shortcutHint(_ id: String) -> String {
        guard store.s.shortcuts, let s = Shortcut.all.first(where: { $0.id == id }) else { return "" }
        return "   \(s.keys)"
    }

    private func updateMenu() {
        menu.removeAllItems()
        let s = store.s
        let status = NSMenuItem(title: state.statusLine, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        if state.needsRestart {
            menu.addItem(item(String(localized: "Restart Pocket XR for the new screens", comment: "Menu: restarts Pocket XR after a screen count change."), #selector(menuRestart)))
        }
        menu.addItem(item(String(localized: "Open the control panel", comment: "Menu: opens the control panel."), #selector(menuPanel)))
        menu.addItem(item(String(localized: "Launcher", comment: "Menu: opens the launcher.") + shortcutHint("launcher"), #selector(menuLauncher), on: state.launcherOpen, enabled: state.virtualScreens > 0))
        menu.addItem(item(String(localized: "Show another computer in these glasses", comment: "Menu: opens a PC screen from another computer."), #selector(menuPcScreen)))
        let pcNote = NSMenuItem(title: state.glassesName == nil
            ? String(localized: "    No glasses are plugged into this Mac. Glasses on a phone open PC screens from the phone.", comment: "Menu: PC screens with no glasses plugged into the Mac.")
            : String(localized: "    For the glasses plugged into this Mac. Glasses on a phone open PC screens from the phone.", comment: "Menu: PC screens with glasses plugged into the Mac."),
            action: nil, keyEquivalent: "")
        pcNote.isEnabled = false
        menu.addItem(pcNote)
        let phone = NSMenuItem(title: String(localized: "Show this Mac on your phone", comment: "Menu: phone hosting submenu."), action: nil, keyEquivalent: "")
        let phoneMenu = NSMenu()
        phoneMenu.addItem(item(String(localized: "On: your phone can show this Mac's screens", comment: "Menu: the phone host is on."), #selector(menuHost), on: host.isOn))
        phoneMenu.addItem(item(String(localized: "Permissions it needs…", comment: "Menu: permissions for phone hosting."), #selector(menuHostPermissions)))
        phoneMenu.addItem(item(String(localized: "Forget phones", comment: "Menu: forget paired phones."), #selector(menuHostForget), enabled: host.isOn))
        if host.isOn {
            let wake = NSMenuItem(title: host.networkWake.localizedHint, action: nil, keyEquivalent: "")
            wake.isEnabled = false
            phoneMenu.addItem(wake)
        }
        phoneMenu.addItem(item(String(localized: "Stay awake on the power adapter (the screen may sleep)", comment: "Menu: stay awake on the power adapter."), #selector(menuStayAwake),
                               on: s.stayAwakeOnAdapter))
        if HostService.oldHelperRunning {
            phoneMenu.addItem(.separator())
            phoneMenu.addItem(item(String(localized: "Quit the old Pocket XR PC helper (Pocket XR does its job now)…", comment: "Menu: quit the old PC helper."), #selector(menuHostMoveOver)))
        }
        phone.submenu = phoneMenu
        menu.addItem(phone)
        menu.addItem(item(String(localized: "Pocket mode", comment: "Menu: Pocket mode.") + shortcutHint("pocket"), #selector(menuPocket), on: state.pocketMode, enabled: state.virtualScreens > 0))
        menu.addItem(item(String(localized: "Hand tracking", comment: "Menu: hand tracking.") + shortcutHint("hands"), #selector(menuHands), on: state.handsRunning))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Recentre", comment: "Menu: recentre the screens.") + shortcutHint("recentre"), #selector(menuRecentre)))
        menu.addItem(item(String(localized: "Steady mode", comment: "Menu: Steady mode.") + shortcutHint("steady"), #selector(menuSteady), on: state.steady, enabled: state.steadyAvailable && state.linkOpen && !s.flatView))
        menu.addItem(item(String(localized: "3D side by side", comment: "Menu: 3D side by side.") + shortcutHint("depth"), #selector(menu3D), on: s.want3D && !s.flatView, enabled: !s.flatView))
        menu.addItem(item(String(localized: "2D mode", comment: "Menu: flat 2D view."), #selector(menuFlat), on: s.flatView, enabled: state.virtualScreens > 0))
        menu.addItem(.separator())

        let layout = NSMenuItem(title: String(localized: "Layout", comment: "Menu: layout submenu."), action: nil, keyEquivalent: "")
        let layoutMenu = NSMenu()
        let count = max(state.virtualScreens, s.screens)
        for l in SpaceLayout.choices(count: count) {
            let i = item(SpaceLayoutText.title(l, count: count), #selector(menuLayout(_:)), on: l == s.layout)
            i.representedObject = l.rawValue
            layoutMenu.addItem(i)
        }
        layout.submenu = layoutMenu
        layout.isEnabled = !s.flatView
        menu.addItem(layout)
        menu.addItem(item(String(localized: "Bigger", comment: "Menu: bigger screens.") + shortcutHint("bigger"), #selector(menuBigger)))
        menu.addItem(item(String(localized: "Smaller", comment: "Menu: smaller screens.") + shortcutHint("smaller"), #selector(menuSmaller)))
        menu.addItem(item(String(localized: "Nearer", comment: "Menu: nearer screens.") + shortcutHint("nearer"), #selector(menuNearer)))
        menu.addItem(item(String(localized: "Further", comment: "Menu: further screens.") + shortcutHint("further"), #selector(menuFurther)))
        menu.addItem(item(String(localized: "More curve", comment: "Menu: more curve.") + shortcutHint("moreCurve"), #selector(menuMoreCurve)))
        menu.addItem(item(String(localized: "Less curve", comment: "Menu: less curve.") + shortcutHint("lessCurve"), #selector(menuLessCurve)))

        let tracking = NSMenuItem(title: String(localized: "Tracking", comment: "Menu: tracking submenu."), action: nil, keyEquivalent: "")
        let trackingMenu = NSMenu()
        for m in TrackingMode.allCases {
            let i = item(m.localizedTitle, #selector(menuTracking(_:)), on: s.headTracking && m == s.trackingMode)
            i.representedObject = m.rawValue
            trackingMenu.addItem(i)
        }
        trackingMenu.addItem(.separator())
        trackingMenu.addItem(item(String(localized: "Head tracking", comment: "Menu: head tracking switch."), #selector(menuHeadTracking), on: s.headTracking))
        tracking.submenu = trackingMenu
        menu.addItem(tracking)

        let screens = NSMenuItem(title: String(localized: "Screens", comment: "Menu: screens submenu."), action: nil, keyEquivalent: "")
        let screensMenu = NSMenu()
        for n in SpaceSettings.screensRange {
            let i = item("\(n)", #selector(menuScreens(_:)), on: n == s.screens)
            i.tag = n
            screensMenu.addItem(i)
        }
        screens.submenu = screensMenu
        menu.addItem(screens)

        menu.addItem(.separator())
        menu.addItem(item(String(localized: L10n.menuSettings), #selector(menuSettings), key: ","))
        menu.addItem(item(String(localized: L10n.menuTour), #selector(menuTour)))
        menu.addItem(item(String(localized: "Send logs to Mike", comment: "Menu item that opens an email with the log."), #selector(menuSendLogs)))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: L10n.menuQuit), #selector(menuQuit), key: "q"))
    }

    @objc private func menuPanel() { openControlPanel() }
    @objc private func menuLauncher() { toggleLauncher() }
    @objc private func menuPocket() { setPocketMode(!state.pocketMode) }
    @objc private func menuHands() { setHands(!state.handsRunning) }
    @objc private func menuRecentre() { recentre() }

    /// The glowing tab on the edge of the Mac's screen that the floating screens lie beyond, until the pointer has
    /// been across once this session.
    private func updateEdgeHint() {
        let tiles = state.displayTiles
        guard !state.pointerVisitedScreen, let own = tiles.first(where: { $0.isOwn }),
              let first = tiles.first(where: { !$0.isOwn && $0.frame.minX >= own.frame.maxX - 1 && $0.frame.minY < own.frame.maxY && $0.frame.maxY > own.frame.minY }),
              let screen = NSScreen.own else {
            edgeHint?.close()
            edgeHint = nil
            return
        }
        _ = first
        if edgeHint == nil { edgeHint = EdgeHint() }
        edgeHint?.show(onRightEdgeOf: screen)
    }
    @objc private func menuSteady() { setSteady(!state.steady) }
    @objc private func menu3D() { store.s.want3D.toggle() }
    @objc private func menuFlat() { store.s.flatView.toggle() }
    @objc private func menuBigger() { adjust(.bigger) }
    @objc private func menuSmaller() { adjust(.smaller) }
    @objc private func menuNearer() { adjust(.nearer) }
    @objc private func menuFurther() { adjust(.further) }
    @objc private func menuMoreCurve() { adjust(.moreCurve) }
    @objc private func menuLessCurve() { adjust(.lessCurve) }
    @objc private func menuHeadTracking() { store.s.headTracking.toggle() }
    @objc private func menuSettings() { openSettings() }
    @objc private func menuTour() { openTour() }
    @objc private func menuSendLogs() { sendLogs() }
    @objc private func menuRestart() { restartApp() }
    @objc private func menuQuit() { quit() }
    @objc private func menuHost() {
        if host.isOn { host.stop() } else { host.start() }
        UserDefaults.standard.set(host.isOn, forKey: Self.hostKey)
    }
    @objc private func menuStayAwake() { store.s.stayAwakeOnAdapter.toggle() }
    @objc private func menuHostPermissions() { HostHelper.openPermissions() }
    @objc private func menuHostForget() { host.forgetPhones() }
    @objc private func menuHostMoveOver() { HostService.offerMoveOver() }

    @objc private func menuLayout(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let l = ArrangeLayout(rawValue: raw) else { return }
        store.s.layout = l
    }

    @objc private func menuTracking(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let m = TrackingMode(rawValue: raw) else { return }
        var s = store.s
        s.headTracking = true
        s.trackingMode = m
        store.s = s
    }

    @objc private func menuScreens(_ sender: NSMenuItem) {
        store.s.screens = sender.tag
    }

    // MARK: status

    private func updateStatus() {
        guard !quitting else { return }
        let line: String
        if let name = state.glassesName {
            var parts = [name]
            if window == nil {
                parts.append(String(localized: "waiting for its display", comment: "Menu status: the glasses' display is not ready."))
            } else {
                if !state.screenRecordingAllowed {
                    parts.append(String(localized: "allow Screen Recording to see your screens", comment: "Menu status: Screen Recording is needed."))
                } else if state.steady {
                    parts.append(String(localized: "Steady mode", comment: "Menu status: Steady mode is on."))
                } else if store.s.flatView {
                    parts.append(String(localized: "2D mode", comment: "Menu status: 2D mode is on."))
                } else if state.trackingOn {
                    parts.append(String(localized: "head tracking on", comment: "Menu status: head tracking is on."))
                } else if headPose != nil {
                    parts.append(String(localized: "head tracking starting", comment: "Menu status: head tracking is starting."))
                }
                if state.stereo && !state.steady && !store.s.flatView { parts.append("3D") }
                parts.append("\(Int(state.fps.rounded())) fps")
            }
            if state.busy { parts.append(String(localized: "changing settings…", comment: "Menu status: the glasses' settings are changing.")) }
            line = parts.joined(separator: " · ")
        } else {
            line = String(localized: L10n.statusPlugInGlasses)
        }
        if line != state.statusLine { state.statusLine = line }
    }
}

/// A yes or no read on the main thread and the settings thread.
final class SteadyPending: @unchecked Sendable {
    private let lock = NSLock()
    private var on = false

    var value: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return on
        }
        set {
            lock.lock()
            on = newValue
            lock.unlock()
        }
    }
}
