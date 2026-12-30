import Foundation

private func offer(_ w: Int, _ h: Int, _ k: Int, _ hz: Double) -> ScreenModeOffer {
    ScreenModeOffer(width: w, height: h, pixelWidth: w * k, pixelHeight: h * k, hz: hz)
}

/// The mode each floating screen is put in (ScreenModePick).
func screenModeChecks() {
    // Readability on a tester's M1: asked for 1440x810 HiDPI, opened at 2880x1620 points.
    let listed = [offer(2880, 1620, 1, 120), offer(1440, 810, 1, 120), offer(1440, 810, 2, 60), offer(1440, 810, 2, 120)]
    func pick(_ now: ScreenModeOffer, _ offers: [ScreenModeOffer], hz: Int = 120) -> ScreenModePick.Choice {
        ScreenModePick.choose(now: now, width: 1440, height: 810, hiDPI: true, hz: hz, offers: offers)
    }
    check(pick(listed[0], listed) == .change(3), "the asked size, HiDPI, at the asked rate")
    check(pick(listed[0], listed, hz: 60) == .change(2), "the rate nearest the one asked")
    check(pick(listed[3], listed) == .keep, "as asked already")
    check(pick(listed[2], listed) == .keep, "the rate alone is no reason to change")
    check(pick(listed[1], listed) == .change(3), "the right size but not sharp: HiDPI is taken when there is one")
    check(pick(listed[0], Array(listed.prefix(2))) == .change(1), "no HiDPI listed: the right size without it")
    check(pick(listed[1], Array(listed.prefix(2))) == .keep, "no HiDPI listed and the size is right: nothing better")
    check(pick(listed[0], [listed[0]]) == .missing, "the size is not listed")
    check(pick(listed[0], []) == .missing, "nothing listed")
    // After a 3D switch: the same fault is put right again, a size the user picked is not.
    func undoubled(_ now: ScreenModeOffer, hiDPI: Bool = true) -> Bool {
        ScreenModePick.undoubled(now: now, width: 1440, height: 810, hiDPI: hiDPI)
    }
    check(undoubled(listed[0]) && !undoubled(listed[3]) && !undoubled(offer(1280, 720, 2, 120)) && !undoubled(listed[1])
          && !undoubled(listed[0], hiDPI: false), "macOS's own fallback is told from a size the user picked")
    // Without HiDPI (Standard text).
    let plain = [offer(1920, 1080, 1, 0), offer(960, 540, 2, 0)]
    let std = ScreenModePick.choose(now: plain[1], width: 1920, height: 1080, hiDPI: false, hz: 60, offers: plain)
    check(std == .change(0), "a screen asked for without HiDPI")
    let sharper = ScreenModePick.choose(now: offer(1920, 1080, 2, 60), width: 1920, height: 1080, hiDPI: false, hz: 60, offers: plain)
    check(sharper == .keep, "sharper than asked is left alone")
    check(ScreenModePick.words([listed[3], listed[3], plain[0]]) == "1440x810 HiDPI 120 Hz, 1920x1080", "each mode once")
    check(ScreenModePick.words([]) == "none", "no modes")
}
