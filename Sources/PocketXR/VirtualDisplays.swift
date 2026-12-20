import AppKit
import CoreGraphics
import CVirtualDisplay
import PocketXRCore

/// The screens the Mac's apps live on while Pocket XR runs: 1 to 6 virtual displays (ScreenLimit.most), each at the
/// size Screen ratio gives it (1920x1080 for 16:9, 3840x1080 for 32:9, and so on; 1440x810 with Readability on), at
/// the glasses' fastest rate up to 120 Hz.
///
/// Every use of CoreGraphics' private virtual display classes is here. They are made once per session and never
/// added or removed while capture runs: Apple bug FB17797423 makes a new capture stream pick the wrong display after a
/// virtual display comes back. When this object goes away, so do the displays, and macOS moves their windows back to
/// the Mac's own screen.
final class VirtualDisplays {
    /// The maker number every floating screen carries, so they can be told apart from real displays.
    static let vendor: UInt32 = 0x5058
    struct Screen {
        let display: CGVirtualDisplay
        let id: CGDirectDisplayID
        /// Its size in points as asked. What macOS really made is read later ([size], [pixels]): straight after
        /// apply() its mode reads 1x1 (seen on the Intel Air, 11 Dec 2026).
        let width: Int
        let height: Int
        /// Whether HiDPI was asked for it: its pixels are then read from its mode (see [pixels]).
        let hiDPIAsked: Bool
    }

    private(set) var screens = [Screen]()
    /// When the displays were made, and an arrangement waiting until they can be placed (see [arrange]).
    private let madeAt = ProcessInfo.processInfo.systemUptime
    private var arrangeLater: DispatchWorkItem?
    /// How long new displays are left before they are arranged.
    private static let settleS = 3.0
    private let queue = DispatchQueue(label: "Pocket XR virtual displays")

    /// Whether the display arrangement is in Pocket mode: the Mac's own screens mirror the first floating screen and
    /// are no longer a desktop of their own (see [setPocket]).
    private var pocket = false
    /// What each of the Mac's own screens was before Pocket mode mirrored it, so leaving Pocket mode puts its mode,
    /// place and mirroring back as they were.
    private struct OwnBefore {
        let id: CGDirectDisplayID
        let builtIn: Bool
        let mode: CGDisplayMode?
        let origin: CGPoint
        let mirrorsOf: CGDirectDisplayID
    }
    private var ownBefore = [OwnBefore]()
    /// The Mac's own displays Pocket XR has turned off for Pocket mode. A display turned off vanishes from the online
    /// list, so these saved IDs are the only way to turn it back on.
    private var disabledOwn = Set<CGDirectDisplayID>()
    /// How many times turning each display back on was tried (for dropping an external monitor gone while off).
    private var enableAttempts = [CGDirectDisplayID: Int]()
    /// Waits for Pocket XR to end and turns disabledOwn back on if this process dies without restoring them.
    private var watchdog: Process?
    /// True while a display turned off for Pocket mode (or its saved state) still needs to be restored.
    var needsDisplayRestore: Bool { !disabledOwn.isEmpty || !ownBefore.isEmpty }

    /// Makes [count] displays of [width]x[height]. Logs and returns fewer if macOS refuses.
    init(count: Int, width: Int = 1920, height: Int = 1080, hiDPI: Bool = false, hz: Int = 60) {
        for i in 0..<count {
            let d = CGVirtualDisplayDescriptor()
            d.queue = queue
            d.name = count == 1 ? "Pocket XR" : "Pocket XR \(i + 1)"
            // HiDPI needs a backing twice the size.
            d.maxPixelsWide = UInt32(width * (hiDPI ? 2 : 1))
            d.maxPixelsHigh = UInt32(height * (hiDPI ? 2 : 1))
            // About a 27 inch screen wide at 1920 points, so macOS picks sensible text sizes. The height follows the
            // shape, so the pixels stay square: a 32:9 screen is 600 x 168.75 mm.
            d.sizeInMillimeters = CGSize(width: 600, height: 600 * CGFloat(height) / CGFloat(width))
            d.vendorID = Self.vendor // "PX"
            d.productID = 0x0100 + UInt32(i)
            d.serialNum = 0x0001 + UInt32(i)
            d.terminationHandler = { _, _ in plog("virtual display \(i + 1): ended by macOS") }
            guard let display = CGVirtualDisplay(descriptor: d) else {
                plog("virtual display \(i + 1): macOS would not make it")
                continue
            }
            let s = CGVirtualDisplaySettings()
            s.hiDPI = hiDPI ? 1 : 0
            // Its mode at the glasses' own rate (StereoMode.screensHz), and 60 Hz as well should macOS refuse the faster one.
            var modes = [CGVirtualDisplayMode(width: UInt(width), height: UInt(height), refreshRate: CGFloat(hz))]
            if hz != 60 { modes.append(CGVirtualDisplayMode(width: UInt(width), height: UInt(height), refreshRate: 60)) }
            s.modes = modes
            guard display.apply(s) else {
                plog("virtual display \(i + 1): its \(width)x\(height) mode was refused")
                continue
            }
            screens.append(Screen(display: display, id: display.displayID, width: width, height: height, hiDPIAsked: hiDPI))
            plog("virtual display \(i + 1): id \(display.displayID), \(width)x\(height)\(hiDPI ? " HiDPI" : "") at \(hz) Hz asked")
        }
    }

