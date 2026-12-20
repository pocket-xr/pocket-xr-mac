import Foundation

// RestartGuard: Pocket XR never starts itself again in a loop (an XBX A01+ on an M4 Mac mini, 19 Dec 2026: every 27 s).

func restartChecks() {
    let now = 1_000_000.0
    check(RestartGuard.allowed([], now: now), "the first automatic restart is allowed")
    check(RestartGuard.allowed([now - 27, now - 54], now: now), "a third within the window is allowed")
    check(!RestartGuard.allowed([now - 27, now - 54, now - 81], now: now), "a fourth within 180 s is held back")
    check(RestartGuard.allowed([now - 200, now - 300, now - 400], now: now), "restarts older than the window do not count")
    check(RestartGuard.recent([now - 10, now - 500, now + 5, now - 20], now: now) == [now - 20, now - 10],
          "only the window's restarts, oldest first; one in the future (a clock change) is dropped")
    // The loop as it was: a restart every 27 s from the first. The guard lets three go, then holds the fourth.
    var times = [Double]()
    var t = now
    var restarts = 0
    for _ in 0..<10 {
        if RestartGuard.allowed(times, now: t) {
            times = RestartGuard.recent(times, now: t) + [t]
            restarts += 1
        } else {
            break
        }
        t += 27
    }
    check(restarts == RestartGuard.most, "a restart every 27 s stops after \(RestartGuard.most)")
}
