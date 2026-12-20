import Foundation

/// How the screens follow the head, as Pocket XR's Tracking choice has it.
public enum TrackingMode: String, Codable, CaseIterable, Sendable {
    /// The screens stay where they are in the room as the head turns (Pocket XR's default).
    case bodyAnchor
    /// The screens drift after the head, so they are always nearly in front.
    case smoothFollow
}

/// The most screens Pocket XR for Mac makes, in one place: the floating screens in the glasses (Settings, Screens)
/// and the screens it hosts for the phone's PC screens (one host, one set of ports and one virtual display each).
/// It was 3 up to 0.5.10; the defaults stay 2 floating screens and 3 screens offered to a phone (phoneScreens).
public enum ScreenLimit {
    public static let most = 6
}

/// How 1 to 6 screens are placed. Every case works for any count: with one screen `row` is "Center" and the two
/// "main" layouts fall back to it.
public enum ArrangeLayout: String, Codable, CaseIterable, Sendable {
    /// Side by side on an arc (Center, Side by side, Three across ... Six across).
    case row
    /// The first screen large in front, the others smaller beside it (Main + side, Main + two stacked ...).
    case mainSide
    /// One above the other (with more than three screens, two rows).
    case stacked
    /// Far away and large, like a cinema screen (the others beside it).
    case theater
}

/// The focused screen's outline colour, Pocket XR's Glow colour list.
public enum GlowColor: String, Codable, CaseIterable, Sendable {
    case blue, white, purple, pink, green, amber, red
}

/// The fade to black at each eye's edges.
public enum EdgeFade: String, Codable, CaseIterable, Sendable {
    case off, soft, wide
}

/// When a game controller's buttons and sticks change the Space.
public enum ControllerMode: String, Codable, CaseIterable, Sendable {
    /// Never.
    case off
    /// Only while the left stick is held pressed in, so a game on a floating screen keeps the controller to itself.
    case held
    /// Always.
    case always
}

/// How the hands aim the pointer.
public enum HandAim: String, Codable, CaseIterable, Sendable {
    /// The hand aims, a pinch clicks.
    case handRay
    /// The head aims (where you look), a pinch anywhere clicks.
    case lookAndPinch
}

/// A saved arrangement of the screens.
public struct SpacePreset: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var layout: ArrangeLayout
    public var widthDeg: Double
    public var distance: Double
    public var curve: Double
    /// Where the Space had been moved to by hand when this was saved (nil in one saved before that could be done).
    public var offsetYawDeg: Double?
    public var offsetPitchDeg: Double?
    /// Single screens moved by hand when this was saved (nil in one saved before that could be done).
    public var screenYawDeg: [Double]?
    public var screenPitchDeg: [Double]?

    public init(id: UUID = UUID(), name: String, layout: ArrangeLayout, widthDeg: Double, distance: Double, curve: Double,
                offsetYawDeg: Double? = nil, offsetPitchDeg: Double? = nil, screenYawDeg: [Double]? = nil, screenPitchDeg: [Double]? = nil) {
        self.screenYawDeg = screenYawDeg
        self.screenPitchDeg = screenPitchDeg
        self.id = id
        self.name = name
        self.layout = layout
        self.widthDeg = widthDeg
        self.distance = distance
        self.curve = curve
        self.offsetYawDeg = offsetYawDeg
        self.offsetPitchDeg = offsetPitchDeg
    }
}

extension SpaceSettings {
    /// The Space is as this saved arrangement has it.
    public func matches(_ p: SpacePreset) -> Bool {
        let sameSize: Bool = abs(p.widthDeg - widthDeg) < 0.01 && abs(p.distance - distance) < 0.001
        let sameShape: Bool = abs(p.curve - curve) < 0.001 && p.layout == layout
        let samePlace: Bool = abs((p.offsetYawDeg ?? 0) - offsetYawDeg) < 0.01 && abs((p.offsetPitchDeg ?? 0) - offsetPitchDeg) < 0.01
        let sameScreens: Bool = Self.sameMoves(p.screenYawDeg ?? [], screenYawDeg) && Self.sameMoves(p.screenPitchDeg ?? [], screenPitchDeg)
        return sameSize && sameShape && samePlace && sameScreens
    }