    /// [screen]'s mode as macOS has made it, or nil while it is not ready: straight after apply() it reads 1x1.
    private func realMode(_ screen: Screen) -> CGDisplayMode? {
        guard let m = CGDisplayCopyDisplayMode(screen.id), m.width >= 16, m.height >= 16, m.pixelWidth >= 16, m.pixelHeight >= 16
        else { return nil }
        return m
    }

    /// [screen]'s size in points as macOS made it, else as asked. 0.5.24 (issue #33): the layout goes by this.
    func size(of screen: Screen) -> (width: Int, height: Int) {
        guard let m = realMode(screen) else { return (screen.width, screen.height) }
        return (m.width, m.height)
    }

    /// The pixels [screen]'s pictures are captured at: its mode's own pixels, so a display macOS made without HiDPI
    /// (or at another size) is captured as it is. Until 0.5.24 the capture asked for twice the asked size whenever
    /// HiDPI was asked for, whatever macOS did. Logs what was asked and what macOS gave.
    func pixels(of screen: Screen) -> (width: Int, height: Int) {
        let scale = screen.hiDPIAsked ? 2 : 1
        guard let m = realMode(screen) else {
            plog("virtual display \(screen.id): mode not ready, captured at the asked \(screen.width * scale)x\(screen.height * scale)")
            return (screen.width * scale, screen.height * scale)
        }
        let refused = screen.hiDPIAsked && m.pixelWidth < m.width * 2
        let other = m.width != screen.width || m.height != screen.height
        plog("virtual display \(screen.id): asked \(screen.width)x\(screen.height)\(screen.hiDPIAsked ? " HiDPI" : ""), macOS gave "
             + "\(m.width)x\(m.height) points, \(m.pixelWidth)x\(m.pixelHeight) pixels"
             + (refused ? ", HiDPI refused" : "") + (other ? ", not the size asked" : ""))
        return (m.pixelWidth, m.pixelHeight)
    }

    /// Turns Pocket mode's display arrangement on or off. While on, the Mac's own screens mirror the first floating
    /// screen, so they are only copies of the desktop, and are then turned off completely; the floating screens take
    /// the desktop from the origin. While off, the Mac's screens are turned back on and get their own modes, places
    /// and mirroring back, and the floating screens go beside them again. False when Pocket mode could not be put on
    /// or the Mac's screens could not all be turned back on yet.
    @discardableResult
    func setPocket(_ on: Bool, glasses: CGDirectDisplayID?, panels: [PanelPlacement]) -> Bool {
        guard !screens.isEmpty else { return false }
        if on {
            if pocket { return arrange(glasses: glasses, panels: panels) }
            pocket = true
            arrangeLater?.cancel()
            arrangeLater = nil
            let ok = arrange(glasses: glasses, panels: panels)
            if !ok {
                // Nothing was changed: do not leave the displays in Pocket mode's arrangement.
                pocket = false
                ownBefore.removeAll()
                return false
            }
            return true
        }
        let wasPocket = pocket
        pocket = false
        if wasPocket {
            arrangeLater?.cancel()
            arrangeLater = nil
        }
        let restored = enableOwnScreensIfNeeded()
        let ok = arrange(glasses: glasses, panels: panels)
        return ok && restored
    }

