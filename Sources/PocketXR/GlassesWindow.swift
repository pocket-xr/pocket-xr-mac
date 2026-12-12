import AppKit
import Metal
import PocketXRCore
import QuartzCore

/// The view that covers the glasses' display: a CAMetalLayer at the screen's pixel size, redrawn on each refresh of
/// the glasses' own display (NSView.displayLink, macOS 14), so it runs at whatever rate the glasses run.
final class GlassesView: NSView {
    let metalLayer = CAMetalLayer()
    var onFrame: (@MainActor (CAMetalDrawable) -> Void)?
    private var link: CADisplayLink?
    private(set) var fps: Double = 0
    private var fpsCount = 0
    private var fpsStart = CACurrentMediaTime()

    init(frame: NSRect, device: MTLDevice) {
        super.init(frame: frame)
        metalLayer.device = device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = true
        metalLayer.maximumDrawableCount = 3
        metalLayer.backgroundColor = NSColor.black.cgColor
        layer = metalLayer
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateDrawableSize()
        link?.invalidate()
        guard window != nil else { return }
        let l = displayLink(target: self, selector: #selector(tick(_:)))
        l.add(to: .main, forMode: .common)
        link = l
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawableSize()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateDrawableSize()
    }

    private func updateDrawableSize() {
        let scale = window?.backingScaleFactor ?? 1
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
    }

    @objc private func tick(_ l: CADisplayLink) {
        guard let d = metalLayer.nextDrawable() else { return }
        onFrame?(d)
        fpsCount += 1
        let now = CACurrentMediaTime()
        if now - fpsStart >= 1 {
            fps = Double(fpsCount) / (now - fpsStart)
            fpsCount = 0
            fpsStart = now
        }
    }

    func stop() {
        link?.invalidate()
        link = nil
    }
}

/// A borderless window over the whole glasses display, above the menu bar, that the mouse passes through.
final class GlassesWindow: NSWindow {
    let glassesView: GlassesView

    init(screen: NSScreen, device: MTLDevice) {
        glassesView = GlassesView(frame: NSRect(origin: .zero, size: screen.frame.size), device: device)
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        ignoresMouseEvents = true
        hasShadow = false
        isOpaque = true
        backgroundColor = .black
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        contentView = glassesView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func shut() {
        glassesView.stop()
        orderOut(nil)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) }
    }

    /// Whether Air-family glasses were on USB at the last look (AppController sets it each time the screens change).
    /// While they are, a screen named just "Air" is theirs: macOS gives the first XREAL Air's display no maker's name.
    static var airOnUsb = false

    /// The plugged-in glasses' USB product name at the last look ("" with none): a screen of that name is theirs.
    static var glassesUsbName = ""

    /// Whether this screen is the glasses' display (see Glasses.isGlassesScreen): never the built-in screen, never one
    /// of Pocket XR's own floating screens.
    var isGlassesScreen: Bool {
        Glasses.isGlassesScreen(name: localizedName, builtIn: displayID.map { CGDisplayIsBuiltin($0) != 0 } ?? false,
                                airOnUsb: NSScreen.airOnUsb, usbName: NSScreen.glassesUsbName)
    }

    /// Whether this is one of Pocket XR's own floating screens (which can only be seen in the glasses).
    var isPocketXRScreen: Bool { localizedName.hasPrefix("Pocket XR") }

    /// Whether Pocket XR may show a window on this screen: every screen except the glasses' own display, which the app
    /// covers with its picture. A floating screen is one of them: the user may be working in the glasses.
    var canShowWindow: Bool { !isGlassesScreen }

    /// Whether this is one of the Mac's own screens: not the glasses' display and not one of Pocket XR's floating
    /// screens (which can only be seen in the glasses).
    var isMacScreen: Bool { !isGlassesScreen && !isPocketXRScreen }

    /// The glasses' display: a screen whose name says XREAL, VITURE, XBX and the like, or is the glasses' USB product
    /// name, or "Air" while an Air is on USB.
    static var glasses: NSScreen? {
        screens.first { $0.isGlassesScreen }
    }

    /// The Mac's own screens, the fallback for Pocket XR's windows: every screen that is neither the glasses' display
    /// nor one of Pocket XR's floating screens.
    static var macScreens: [NSScreen] {
        screens.filter(\.isMacScreen)
    }

    /// The screens Pocket XR may show a window on.
    static var windowScreens: [NSScreen] {
        screens.filter(\.canShowWindow)
    }

    /// The screen under the pointer, if Pocket XR may show a window on it: the glasses' display is left out.
    static var underPointer: NSScreen? {
        let point = NSEvent.mouseLocation
        return windowScreens.first { $0.frame.contains(point) }
    }

    /// The Mac's own screen, where Pocket XR's windows fall back to: the built-in one, else the first that is neither
    /// the glasses nor one of Pocket XR's floating screens (which can only be seen in the glasses).
    static var own: NSScreen? {
        let real = macScreens
        return real.first { $0.displayID.map { CGDisplayIsBuiltin($0) != 0 } ?? false } ?? real.first ?? main
    }
}

extension NSWindow {
    /// Whether the window's middle is on a screen Pocket XR may show it on. Any of them will do: an external monitor
    /// and a floating screen in the glasses are as valid as the built-in screen.
    var isOnWindowScreen: Bool {
        let mid = NSPoint(x: frame.midX, y: frame.midY)
        return NSScreen.windowScreens.contains { $0.frame.contains(mid) }
    }

    /// Whether the window is already on [screen], by display rather than by NSScreen object.
    func isOn(_ screen: NSScreen) -> Bool {
        guard let current = self.screen else { return false }
        if let a = current.displayID, let b = screen.displayID { return a == b }
        return current.frame == screen.frame
    }

    /// Puts the window in the middle of [screen] when Pocket XR may show a window there and it is not the screen the
    /// window is already on. A window already there keeps the place the user gave it.
    func place(on screen: NSScreen?) {
        guard let screen, screen.canShowWindow, !isOn(screen) else { return }
        centre(on: screen)
    }

    /// Keeps a shown window on a screen Pocket XR may show it on. macOS moves windows about when displays come and go,
    /// as they do when the glasses are plugged in and switch to 3D; one left on the glasses' own display cannot be seen
    /// (the tour was, 16 Nov 2026). An external monitor or a floating screen the user is working on is fine.
    func keepOnWindowScreen(_ what: String) {
        guard isVisible else { return }
        if isOnWindowScreen { return }
        guard let own = NSScreen.own else { return }
        plog("\(what): was on \(screen?.localizedName ?? "no screen"), moved to \(own.localizedName)")
        centre(on: own)
        orderFrontRegardless()
    }

    func centre(on screen: NSScreen?) {
        guard let area = screen?.visibleFrame else { center(); return }
        let size = frame.size
        setFrameOrigin(NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2))
    }
}
