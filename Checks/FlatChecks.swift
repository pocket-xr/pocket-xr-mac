import Foundation

// Flat 2D: the picture is a rectangle placed by the head, never a panel projected in space. These check the maths
// that the renderer, the layout and the pointer share, and the settings' defaults and bounds.

func flatChecks() {
    // A 1920 x 1080 glasses picture at a 38 degree vertical field: about 30.3 pixels a degree across and 28.4 up.
    let ppd = FlatLayout.pixelsPerDegree(fovYDeg: 38, viewportWidth: 1920, viewportHeight: 1080)
    let hfov = 2 * atan(tan(38 * .pi / 360) * (1920.0 / 1080.0)) * 180 / .pi
    check(near(ppd.x, 1920 / hfov, 1e-9), "Flat 2D: pixels a degree across from the glasses' field and shape")
    check(near(ppd.y, 1080 / 38, 1e-9), "Flat 2D: pixels a degree up from the glasses' field")

    // A screen at its own logical resolution and scale 1 is exactly the viewport, centred, with the head and the
    // screen both straight ahead.
    let logical = (width: 1920, height: 1080)
    let centred = FlatLayout.rect(placementYawDeg: 0, placementPitchDeg: 0, headYawDeg: 0, headPitchDeg: 0,
                                  logical: logical, scale: 1, ppd: ppd, viewport: (1920, 1080))
    check(near(centred.x, 0) && near(centred.y, 0) && near(centred.z, 1920) && near(centred.w, 1080),
          "Flat 2D: 1920 x 1080 at scale 1 is the whole viewport, at the pixel")

    // Half size is centred with black around; twice size is larger than the viewport and clipped by it.
    let half = FlatLayout.rect(placementYawDeg: 0, placementPitchDeg: 0, headYawDeg: 0, headPitchDeg: 0,
                               logical: logical, scale: 0.5, ppd: ppd, viewport: (1920, 1080))
    check(near(half.x, 480) && near(half.y, 270) && near(half.z, 960) && near(half.w, 540),
          "Flat 2D: half scale is centred at 960 x 540 in the viewport")
    let twice = FlatLayout.rect(placementYawDeg: 0, placementPitchDeg: 0, headYawDeg: 0, headPitchDeg: 0,
                                logical: logical, scale: 2, ppd: ppd, viewport: (1920, 1080))
    check(near(twice.x, -960) && near(twice.y, -540) && near(twice.z, 3840) && near(twice.w, 2160),
          "Flat 2D: twice scale is 3840 x 2160 around the centre, past the glasses")

    // Turning the head moves the rectangle the other way: a screen pinned to the left of the head sits left of the
    // centre; a head turned left by the same amount brings it dead centre.
    let left = FlatLayout.rect(placementYawDeg: 10, placementPitchDeg: 0, headYawDeg: 0, headPitchDeg: 0,
                               logical: logical, scale: 1, ppd: ppd, viewport: (1920, 1080))
    check(near(left.x, -10 * ppd.x), "Flat 2D: a screen 10 degrees left sits 10 degrees left of the centre")
    let looked = FlatLayout.rect(placementYawDeg: 10, placementPitchDeg: 0, headYawDeg: 10, headPitchDeg: 0,
                                 logical: logical, scale: 1, ppd: ppd, viewport: (1920, 1080))
    check(near(looked.x, 0) && near(looked.y, 0), "Flat 2D: looking at the screen puts it back in the centre")
    let up = FlatLayout.rect(placementYawDeg: 0, placementPitchDeg: 10, headYawDeg: 0, headPitchDeg: 0,
                              logical: logical, scale: 1, ppd: ppd, viewport: (1920, 1080))
    check(near(up.y, -10 * ppd.y), "Flat 2D: a screen 10 degrees up sits 10 degrees up")

    // The width the layout gives a screen agrees with the pixels it is drawn at: 1920 at 1.0 is the whole field,
    // 3840 twice it, and the scale is kept to its range.
    let hfovDeg = FlatLayout.widthDeg(logicalWidth: 1920, scale: 1, ppdX: ppd.x)
    check(near(hfovDeg, hfov, 1e-9), "Flat 2D: 1920 pixels at scale 1 is the glasses' width in degrees")
    check(near(FlatLayout.widthDeg(logicalWidth: 1920, scale: 2, ppdX: ppd.x), 2 * hfovDeg, 1e-9),
          "Flat 2D: twice the scale is twice the width in degrees")
    check(FlatLayout.clampedScale(0.1) == FlatLayout.minScale, "Flat 2D: a scale under the range is kept at its floor")
    check(FlatLayout.clampedScale(9) == FlatLayout.maxScale, "Flat 2D: a scale over the range is kept at its ceiling")
    check(FlatLayout.clampedScale(.nan) == 1, "Flat 2D: an unknown scale is its own resolution")

    // Screens of different widths, the Mac's own screen beside a floating one, sit in a row with a clear gap: neither
    // overlaps the other. With widths 30 and 60 degrees and a 2 degree gap the centres are 31 and -16 degrees, and
    // their facing edges are 16 and 14 degrees (2 degrees apart).
    let row = FlatLayout.row(widthsDeg: [30, 60], aspects: [1.5, 2.667], distance: 1.4, gapDeg: 2)
    check(row.count == 2, "2D row: one placement for each screen")
    if row.count == 2 {
        check(near(row[0].yawDeg, 31) && near(row[1].yawDeg, -16), "2D row: each screen is centred on its own width")
        let rightEdge = row[0].yawDeg - row[0].widthDeg / 2
        let leftEdge = row[1].yawDeg + row[1].widthDeg / 2
        check(near(rightEdge - leftEdge, 2), "2D row: a clear 2 degree gap between screens of different widths")
        check(rightEdge > leftEdge, "2D row: the screens do not overlap")
    }
    let ownAndFloating = FlatLayout.row(widthsDeg: [34.8, 66.3], aspects: [1.54, 2.667], distance: 1.4, gapDeg: 2)
    if ownAndFloating.count == 2 {
        let rightEdge = ownAndFloating[0].yawDeg - ownAndFloating[0].widthDeg / 2
        let leftEdge = ownAndFloating[1].yawDeg + ownAndFloating[1].widthDeg / 2
        check(near(rightEdge - leftEdge, 2), "2D row: the Mac's own screen and a 24:9 screen have a 2 degree gap")
        check(rightEdge > leftEdge, "2D row: the Mac's own screen does not cover the floating screen")
    } else {
        check(false, "2D row: the Mac's own screen and a floating screen are both placed")
    }

    // A side by side display is never picked for Flat: the glasses would split its one picture between the eyes.
    let modes = [
        DisplayModeInfo(width: 3840, height: 1080, pixelWidth: 3840, pixelHeight: 1080, hz: 120),
        DisplayModeInfo(width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080, hz: 60),
        DisplayModeInfo(width: 960, height: 540, pixelWidth: 1920, pixelHeight: 1080, hz: 120),
    ]
    if let i = StereoMode.pick2D(modes) {
        check(!modes[i].sideBySide, "Flat 2D: a plain 2D display is picked, never side by side")
        check(modes[i].pixelWidth == 1920 && modes[i].pixelHeight == 1080, "Flat 2D: a 1920 x 1080 display is picked")
    } else {
        check(false, "Flat 2D: a 2D display is offered")
    }

    // The settings: Flat is off at its own resolution to begin with, kept to its range, and an older file takes
    // those defaults.
    let s = SpaceSettings()
    check(!s.flatView && s.flatScale == 1, "Flat 2D: off, at its own resolution, by default")
    var clamped = s
    clamped.flatScale = 0.1
    check(near(clamped.clamped.flatScale, SpaceSettings.flatScaleRange.lowerBound), "Flat 2D: the scale is clamped low")
    clamped.flatScale = 9
    check(near(clamped.clamped.flatScale, SpaceSettings.flatScaleRange.upperBound), "Flat 2D: the scale is clamped high")
    let old = #"{"screens":1}"#.data(using: .utf8)!
    let loaded = try? JSONDecoder().decode(SpaceSettings.self, from: old)
    check(loaded?.flatView == false && loaded?.flatScale == 1, "Flat 2D: an older settings file takes the defaults")
    let kept = try? JSONEncoder().encode(clamped.clamped)
    let back = kept.flatMap { try? JSONDecoder().decode(SpaceSettings.self, from: $0) }
    check(back?.flatScale == SpaceSettings.flatScaleRange.upperBound, "Flat 2D: the kept scale is kept in the settings")
}