    /// Two lists of screen moves are the same when every screen's move is, a missing entry counting as none.
    static func sameMoves(_ a: [Double], _ b: [Double]) -> Bool {
        for i in 0..<max(a.count, b.count) {
            let x: Double = i < a.count ? a[i] : 0
            let y: Double = i < b.count ? b[i] : 0
            if abs(x - y) >= 0.01 { return false }
        }
        return true
    }

    /// A screen has been moved by hand.
    public var screensMoved: Bool {
        screenYawDeg.contains { abs($0) >= 0.01 } || screenPitchDeg.contains { abs($0) >= 0.01 }
    }

    /// Moves one screen by hand, added to where it already is.
    public mutating func moveScreen(_ index: Int, yawDeg: Double, pitchDeg: Double) {
        guard index >= 0, index < Self.screensRange.upperBound else { return }
        while screenYawDeg.count <= index { screenYawDeg.append(0) }
        while screenPitchDeg.count <= index { screenPitchDeg.append(0) }
        screenYawDeg[index] += yawDeg
        screenPitchDeg[index] += pitchDeg
        self = clamped
    }

    /// Puts the Space as a saved arrangement has it.
    public mutating func apply(_ p: SpacePreset) {
        layout = p.layout
        widthDeg = p.widthDeg
        distance = p.distance
        curve = p.curve
        offsetYawDeg = p.offsetYawDeg ?? 0
        offsetPitchDeg = p.offsetPitchDeg ?? 0
        screenYawDeg = p.screenYawDeg ?? []
        screenPitchDeg = p.screenPitchDeg ?? []
        self = clamped
    }

    /// Saves the Space as it is now under the next free name ("Arrangement 3"), and says the name.
    @discardableResult
    public mutating func saveArrangement() -> String {
        var number: Int = presets.count + 1
        var name: String = "Arrangement \(number)"
        while presets.contains(where: { $0.name == name }) {
            number += 1
            name = "Arrangement \(number)"
        }
        presets.append(SpacePreset(name: name, layout: layout, widthDeg: widthDeg, distance: distance, curve: curve,
                                   offsetYawDeg: offsetYawDeg, offsetPitchDeg: offsetPitchDeg,
                                   screenYawDeg: screensMoved ? screenYawDeg : nil, screenPitchDeg: screensMoved ? screenPitchDeg : nil))
        return name
    }
}

/// What Readability changed when it was turned on, to be put back exactly when it is turned off.
public struct ReadabilityBefore: Codable, Equatable, Sendable {
    public var screens: Int
    public var widthDeg: Double
    public var screenYawDeg: [Double]
    public var screenPitchDeg: [Double]
    /// The width Readability set (0.5.18), so it can follow other glasses as long as nobody has changed it since. nil
    /// in a file from before: then the 34 degrees every earlier version set.
    public var setWidthDeg: Double?

    public init(screens: Int, widthDeg: Double, screenYawDeg: [Double], screenPitchDeg: [Double], setWidthDeg: Double? = nil) {
        self.screens = screens
        self.widthDeg = widthDeg
        self.screenYawDeg = screenYawDeg
        self.screenPitchDeg = screenPitchDeg
        self.setWidthDeg = setWidthDeg
    }
}

