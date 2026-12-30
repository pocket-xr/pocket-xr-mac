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
    private let hz: Int
    /// The displays whose mode has been looked at once (see [modeChanges]). A size picked later in System Settings is
    /// the user's own and is left alone.
    private var modeChecked = Set<CGDirectDisplayID>()
    /// The displays to look at once more, after the glasses' display was re-plugged ([sizesMayChange]).
    private var lookAgain = Set<CGDirectDisplayID>()
    private let queue = DispatchQueue(label: "Pocket XR virtual displays")

    /// Makes [count] displays of [width]x[height]. Logs and returns fewer if macOS refuses.
    init(count: Int, width: Int = 1920, height: Int = 1080, hiDPI: Bool = false, hz: Int = 60) {
        self.hz = hz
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

    /// The displays that opened in another mode than the one asked for, each with the mode to put it in
    /// ([ScreenModePick]). Each display is looked at once, when its mode can first be read, and again after the glasses'
    /// display was re-plugged ([sizesMayChange]). Logs what it finds.
    private func modeChanges() -> [CGDirectDisplayID: CGDisplayMode] {
        var out = [CGDirectDisplayID: CGDisplayMode]()
        // Without this option macOS leaves out the HiDPI modes.
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        for s in screens where !modeChecked.contains(s.id) {
            guard let now = realMode(s) else { continue }
            modeChecked.insert(s.id)
            if lookAgain.remove(s.id) != nil,
               !ScreenModePick.undoubled(now: Self.offer(now), width: s.width, height: s.height, hiDPI: s.hiDPIAsked) { continue }
            let modes = ((CGDisplayCopyAllDisplayModes(s.id, options) as? [CGDisplayMode]) ?? [])
                .filter { $0.isUsableForDesktopGUI() }
            let offers = modes.map(Self.offer)
            let asked = "\(s.width)x\(s.height)\(s.hiDPIAsked ? " HiDPI" : "")"
            let has = Self.offer(now).words
            switch ScreenModePick.choose(now: Self.offer(now), width: s.width, height: s.height, hiDPI: s.hiDPIAsked,
                                         hz: hz, offers: offers) {
            case .keep:
                plog("virtual display \(s.id): asked \(asked), macOS opened it at \(has)")
            case .change(let i):
                out[s.id] = modes[i]
                plog("virtual display \(s.id): asked \(asked), macOS opened it at \(has); changing it to \(offers[i].words)")
            case .missing:
                plog("virtual display \(s.id): asked \(asked), macOS opened it at \(has) and lists no such size: \(ScreenModePick.words(offers))")
            }
        }
        return out
    }

    /// The glasses' display went away: a 3D switch re-plugs it, and macOS sets every display up again. A tester's M1 on
    /// 0.5.26 then had its floating screens back at 2880x1620 points, half the size meant, until a restart. So the next
    /// [arrange] looks at them once more, for that fault alone ([ScreenModePick.undoubled]): another size is the user's.
    func sizesMayChange() {
        lookAgain.formUnion(modeChecked)
        modeChecked.removeAll()
    }

    private static func offer(_ m: CGDisplayMode) -> ScreenModeOffer {
        ScreenModeOffer(width: m.width, height: m.height, pixelWidth: m.pixelWidth, pixelHeight: m.pixelHeight, hz: m.refreshRate)
    }

    /// Puts the virtual displays to the right of the Mac's own screen, laid out as the screens look in the glasses
    /// ([panels], see DisplayGrid): side by side there is left and right here, stacked there is above and below
    /// here, so the pointer crosses between them the way the eye expects. The glasses' own display goes corner to
    /// corner with the far end, out of the pointer's way. Does nothing when the displays are already there.
    ///
    /// The first time, a display macOS opened at another size than the one asked for is put right in the same change
    /// ([modeChanges]), so the screens blink once and not twice.
    func arrange(glasses: CGDirectDisplayID?, panels: [PanelPlacement]) {
        guard !screens.isEmpty else { return }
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
                self.arrange(glasses: now ?? glasses, panels: panels)
            }
            arrangeLater = work
            DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
            return
        }
        // The Mac's own screen is the anchor, found by what it is and not by "the main display": macOS made a
        // virtual display the main one (16 Nov 2026), the row was then laid out from itself, and the laptop's screen
        // ended up touching nothing, where the pointer could not reach it.
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &n)
        let ours = Set(screens.map(\.id))
        let real: [CGDirectDisplayID] = ids.prefix(Int(n)).filter { id in !ours.contains(id) && glasses != id }
        let builtIn: CGDirectDisplayID? = real.first(where: { CGDisplayIsBuiltin($0) != 0 })
        let own: CGDirectDisplayID = builtIn ?? real.first ?? CGMainDisplayID()
        let ownWidth = Int(CGDisplayBounds(own).width)

        // The sizes macOS really made (0.5.24, issue #33), else the asked ones while a mode is not ready.
        let changes = modeChanges()
        let sizes = screens.map { s in changes[s.id].map { (width: $0.width, height: $0.height) } ?? size(of: s) }
        let grid = DisplayGrid.origins(panels: panels, sizes: sizes)
        var wanted: [(id: CGDirectDisplayID, x: Int, y: Int)] = [(id: own, x: 0, y: 0)]
        var right = ownWidth, bottom = 0
        for (i, s) in screens.enumerated() {
            let x = ownWidth + grid[i].x, y = grid[i].y
            wanted.append((id: s.id, x: x, y: y))
            right = max(right, x + sizes[i].width)
            bottom = max(bottom, y + sizes[i].height)
        }
        // Corner to corner with the far end: joined, as macOS wants, with no edge to cross onto it.
        if let g = glasses { wanted.append((id: g, x: right, y: bottom)) }

        let there = wanted.allSatisfy { w in
            let b = CGDisplayBounds(w.id)
            return Int(b.minX) == w.x && Int(b.minY) == w.y
        }
        if there && changes.isEmpty { return }
        // A new display can take a moment before macOS lets it be moved.
        Thread.sleep(forTimeInterval: 0.5)
        var configRef: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configRef) == .success, let config = configRef else {
            plog("virtual displays: could not start arranging")
            modeChecked.subtract(changes.keys)
            return
        }
        for (id, mode) in changes {
            let rc = CGConfigureDisplayWithDisplayMode(config, id, mode, nil)
            if rc != .success { plog("virtual display \(id): its size could not be changed (error \(rc.rawValue))") }
        }
        // The Mac's screen at 0,0 is also the main display again: the menu bar and new windows stay on it.
        for w in wanted { CGConfigureDisplayOrigin(config, w.id, Int32(w.x), Int32(w.y)) }
        // Only while Pocket XR runs (0.5.22): the arrangement, the glasses' place in it included, is macOS's own again
        // after a quit.
        let rc = CGCompleteDisplayConfiguration(config, .forAppOnly)
        let places: [String] = wanted.map { w in
            let b = CGDisplayBounds(w.id)
            return "\(Int(b.minX)),\(Int(b.minY)) \(Int(b.width))x\(Int(b.height))"
        }
        plog("virtual displays: arranged beside the Mac's screen (\(rc == .success ? "done" : "error \(rc.rawValue)")): \(places.joined(separator: " | "))")
        // The whole change was refused: the places are asked for again without the new sizes, which are not tried twice.
        if rc != .success && !changes.isEmpty { arrange(glasses: glasses, panels: panels) }
    }
}
