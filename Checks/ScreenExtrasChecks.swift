import Foundation

// 0.5.17: sampling a screen drawn smaller than its pixels, the pointer's ring, and the Mac's own screen in the Space.

func screenExtrasChecks() {
    // Sampling
    check(ScreenSampling.taps(texelsPerPixel: 0.6) == 1, "a screen drawn larger than its pixels: one sample, as before")
    check(ScreenSampling.taps(texelsPerPixel: 1) == 1, "drawn at its own size: one sample")
    check(ScreenSampling.taps(texelsPerPixel: 1.1) == 2, "a little smaller: two a side")
    // The Aura in Steady mode: three 1920 pixel screens across a 3840 picture at 100 %, about 1229 pixels each.
    check(ScreenSampling.taps(texelsPerPixel: 1920.0 / 1229) == 2, "three screens in Steady mode: two a side")
    check(ScreenSampling.taps(texelsPerPixel: 2.4) == 3, "under half size: three a side")
    check(ScreenSampling.taps(texelsPerPixel: 9) == ScreenSampling.mostTaps, "very small: no more than the most")
    check(ScreenSampling.taps(texelsPerPixel: 2.4, cap: ScreenSampling.mostTapsLowPerformance) == 1,
          "low performance: one sample")
    check(ScreenSampling.taps(texelsPerPixel: .nan) == 1, "no size known: one sample")

    // The pointer's ring
    check(PointerLocator.shows(from: nil, to: 0), "from the Mac's own screen onto a floating screen: the ring")
    check(!PointerLocator.shows(from: 0, to: 1), "from one floating screen to the next: no ring")
    check(!PointerLocator.shows(from: 1, to: nil), "back onto the Mac's screen: no ring")
    check(near(PointerLocator.strength(sinceS: 0), 1), "full as it starts")
    check(PointerLocator.strength(sinceS: 0.6) > 0 && PointerLocator.strength(sinceS: 0.6) < 1, "fading")
    check(PointerLocator.strength(sinceS: PointerLocator.seconds) == 0, "gone when its time is up")
    check(PointerLocator.strength(sinceS: -1) == 0, "nothing before it starts")
    check(near(PointerLocator.radius(sinceS: 0), PointerLocator.startRadius), "starts wide")
    check(near(PointerLocator.radius(sinceS: 99), PointerLocator.endRadius), "ends close round the pointer")
    check(PointerLocator.radius(sinceS: 0.3) < PointerLocator.startRadius && PointerLocator.radius(sinceS: 0.3) > PointerLocator.endRadius,
          "closes in")

    // The Mac's own screen in the Space
    check(OwnScreenPanel.aspects(floating: [1.78, 1.78], own: 1.54) == [1.54, 1.78, 1.78], "the Mac's screen is laid out first, on the left")
    check(OwnScreenPanel.aspects(floating: [1.78], own: nil) == [1.78], "off: the floating screens only")
    check(OwnScreenPanel.aspects(floating: [1.78], own: 0) == [1.78], "a screen of no size is not added")
    check(OwnScreenPanel.ownLast(["own", "a", "b"], hasOwn: true) == ["a", "b", "own"], "the floating screens keep their numbers, the Mac's comes last")
    check(OwnScreenPanel.ownLast(["a", "b"], hasOwn: false) == ["a", "b"], "off: unchanged")
    let row = SpaceLayout.arrange(layout: .row, aspects: OwnScreenPanel.aspects(floating: [16.0 / 9, 16.0 / 9], own: 1.54),
                                  widthDeg: 40, distance: 1.4, curve: 0)
    let placed = OwnScreenPanel.ownLast(row, hasOwn: true)
    if placed.count == 3 {
        check(placed[2].yawDeg > placed[0].yawDeg && placed[2].yawDeg > placed[1].yawDeg, "in a row the Mac's screen is left of the floating screens")
    } else {
        check(false, "three screens laid out")
    }

    // Head scroll's range with the Mac's screen shown: it is kept last but sits on the left, so the row's ends are not
    // its first and last screens. From those two alone the rightmost floating screen was out of reach in Steady mode.
    check(OwnScreenPanel.yawRange([]) == nil, "no screens: no range")
    if placed.count == 3, let ends = OwnScreenPanel.yawRange(placed) {
        check(near(ends.lowDeg, placed[1].yawDeg) && near(ends.highDeg, placed[2].yawDeg), "the range runs from the rightmost floating screen to the Mac's screen")
        check(ends.lowDeg < min(placed[0].yawDeg, placed[2].yawDeg), "the first and the last screens alone would stop short of the rightmost")
    } else {
        check(false, "a range for three screens")
    }
    if let plain = OwnScreenPanel.yawRange(SpaceLayout.arrange(layout: .row, aspects: [16.0 / 9, 16.0 / 9, 16.0 / 9], widthDeg: 40, distance: 1.4, curve: 0)) {
        check(near(plain.lowDeg, -42) && near(plain.highDeg, 42), "without it, a row's range is its first and last screens, as before")
    } else {
        check(false, "a range for a plain row")
    }

    // The setting: off in an older settings file, and kept.
    let old = try? JSONDecoder().decode(SpaceSettings.self, from: Data(#"{"screens": 2}"#.utf8))
    check(old?.ownScreenInGlasses == false, "the Mac's screen in the glasses is off in an older settings file")
    var on = SpaceSettings()
    on.ownScreenInGlasses = true
    let back = try? JSONDecoder().decode(SpaceSettings.self, from: JSONEncoder().encode(on))
    check(back?.ownScreenInGlasses == true, "on is kept")
}
