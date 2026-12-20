import AppKit
import PocketXRCore

// Pocket mode. On the phone it is a black, locked screen for walking about with the phone in a pocket. On a Mac the
// same idea is: everything lives in the glasses. While it is on, the Mac's own screens are not a desktop of their own:
// they mirror the first floating screen as copies and are then turned off, so macOS puts no windows or pointer on a
// separate Mac screen and the panel is really dark (the display arrangement lives in VirtualDisplays). What is left
// here is the watch that leaves by itself when there is nothing left to look at: the floating screens gone, or the
// glasses' display gone for 5 seconds.
//
// Ways out: the shortcut, the menu, the launcher in the glasses, the switch in Settings (all through
// AppActions.setPocketMode), and unplugging the glasses. There is no hold on the Mac's own screen any more: with the
// screen mirroring a floating screen there is no separate Mac screen to hold on.

/// Pocket mode: the Mac's own screens mirror the first floating screen, everything lives in the glasses.
@MainActor
final class PocketMode {
    private let state: AppState
    private weak var actions: AppActions?
    private var timer: Timer?
    private var watch = PocketWatch()

    init(state: AppState, actions: AppActions) {
        self.state = state
        self.actions = actions
    }

    func set(_ on: Bool) {
        if on { enter() } else { leave() }
    }

    private func enter() {
        guard timer == nil else { return }
        watch = PocketWatch()
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    private func leave() {
        timer?.invalidate()
        timer = nil
        if state.pocketMode { state.pocketMode = false }
    }

    private func tick() {
        guard timer != nil else { return }
        let now: Double = ProcessInfo.processInfo.systemUptime
        let step = watch.step(now: now, floatingScreens: state.virtualScreens, glassesPresent: NSScreen.glasses != nil)
        switch step {
        case .stay:
            break
        case .leave(let why):
            let reason = why == .noScreens
                ? "left by itself, the floating screens are gone"
                : "left by itself, the glasses' display has been gone for 5 s"
            plog("Pocket mode: \(reason)")
            actions?.setPocketMode(false)
            if timer != nil { leave() }
        }
    }
}