/// Every setting Pocket XR for Mac keeps between runs. One Codable value: it is the settings file (Save settings to a
/// file, Restore) and what UserDefaults holds. A missing field in an older file takes its default.
public struct SpaceSettings: Codable, Equatable, Sendable {
    // The Space
    /// Virtual displays, 1 to 6 (ScreenLimit.most). Takes effect when Pocket XR starts.
    public var screens = 2
    public var layout = ArrangeLayout.row
    /// Each screen's width as seen, degrees.
    public var widthDeg = 40.0
    /// Metres from the head.
    public var distance = 1.4
    /// 0 flat, 1 bent round the head like a curved monitor, up to 2.5.
    public var curve = 0.0
    /// HiDPI virtual displays (twice the pixels). Takes effect when Pocket XR starts.
    public var sharperText = false
    /// Text size, percent: 100, 125 or 150 ([textScales]). Above 100 each virtual display is made smaller in points
    /// (at 16:9, 1536x864 and 1280x720), so text and everything else is drawn larger, at the same width as seen, and
    /// HiDPI, so it keeps at least as many pixels as the glasses can show. Takes effect when Pocket XR starts.
    public var textScale = 100
    /// The shape of each floating screen: 16:9 (1920x1080), 16:10 (1920x1200), 24:9 (2880x1080) or 32:9
    /// (3840x1080), in points, twice the pixels with Sharper text ([hiDPI]). Readability keeps its own 1440x810
    /// 16:9 screen while it is on. Takes effect when Pocket XR starts.
    public var screenRatio = ScreenRatio.ratio16x9
    public var presets = [SpacePreset]()
    /// Where the whole Space has been moved to by hand, degrees from where Recentre put it (left and up positive).
    /// Recentre brings it back to 0.
    public var offsetYawDeg = 0.0
    public var offsetPitchDeg = 0.0
    /// Single screens moved by hand, on top of the layout: degrees for each screen in order (left and up positive).
    /// A screen with no entry has not been moved. A change of layout clears them.
    public var screenYawDeg = [Double]()
    public var screenPitchDeg = [Double]()
    /// Steady mode: how large the row of screens is drawn on the glasses' flat picture, 1 filling it. Smaller looks
    /// further away; larger runs off the sides (Head scroll slides it).
    public var steadyZoom = 1.0
    /// Steady mode: the space between screens in the row, degrees of the glasses' flat picture.
    public var steadyGapDeg = 0.6
    /// Steady mode as the user last chose it. While it is on, Steady mode comes back on when the glasses connect and
    /// their settings link has settled (when Pocket XR starts, or after an unplug). Unplugging or quitting keeps it.
    public var steadyOn = false
    /// Readability: one screen at 1440x810, shown as wide as 1440 of the glasses' pixels ([readabilityWidthDeg(fovYDeg:)]),
    /// so text is larger and drawn one screen pixel to one glasses pixel. Off by default; turned on and off with [setReadability], which keeps what it
    /// changed in [readabilityBefore] and puts it back. The screen's size takes effect when Pocket XR opens again.
    public var readability = false
    /// What Readability changed, kept while it is on: put back exactly when it is turned off.
    public var readabilityBefore: ReadabilityBefore?
    /// The Mac's own screen as one more screen in the glasses, left of the floating screens: a copy of it, as macOS's
    /// mirroring would show, so it can be read in the glasses without moving apps over. Off by default. Asked for by a
    /// far-sighted Reddit user with an XREAL Aura on a MacBook Pro (2 Dec 2026). Takes effect at once.
    public var ownScreenInGlasses = false
    /// 2D mode: each screen a flat rectangle in the glasses' picture, at its own logical pixels and pinned in space
    /// by its yaw and pitch, with head tracking as usual. No 3D, projection, curve, glow or edge fade. Off by default;
    /// the 3D view is unchanged when it is off. Takes effect at once (the virtual displays keep their size).
    public var flatView = false
    /// 2D mode: a screen's size as a multiple of its logical resolution (FlatLayout.minScale ... maxScale). 1 draws
    /// a 1920 x 1080 screen across 1920 x 1080 glasses pixels; 0.5 is half, 2 is twice. HiDPI is resampled to this
    /// logical size, so 1 is its full logical height, not its 2x buffer.
    public var flatScale = 1.0

    // The picture
    /// 3D side by side: each eye its own picture.
    public var want3D = true
    /// Eye distance, millimetres.
    public var ipdMm = 63.0
    /// Depth between windows (WindowDepth): in 3D, each window on a screen is drawn a little behind the one in front
    /// of it, and the desktop behind them all. Off by default.
    public var windowDepth = false
    /// How much depth between windows, 0.1 to 1.
    public var windowDepthAmount = WindowDepth.defaultAmount
    /// The focused screen's outline, 0 off to 1.
    public var glow = 1.0
    public var glowColor = GlowColor.blue
    public var edgeFade = EdgeFade.soft
    /// The screens' brightness in the glasses, 0.3 to 1.
    public var brightness = 1.0

