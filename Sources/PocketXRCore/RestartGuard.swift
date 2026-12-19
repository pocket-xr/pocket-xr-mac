import Foundation

/// Whether Pocket XR may start itself again on its own (the glasses coming back after the virtual displays were
/// removed), so that it can never do so in a loop.
///
/// 19 Dec 2026, an XBX A01+ on an M4 Mac mini (macOS 27.2): Control Center's Screen Mirroring had taken the glasses'
/// display off the desktop (an "independent output", inactive and not even in the online display list) and macOS kept
/// that, permanently, for the set "Mac's monitor + glasses + Pocket XR's virtual display". Each time Pocket XR made its
/// virtual display (the same vendor, product and serial every time) macOS matched the set and took the glasses away;
/// 25 s later the virtual display was removed, the glasses came back, and Pocket XR started again, every 27 s without
/// end. Screen Mirroring (menu bar or Control Center), the glasses, Extend Display undoes it. A restart asked for by the person (the menu's Restart) is not counted and is always allowed.
public enum RestartGuard {
    /// At most this many automatic restarts within [windowS] seconds.
    public static let most = 3
    public static let windowS = 180.0

    /// The earlier automatic restarts still inside the window at [now] (seconds since 1970), newest last.
    public static func recent(_ times: [Double], now: Double) -> [Double] {
        times.filter { now - $0 >= 0 && now - $0 < windowS }.sorted()
    }

    /// Whether one more automatic restart is allowed at [now], given the earlier ones' [times].
    public static func allowed(_ times: [Double], now: Double) -> Bool {
        recent(times, now: now).count < most
    }
}
