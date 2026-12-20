import Foundation

// Pocket mode's display plan: the Mac's own screens mirror the first floating screen, and the floating screens take
// the desktop from the origin.

func pocketDisplaysChecks() {
    let a = PocketDisplays.Floating(id: 10, width: 1920, height: 1080)
    let b = PocketDisplays.Floating(id: 11, width: 1920, height: 1080)
    let row = SpaceLayout.row(aspects: [16.0 / 9, 16.0 / 9], widthDeg: 40, distance: 1.4)

    let normal = PocketDisplays.plan(floating: [a, b], hasGlasses: true, panels: row, pocket: false, ownWidth: 1440)
    check(normal.floating == [.init(id: 10, x: 1440, y: 0), .init(id: 11, x: 1440 + 1920, y: 0)],
          "pocket displays: normally the floating screens sit to the right of the Mac's screen")
    check(normal.glasses == PocketDisplays.Offset(x: 1440 + 3840, y: 1080), "pocket displays: the glasses sit corner to corner")
    check(normal.mirrorMaster == nil, "pocket displays: nothing mirrors in normal mode")

    let pocket = PocketDisplays.plan(floating: [a, b], hasGlasses: true, panels: row, pocket: true, ownWidth: 1440)
    check(pocket.floating == [.init(id: 10, x: 0, y: 0), .init(id: 11, x: 1920, y: 0)],
          "pocket displays: in Pocket mode the floating screens start at the origin")
    check(pocket.glasses == PocketDisplays.Offset(x: 3840, y: 1080),
          "pocket displays: the glasses stay corner to corner without the Mac's screen room")
    check(pocket.mirrorMaster == 10, "pocket displays: the Mac's own screens mirror the first floating screen")

    // Stacked screens keep their vertical arrangement and the first screen still leads the mirror.
    let stacked = [PanelPlacement(yawDeg: 0, pitchDeg: 20, widthDeg: 40, aspect: 16.0 / 9, distance: 1.4),
                   PanelPlacement(yawDeg: 0, pitchDeg: -20, widthDeg: 40, aspect: 16.0 / 9, distance: 1.4)]
    let tall = PocketDisplays.plan(floating: [a, b], hasGlasses: false, panels: stacked, pocket: true, ownWidth: 1440)
    check(tall.floating == [.init(id: 10, x: 0, y: 0), .init(id: 11, x: 0, y: 1080)],
          "pocket displays: stacked floating screens go above and below in Pocket mode too")
    check(tall.glasses == nil, "pocket displays: no glasses screen, no corner")
    check(tall.mirrorMaster == 10, "pocket displays: the first floating screen is still the mirror master")

    let one = PocketDisplays.plan(floating: [a], hasGlasses: true, panels: [], pocket: true, ownWidth: 1440)
    check(one.floating == [.init(id: 10, x: 0, y: 0)] && one.mirrorMaster == 10,
          "pocket displays: one floating screen sits at the origin and takes the mirror")
    check(one.glasses == PocketDisplays.Offset(x: 1920, y: 1080), "pocket displays: one screen still puts the glasses at its corner")

    let none = PocketDisplays.plan(floating: [], hasGlasses: true, panels: [], pocket: true, ownWidth: 1440)
    check(none.floating.isEmpty && none.mirrorMaster == nil, "pocket displays: no floating screen, no mirror master")
    check(none.glasses == PocketDisplays.Offset(x: 0, y: 0), "pocket displays: with no floating screen the glasses sit at the origin")
}