    // Head tracking
    public var headTracking = true
    public var trackingMode = TrackingMode.bodyAnchor
    /// Smooth Follow's speed, percent: how fast the screens come back in front of the head. 100 is the usual
    /// speed; 1 is a hundred times slower. No effect in Body Anchor.
    public var followSpeed = 100.0
    public var drawSmoothing = true
    public var stillLock = true
    /// The glasses' display delay the pose is predicted across, milliseconds.
    public var displayDelayMs = 8.0
    /// Turning the head slides the row of screens (Smooth Follow and Steady mode).
    public var headScroll = false
    /// The pointer jumps to the screen you look at when it is on another screen.
    public var pointerFollowsHead = false
    /// Quick pointer (PointerSpot): Pocket XR draws the pointer itself at each frame, instead of the one in the
    /// captured picture. Off by default: not yet tried with glasses.
    public var quickPointer = false
    /// Taps on the glasses' frame (GlassesTaps): two recentre, three switch the view when [glassesTapsSwitchView] is on.
    /// Off by default: not yet tried with real taps.
    public var glassesTaps = false
    /// Three taps switch the view (Steady mode, or Body Anchor and Smooth Follow). Off by default: a double tap that
    /// catches a third jolt must not change the view by accident.
    public var glassesTapsSwitchView = false
    /// Tap sensitivity, percent (25 to 300): above 100 softer taps count, below only firmer ones.
    public var tapSensitivity = 100.0
    /// Motion sensor tuning by glasses model (`Glasses.key`, such as "35CA:1301"): a custom axis map and sensitivity.
    public var imuTunings = [String: ImuTuning]()
    /// Show the sensor axes and yaw sensitivity in Settings, Head tracking. Off by default; the values are kept when
    /// hidden.
    public var imuSettingsShown = false

    // Steady mode
    /// Steady mode uses the glasses' Spatial Anchor (6DoF) where they have it.
    public var steadySixDof = true
    /// Head tracking over USB HID for the XREAL Air family and VITURE (untested on a Mac).
    public var hidTracking = false

    // The app
    public var shortcuts = true
    public var launchAtLogin = false
    /// Keep this Mac from idle sleep while it is on its power adapter (the screen may sleep), so a phone can reach it
    /// over Tailscale and the like with no wake packet. Off by default.
    public var stayAwakeOnAdapter = false
    /// How many screens this Mac offers a phone (its PC screens), 1 to 6: that many hosts run and are announced.
    /// Changes take effect at once; a host whose phone is streaming stops only when that stream ends.
    public var phoneScreens = HostOffer.defaultCount
    /// Screen 1 for a phone shows this Mac's own main screen (the one with the menu bar) instead of a virtual screen.
    /// Off by default. Asked for by a Reddit user streaming to an Aura puck (29 Nov 2026).
    public var phoneOwnScreen = false
    public var tourSeen = false
    /// The control panel opens on the Mac's screen when Pocket XR starts.
    public var panelAtStart = true
    /// The launcher's pinned apps, as paths to the .app bundles, 10 at most. Empty until the first run picks some.
    public var pinnedApps = [String]()
    /// The first run has picked the pinned apps (so an emptied list stays empty).
    public var pinsChosen = false
    public var controllerMode = ControllerMode.held
    /// Hand tracking starts with the glasses.
    public var handsOn = false
    public var handAim = HandAim.handRay
    /// Holding Control and Option, moving the mouse moves the Space and scrolling resizes it.
    public var grabKeys = true

    public init() {}

    public static let screensRange = 1...ScreenLimit.most
    public static let widthRange = 15.0...100.0
    public static let distanceRange = 0.5...6.0
    public static let curveRange = 0.0...2.5
    public static let flatScaleRange = FlatLayout.minScale...FlatLayout.maxScale
    public static let ipdRange = 54.0...74.0
    public static let brightnessRange = 0.3...1.0
    public static let delayRange = 0.0...40.0
    public static let offsetYawRange = -90.0...90.0
    public static let maxPinnedApps = 10
    public static let steadyZoomRange = 0.4...1.6
    public static let steadyGapRange = 0.0...3.0
    public static let offsetPitchRange = -40.0...40.0
    public static let followSpeedRange = 1.0...100.0

    /// Readability's screen: 1440x810, the 16:9 shape whatever Screen ratio says.
    public static let readabilityScreenSize = (width: 1440, height: 810)
    /// The width every Readability before 0.5.18 set, whatever the glasses. It came from taking the XREAL Air's 46
    /// degrees as its width across, but 46 is the Air's diagonal (about 41 across), so on the Air the 1440 pixels were
    /// stretched over about 1590 glasses pixels, and on the Aura (about 63 across) squeezed into about 960.
    public static let oldReadabilityWidthDeg = 34.0