    /// Puts the floating displays in their places and the glasses' display corner to corner with the far end. Outside
    /// Pocket mode the Mac's own screen is the desktop at 0,0 with the floating screens to its right, laid out as
    /// they look in the glasses ([panels], see DisplayGrid). In Pocket mode the Mac's own screens mirror the first
    /// floating screen and are turned off, and the floating screens start at the origin. Does nothing when everything
    /// is already there.
    @discardableResult
    func arrange(glasses: CGDirectDisplayID?, panels: [PanelPlacement]) -> Bool {
        guard !screens.isEmpty else { return false }
        // 0.5.24 (Mike, 11 Dec 2026: 5-6 blinks on a plug-in): arranged in their first moments, macOS had not placed
        // the new displays yet. They came out overlapping (1440,-1 and 1439,-2), often without the glasses, and a
        // second pass a few seconds later was always needed: one display change (a blink) more. The latest
        // arrangement asked in that time is done once, when they have settled.
        arrangeLater?.cancel()
        arrangeLater = nil
        let wait = madeAt + Self.settleS - ProcessInfo.processInfo.systemUptime
        if wait > 0 {
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.arrangeLater = nil
                // The glasses' display as it is then: it can have changed (a 3D switch re-plugs it).
                let now = MainActor.assumeIsolated { NSScreen.glasses?.displayID }
                _ = self.arrange(glasses: now ?? glasses, panels: panels)
            }
            arrangeLater = work
            DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
            return true
        }

        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var n: UInt32 = 0
        CGGetOnlineDisplayList(32, &ids, &n)
        let online = Array(ids.prefix(Int(n)))
        let ours = Set(screens.map(\.id))
        let glassesID = glasses ?? MainActor.assumeIsolated { NSScreen.glasses?.displayID }
        let glassesScreens = Set(MainActor.assumeIsolated { NSScreen.screens.filter { $0.isGlassesScreen }.compactMap(\.displayID) })
        // The Mac's own screens: not the glasses, not Pocket XR's floating screens and not the PC screens host's own
        // virtual displays, which carry the same maker number and are deliberately left out of Pocket mode.
        let ownIDs = online.filter { id in
            !ours.contains(id) && id != glassesID && !glassesScreens.contains(id) && CGDisplayVendorNumber(id) != Self.vendor
        }
        let anchorOwn: CGDirectDisplayID? = ownIDs.first(where: { CGDisplayIsBuiltin($0) != 0 }) ?? ownIDs.first
        let main = CGMainDisplayID()
        let anchor: CGDirectDisplayID? = anchorOwn ?? (!ours.contains(main) && main != glassesID ? main : nil)
        let ownWidth = anchor.map { Int(CGDisplayBounds($0).width) } ?? 0
        let sizes = screens.map { size(of: $0) }
        let floating = zip(screens, sizes).map { screen, size in
            PocketDisplays.Floating(id: screen.id, width: size.width, height: size.height)
        }
        let plan = PocketDisplays.plan(floating: floating, hasGlasses: glassesID != nil, panels: panels, pocket: pocket,
                                       ownWidth: ownWidth)
        var wanted: [(id: CGDirectDisplayID, x: Int, y: Int)] = plan.floating.map { ($0.id, $0.x, $0.y) }
        // The Mac's screen at 0,0 is also the main display again: the menu bar and new windows stay on it.
        if !pocket, let anchor { wanted.insert((id: anchor, x: 0, y: 0), at: 0) }

        // Before mirroring them in Pocket mode, remember the Mac's own screens as they are now. A screen plugged in
        // while Pocket mode is on is remembered before it is mirrored too.
        if pocket {
            for id in ownIDs where !ownBefore.contains(where: { $0.id == id }) {
                ownBefore.append(OwnBefore(id: id, builtIn: CGDisplayIsBuiltin(id) != 0, mode: CGDisplayCopyDisplayMode(id),
                                           origin: CGDisplayBounds(id).origin, mirrorsOf: CGDisplayMirrorsDisplay(id)))
            }
        } else {
            // A screen that went away while Pocket mode was on has nothing to restore; one still turned off keeps its
            // saved state until it comes back.
            ownBefore.removeAll { !online.contains($0.id) && !disabledOwn.contains($0.id) }
        }
        let restorePending = !pocket && ownBefore.contains { !disabledOwn.contains($0.id) }

        let there = wanted.allSatisfy { w in
            let b = CGDisplayBounds(w.id)
            return Int(b.minX) == w.x && Int(b.minY) == w.y
        }
        var inPlace = there
        if inPlace, let g = glassesID, let corner = plan.glasses {
            let b = CGDisplayBounds(g)
            inPlace = Int(b.minX) == corner.x && Int(b.minY) == corner.y
        }
        if inPlace {
            if pocket {
                if let master = plan.mirrorMaster {
                    inPlace = ownIDs.allSatisfy { CGDisplayMirrorsDisplay($0) == master }
                } else {
                    inPlace = false
                }
            } else if restorePending {
                inPlace = false
            }
        }
        if inPlace {
            if pocket, let master = plan.mirrorMaster {
                turnOffOwnScreens(ownIDs, master: master)
            }
            return true
        }

        // A new display can take a moment before macOS lets it be moved.
        Thread.sleep(forTimeInterval: 0.5)
        var configRef: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configRef) == .success, let config = configRef else {
            plog("virtual displays: could not start arranging")
            return false
        }
        if pocket {
            for w in wanted { CGConfigureDisplayOrigin(config, w.id, Int32(w.x), Int32(w.y)) }
            if let master = plan.mirrorMaster {
                for id in ownIDs { CGConfigureDisplayMirrorOfDisplay(config, id, master) }
            }
        } else {
            // Put the Mac's own screens back as they were before Pocket mode: mirroring first, then mode and place
            // (a screen that mirrors another follows its master, so it keeps no place or mode of its own).
            for s in ownBefore where online.contains(s.id) {
                CGConfigureDisplayMirrorOfDisplay(config, s.id, s.mirrorsOf)
            }
            for s in ownBefore where online.contains(s.id) && s.mirrorsOf == kCGNullDirectDisplay {
                if let m = modeToRestore(s.id, s.mode) {
                    CGConfigureDisplayWithDisplayMode(config, s.id, m, nil)
                }
                CGConfigureDisplayOrigin(config, s.id, Int32(s.origin.x), Int32(s.origin.y))
            }
            for w in wanted { CGConfigureDisplayOrigin(config, w.id, Int32(w.x), Int32(w.y)) }
        }
        // Corner to corner with the far end: joined, as macOS wants, with no edge to cross onto it.
        if let g = glassesID, let corner = plan.glasses {
            CGConfigureDisplayOrigin(config, g, Int32(corner.x), Int32(corner.y))
        }
        // Only while Pocket XR runs (0.5.22): the arrangement, the glasses' place in it and Pocket mode's mirroring
        // are macOS's own again after a quit.
        let rc = CGCompleteDisplayConfiguration(config, .forAppOnly)
        if rc != .success {
            plog("virtual displays: \(pocket ? "Pocket mode" : "arranging") failed (error \(rc.rawValue))")
            return false
        }
        if !pocket { ownBefore.removeAll { !disabledOwn.contains($0.id) } }
        let places: [String] = wanted.map { w in
            let b = CGDisplayBounds(w.id)
            return "\(Int(b.minX)),\(Int(b.minY)) \(Int(b.width))x\(Int(b.height))"
        }
        if pocket {
            let mirroring = ownIDs.map(String.init).joined(separator: ", ")
            plog("virtual displays: Pocket mode (\(rc == .success ? "done" : "error \(rc.rawValue)")): the Mac's screens \(mirroring) "
                 + "mirror floating screen \(plan.mirrorMaster.map(String.init) ?? "none"): \(places.joined(separator: " | "))")
            if let master = plan.mirrorMaster { turnOffOwnScreens(ownIDs, master: master) }
        } else {
            plog("virtual displays: arranged beside the Mac's screen (\(rc == .success ? "done" : "error \(rc.rawValue)")): \(places.joined(separator: " | "))")
        }
        return true
    }

    // MARK: turning the Mac's own screens off and back on

    /// Turns off the Mac's own screens that now mirror floating screen [master]. Only a display that mirrors a
    /// floating screen is turned off: it is a copy, so turning it off leaves the floating desktop alive. The state
    /// file and watchdog are set up first, so a crash cannot leave a screen off. Logs and leaves screens on if
    /// anything is refused.
    private func turnOffOwnScreens(_ ids: [CGDirectDisplayID], master: CGDirectDisplayID) {
        let targets = ids.filter { id in
            !disabledOwn.contains(id) && CGDisplayMirrorsDisplay(id) == master
        }
        guard !targets.isEmpty else { return }
        guard CGDisplayIsActive(master) != 0 else {
            plog("Pocket mode: not turning the Mac's screens off, floating screen \(master) is not active")
            return
        }
        guard startWatchdogIfNeeded() else {
            plog("Pocket mode: the Mac's screens stay on, the display watchdog could not start")
            return
        }
        guard PocketDisplayPower.writeState(Array(disabledOwn.union(targets)).sorted()) else {
            plog("Pocket mode: the Mac's screens stay on, the display state file could not be written")
            return
        }
        if PocketDisplayPower.disable(targets) {
            disabledOwn.formUnion(targets)
            plog("Pocket mode: turned the Mac's screens \(targets.sorted()) off")
        } else {
            // If a screen vanished from the online list despite the error, it is off and must still be restored.
            let online = Set(PocketDisplayPower.onlineDisplays())
            disabledOwn.formUnion(targets.filter { !online.contains($0) })
            _ = PocketDisplayPower.writeState(Array(disabledOwn).sorted())
            if disabledOwn.isEmpty {
                PocketDisplayPower.removeState()
                stopWatchdog()
            }
        }
    }

    /// Turns back on every Mac screen Pocket mode turned off, waiting for it to return to the online list. True when
    /// none is left off. Returns false when at least one still needs a retry (AppController's tick calls back).
    private func enableOwnScreensIfNeeded() -> Bool {
        guard !disabledOwn.isEmpty else { return true }
        let ids = Array(disabledOwn).sorted()
        let done = Set(PocketDisplayPower.enable(ids, option: .forSession))
        if done.isEmpty {
            plog("Pocket mode: could not turn the Mac's screens \(ids) back on yet")
            return false
        }
        // Wait for the screens to return to the online list before their modes, places and mirroring are restored.
        let deadline = ProcessInfo.processInfo.systemUptime + 2.0
        var back = Set<CGDirectDisplayID>()
        while true {
            let online = Set(PocketDisplayPower.onlineDisplays())
            back = done.intersection(online)
            if back.count == done.count || ProcessInfo.processInfo.systemUptime >= deadline { break }
            Thread.sleep(forTimeInterval: 0.05)
        }
        disabledOwn.subtract(back)
        for id in back { enableAttempts[id] = nil }
        for id in done.subtracting(back) {
            enableAttempts[id, default: 0] += 1
            // An external monitor unplugged while it was off will not come back by its old ID; do not retry for ever.
            // The built-in panel is never forgotten, whatever a query says about an offline ID.
            let builtIn = ownBefore.first { $0.id == id }?.builtIn ?? (CGDisplayIsBuiltin(id) != 0)
            if !builtIn, enableAttempts[id, default: 0] >= 5 {
                disabledOwn.remove(id)
                ownBefore.removeAll { $0.id == id }
                enableAttempts[id] = nil
                plog("Pocket mode: external display \(id) did not come back after being turned off; forgetting it")
            }
        }
        if disabledOwn.isEmpty {
            PocketDisplayPower.removeState()
            stopWatchdog()
            return true
        }
        _ = PocketDisplayPower.writeState(Array(disabledOwn).sorted())
        return false
    }

    private func startWatchdogIfNeeded() -> Bool {
        if let w = watchdog, w.isRunning { return true }
        let exe = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
        let p = Process()
        p.executableURL = exe
        p.arguments = ["--pocket-display-watchdog", String(getpid()), PocketDisplayPower.stateURL.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            watchdog = p
            return true
        } catch {
            plog("Pocket mode: could not start the display watchdog: \(error.localizedDescription)")
            return false
        }
    }

    private func stopWatchdog() {
        watchdog?.terminate()
        watchdog = nil
    }

    /// The mode offered for [id] that matches [want] in points and pixels, nil when it is the current one already or
    /// is not offered any more.
    private func modeToRestore(_ id: CGDirectDisplayID, _ want: CGDisplayMode?) -> CGDisplayMode? {
        guard let want, let now = CGDisplayCopyDisplayMode(id) else { return nil }
        if now.width == want.width, now.height == want.height, now.pixelWidth == want.pixelWidth, now.pixelHeight == want.pixelHeight {
            return nil
        }
        let modes = (CGDisplayCopyAllDisplayModes(id, nil) as? [CGDisplayMode]) ?? []
        let matches = modes.filter {
            $0.width == want.width && $0.height == want.height && $0.pixelWidth == want.pixelWidth && $0.pixelHeight == want.pixelHeight
                && $0.isUsableForDesktopGUI()
        }
        return matches.max { $0.refreshRate < $1.refreshRate }
    }
}