    /// Readability's screen width as seen for glasses whose picture is [fovYDeg] tall (GlassesOptics.fovYDeg): as wide
    /// as 1440 of their pixels across the middle of their 1920 x 1080 picture, so one screen pixel is one glasses pixel.
    /// The picture's focal length in pixels is 540 / tan(fovY / 2), so the width is 2 atan(720 / that), which is
    /// 2 atan(4/3 tan(fovY / 2)). The Air about 31 degrees, the One about 34, the Aura (38 tall) about 49.
    public static func readabilityWidthDeg(fovYDeg: Double) -> Double {
        let fov = fovYDeg.isFinite && fovYDeg > 0 && fovYDeg < 170 ? fovYDeg : GlassesOptics.auraFovYDeg
        let half = fov * .pi / 360
        // Half of 1440 over half of the glasses' 1080-high picture: 4/3. The screens' own ratio is not involved.
        let share = Double(readabilityScreenSize.width) / 1080.0
        let w = 2 * atan(share * tan(half)) * 180 / .pi
        return min(max(w, widthRange.lowerBound), widthRange.upperBound)
    }

    /// The text sizes offered, percent.
    public static let textScales = [100, 125, 150]

    /// A display's size in points for [scale] percent and [ratio]: the ratio's base size divided by the text size,
    /// kept to its shape and even.
    public static func screenSize(textScale scale: Int, ratio: ScreenRatio = .ratio16x9) -> (width: Int, height: Int) {
        ratio.size(textScale: scale)
    }

    /// The size each virtual display is made at: Readability's, else the ratio and text size's.
    public var screenSize: (width: Int, height: Int) {
        readability ? Self.readabilityScreenSize : Self.screenSize(textScale: textScale, ratio: screenRatio)
    }

    /// The shape of the virtual displays now, width over height (Readability's 16:9 while it is on).
    public var screenAspect: Double {
        let s = screenSize
        return Double(s.width) / Double(s.height)
    }

    /// The pixels asked for: its points, twice with HiDPI (Sharper text, or a text size above 100). A 32:9 screen is
    /// 3840x1080 pixels, or 7680x2160 with Sharper text. The pixels macOS really gives are read from its mode
    /// (VirtualDisplays.pixels(of:)); it can refuse HiDPI or another size.
    public var screenPixels: (width: Int, height: Int) {
        let s = screenSize
        let k = hiDPI ? 2 : 1
        return (s.width * k, s.height * k)
    }

    /// Whether the virtual displays are made HiDPI: with Sharper text, or with a text size above 100 (outside
    /// Readability, which is sized to one screen pixel a glasses pixel).
    public var hiDPI: Bool { sharperText || (!readability && textScale > 100) }

    /// Screen pixels a degree as seen: [widthPx] across [widthDeg]. Glasses with a 1920 pixel picture about 46 degrees
    /// across (the XREAL Air; the 1S and One are close) show about 42; anything above that is squeezed, so text is
    /// smaller than the glasses could draw it.
    public static func pixelsPerDegree(widthPx: Int, widthDeg: Double) -> Double {
        widthDeg > 0 ? Double(widthPx) / widthDeg : 0
    }

    /// Turns Readability on or off. On keeps the screens, size and screen moves as they are, then sets one screen,
    /// [readabilityWidthDeg(fovYDeg:)] wide for the glasses plugged in (the Aura's field when none are), centred (no screen moves). Off puts exactly those back. Doing it twice does nothing
    /// more. Changes nothing else: layout, distance, curve, Sharper text and the Space's own place are left alone.
    public mutating func setReadability(_ on: Bool, fovYDeg: Double = GlassesOptics.auraFovYDeg) {
        guard on != readability else { return }
        if on {
            let width = Self.readabilityWidthDeg(fovYDeg: fovYDeg)
            readabilityBefore = ReadabilityBefore(screens: screens, widthDeg: widthDeg, screenYawDeg: screenYawDeg,
                                                  screenPitchDeg: screenPitchDeg, setWidthDeg: width)
            screens = 1
            widthDeg = width
            screenYawDeg = []
            screenPitchDeg = []
        } else if let b = readabilityBefore {
            screens = b.screens
            widthDeg = b.widthDeg
            screenYawDeg = b.screenYawDeg
            screenPitchDeg = b.screenPitchDeg
        }
        readability = on
        if !on { readabilityBefore = nil }
    }

    /// Readability on and glasses with another field plugged in: its width follows them, as long as the width is still
    /// the one Readability set (a width changed by hand since is kept). Returns whether it changed anything.
    @discardableResult
    public mutating func fitReadability(fovYDeg: Double) -> Bool {
        guard readability, var before = readabilityBefore else { return false }
        let set = before.setWidthDeg ?? Self.oldReadabilityWidthDeg
        let width = Self.readabilityWidthDeg(fovYDeg: fovYDeg)
        guard abs(widthDeg - set) < 0.01, abs(width - set) >= 0.01 else { return false }
        widthDeg = width
        before.setWidthDeg = width
        readabilityBefore = before
        return true
    }

    /// What the log says Readability changed: the values it set, from and to.
    public static func readabilityLine(from old: SpaceSettings, to new: SpaceSettings) -> String {
        func size(_ s: SpaceSettings) -> String { "\(s.screenSize.width)x\(s.screenSize.height)" }
        func deg(_ d: Double) -> String { String(format: "%.0f", d) }
        func moved(_ s: SpaceSettings) -> String { s.screensMoved ? "moved" : "none" }
        return "Readability: \(new.readability ? "on" : "off"); screens \(old.screens) -> \(new.screens), width \(deg(old.widthDeg)) -> "
            + "\(deg(new.widthDeg)) degrees, screen moves \(moved(old)) -> \(moved(new)), display \(size(old)) -> \(size(new))"
    }

    /// The motion sensor tuning for the glasses model [key] (`Glasses.key`), or its defaults.
    public func imuTuning(for key: String) -> ImuTuning { imuTunings[key] ?? ImuTuning() }

    /// Sets the motion sensor tuning for [key], clamped. A tuning equal to the defaults is not kept, so the file stays
    /// small and a reset really forgets the old values.
    public mutating func setImuTuning(_ tuning: ImuTuning, for key: String) {
        guard !key.isEmpty else { return }
        let c = tuning.clamped
        if c == ImuTuning() {
            imuTunings.removeValue(forKey: key)
        } else {
            imuTunings[key] = c
        }
    }

    /// Every value brought inside its range (a hand-edited or older file).
    public var clamped: SpaceSettings {
        var s = self
        s.screens = min(max(s.screens, Self.screensRange.lowerBound), Self.screensRange.upperBound)
        s.phoneScreens = min(max(s.phoneScreens, HostOffer.range.lowerBound), HostOffer.range.upperBound)
        s.widthDeg = min(max(s.widthDeg, Self.widthRange.lowerBound), Self.widthRange.upperBound)
        s.distance = min(max(s.distance, Self.distanceRange.lowerBound), Self.distanceRange.upperBound)
        s.curve = min(max(s.curve, Self.curveRange.lowerBound), Self.curveRange.upperBound)
        s.flatScale = min(max(s.flatScale.isFinite ? s.flatScale : 1, Self.flatScaleRange.lowerBound), Self.flatScaleRange.upperBound)
        s.ipdMm = min(max(s.ipdMm, Self.ipdRange.lowerBound), Self.ipdRange.upperBound)
        s.windowDepthAmount = min(max(s.windowDepthAmount, WindowDepth.amountRange.lowerBound), WindowDepth.amountRange.upperBound)
        s.glow = min(max(s.glow, 0), 1)
        s.brightness = min(max(s.brightness, Self.brightnessRange.lowerBound), Self.brightnessRange.upperBound)
        s.displayDelayMs = min(max(s.displayDelayMs, Self.delayRange.lowerBound), Self.delayRange.upperBound)
        s.offsetYawDeg = min(max(s.offsetYawDeg, Self.offsetYawRange.lowerBound), Self.offsetYawRange.upperBound)
        s.offsetPitchDeg = min(max(s.offsetPitchDeg, Self.offsetPitchRange.lowerBound), Self.offsetPitchRange.upperBound)
        s.screenYawDeg = s.screenYawDeg.prefix(Self.screensRange.upperBound).map { min(max($0, Self.offsetYawRange.lowerBound), Self.offsetYawRange.upperBound) }
        s.screenPitchDeg = s.screenPitchDeg.prefix(Self.screensRange.upperBound).map { min(max($0, Self.offsetPitchRange.lowerBound), Self.offsetPitchRange.upperBound) }
        s.steadyZoom = min(max(s.steadyZoom, Self.steadyZoomRange.lowerBound), Self.steadyZoomRange.upperBound)
        s.steadyGapDeg = min(max(s.steadyGapDeg, Self.steadyGapRange.lowerBound), Self.steadyGapRange.upperBound)
        if s.pinnedApps.count > Self.maxPinnedApps { s.pinnedApps = Array(s.pinnedApps.prefix(Self.maxPinnedApps)) }
        s.tapSensitivity = s.tapSensitivity.isNaN ? 100
            : min(max(s.tapSensitivity, GlassesTaps.sensitivityRange.lowerBound), GlassesTaps.sensitivityRange.upperBound)
        s.followSpeed = s.followSpeed.isFinite
            ? min(max(s.followSpeed, Self.followSpeedRange.lowerBound), Self.followSpeedRange.upperBound)
            : 100
        s.imuTunings = s.imuTunings.reduce(into: [String: ImuTuning]()) { out, pair in
            guard !pair.key.isEmpty else { return }
            let t = pair.value.clamped
            if t != ImuTuning() { out[pair.key] = t }
        }
        if !Self.textScales.contains(s.textScale) {
            s.textScale = Self.textScales.min { abs($0 - s.textScale) < abs($1 - s.textScale) } ?? 100
        }
        return s
    }

    // A missing key takes the default, so older files and newer apps get along.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SpaceSettings()
        screens = try c.decodeIfPresent(Int.self, forKey: .screens) ?? d.screens
        layout = try c.decodeIfPresent(ArrangeLayout.self, forKey: .layout) ?? d.layout
        widthDeg = try c.decodeIfPresent(Double.self, forKey: .widthDeg) ?? d.widthDeg
        distance = try c.decodeIfPresent(Double.self, forKey: .distance) ?? d.distance
        curve = try c.decodeIfPresent(Double.self, forKey: .curve) ?? d.curve
        sharperText = try c.decodeIfPresent(Bool.self, forKey: .sharperText) ?? d.sharperText
        textScale = try c.decodeIfPresent(Int.self, forKey: .textScale) ?? d.textScale
        screenRatio = try c.decodeIfPresent(ScreenRatio.self, forKey: .screenRatio) ?? d.screenRatio
        presets = try c.decodeIfPresent([SpacePreset].self, forKey: .presets) ?? d.presets
        want3D = try c.decodeIfPresent(Bool.self, forKey: .want3D) ?? d.want3D
        ipdMm = try c.decodeIfPresent(Double.self, forKey: .ipdMm) ?? d.ipdMm
        windowDepth = try c.decodeIfPresent(Bool.self, forKey: .windowDepth) ?? d.windowDepth
        windowDepthAmount = try c.decodeIfPresent(Double.self, forKey: .windowDepthAmount) ?? d.windowDepthAmount
        glow = try c.decodeIfPresent(Double.self, forKey: .glow) ?? d.glow
        glowColor = try c.decodeIfPresent(GlowColor.self, forKey: .glowColor) ?? d.glowColor
        edgeFade = try c.decodeIfPresent(EdgeFade.self, forKey: .edgeFade) ?? d.edgeFade
        brightness = try c.decodeIfPresent(Double.self, forKey: .brightness) ?? d.brightness
        headTracking = try c.decodeIfPresent(Bool.self, forKey: .headTracking) ?? d.headTracking
        trackingMode = try c.decodeIfPresent(TrackingMode.self, forKey: .trackingMode) ?? d.trackingMode
        followSpeed = try c.decodeIfPresent(Double.self, forKey: .followSpeed) ?? d.followSpeed
        drawSmoothing = try c.decodeIfPresent(Bool.self, forKey: .drawSmoothing) ?? d.drawSmoothing
        stillLock = try c.decodeIfPresent(Bool.self, forKey: .stillLock) ?? d.stillLock
        displayDelayMs = try c.decodeIfPresent(Double.self, forKey: .displayDelayMs) ?? d.displayDelayMs
        headScroll = try c.decodeIfPresent(Bool.self, forKey: .headScroll) ?? d.headScroll
        pointerFollowsHead = try c.decodeIfPresent(Bool.self, forKey: .pointerFollowsHead) ?? d.pointerFollowsHead
        quickPointer = try c.decodeIfPresent(Bool.self, forKey: .quickPointer) ?? d.quickPointer
        glassesTaps = try c.decodeIfPresent(Bool.self, forKey: .glassesTaps) ?? d.glassesTaps
        glassesTapsSwitchView = try c.decodeIfPresent(Bool.self, forKey: .glassesTapsSwitchView) ?? d.glassesTapsSwitchView
        tapSensitivity = try c.decodeIfPresent(Double.self, forKey: .tapSensitivity) ?? d.tapSensitivity
        imuTunings = (try? c.decode([String: ImuTuning].self, forKey: .imuTunings)) ?? d.imuTunings
        imuSettingsShown = try c.decodeIfPresent(Bool.self, forKey: .imuSettingsShown) ?? d.imuSettingsShown
        steadySixDof = try c.decodeIfPresent(Bool.self, forKey: .steadySixDof) ?? d.steadySixDof
        hidTracking = try c.decodeIfPresent(Bool.self, forKey: .hidTracking) ?? d.hidTracking
        shortcuts = try c.decodeIfPresent(Bool.self, forKey: .shortcuts) ?? d.shortcuts
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? d.launchAtLogin
        stayAwakeOnAdapter = try c.decodeIfPresent(Bool.self, forKey: .stayAwakeOnAdapter) ?? d.stayAwakeOnAdapter
        phoneScreens = try c.decodeIfPresent(Int.self, forKey: .phoneScreens) ?? d.phoneScreens
        phoneOwnScreen = try c.decodeIfPresent(Bool.self, forKey: .phoneOwnScreen) ?? d.phoneOwnScreen
        tourSeen = try c.decodeIfPresent(Bool.self, forKey: .tourSeen) ?? d.tourSeen
        offsetYawDeg = try c.decodeIfPresent(Double.self, forKey: .offsetYawDeg) ?? d.offsetYawDeg
        offsetPitchDeg = try c.decodeIfPresent(Double.self, forKey: .offsetPitchDeg) ?? d.offsetPitchDeg
        panelAtStart = try c.decodeIfPresent(Bool.self, forKey: .panelAtStart) ?? d.panelAtStart
        grabKeys = try c.decodeIfPresent(Bool.self, forKey: .grabKeys) ?? d.grabKeys
        pinnedApps = try c.decodeIfPresent([String].self, forKey: .pinnedApps) ?? d.pinnedApps
        pinsChosen = try c.decodeIfPresent(Bool.self, forKey: .pinsChosen) ?? d.pinsChosen
        controllerMode = try c.decodeIfPresent(ControllerMode.self, forKey: .controllerMode) ?? d.controllerMode
        handsOn = try c.decodeIfPresent(Bool.self, forKey: .handsOn) ?? d.handsOn
        handAim = try c.decodeIfPresent(HandAim.self, forKey: .handAim) ?? d.handAim
        steadyZoom = try c.decodeIfPresent(Double.self, forKey: .steadyZoom) ?? d.steadyZoom
        steadyGapDeg = try c.decodeIfPresent(Double.self, forKey: .steadyGapDeg) ?? d.steadyGapDeg
        steadyOn = try c.decodeIfPresent(Bool.self, forKey: .steadyOn) ?? d.steadyOn
        readability = try c.decodeIfPresent(Bool.self, forKey: .readability) ?? d.readability
        readabilityBefore = try c.decodeIfPresent(ReadabilityBefore.self, forKey: .readabilityBefore) ?? d.readabilityBefore
        ownScreenInGlasses = try c.decodeIfPresent(Bool.self, forKey: .ownScreenInGlasses) ?? d.ownScreenInGlasses
        flatView = try c.decodeIfPresent(Bool.self, forKey: .flatView) ?? d.flatView
        flatScale = try c.decodeIfPresent(Double.self, forKey: .flatScale) ?? d.flatScale
        screenYawDeg = try c.decodeIfPresent([Double].self, forKey: .screenYawDeg) ?? d.screenYawDeg
        screenPitchDeg = try c.decodeIfPresent([Double].self, forKey: .screenPitchDeg) ?? d.screenPitchDeg
    }
}
