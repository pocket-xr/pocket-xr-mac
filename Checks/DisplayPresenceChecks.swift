import Foundation

// DisplayPresence: glasses wired up but taken off the desktop by Control Center's Screen Mirroring (19 Dec 2026).

func displayPresenceChecks() {
    typealias Id = DisplayPresence.Id
    let glasses = Id(vendor: 0x3647, product: 0x3138) // XBX A01+, as CoreGraphics gave it
    let monitor = Id(vendor: 0x06b3, product: 0x32ac) // ASUS XG32UQ
    let panel = Id(vendor: 0x0610, product: 0xa03a)

    check(DisplayPresence.id(edidUUID: "36473831-0000-0000-0124-0104A5E28D78") == glasses,
          "the XBX A01+'s EDID UUID gives CoreGraphics' maker and product (the product's bytes swapped)")
    check(DisplayPresence.id(edidUUID: "06B3AC32-0000-0000-0120-010380462778") == monitor, "the XG32UQ's too")
    check(DisplayPresence.id(edidUUID: "") == nil, "an empty EDID UUID is none")
    check(DisplayPresence.id(edidUUID: "3647383") == nil, "a short one is none")
    check(DisplayPresence.id(edidUUID: "36473831") == nil, "one with nothing after the first part is none")
    check(DisplayPresence.id(edidUUID: "XYZ73831-0000") == nil, "one that is not hex is none")

    check(DisplayPresence.hidden(connected: [monitor, glasses], online: [monitor, glasses]).isEmpty,
          "nothing is hidden when every wired display is listed")
    check(DisplayPresence.hidden(connected: [monitor, glasses], online: [monitor]) == [glasses], "the unlisted one is hidden")
    check(DisplayPresence.hidden(connected: [monitor, monitor], online: [monitor]) == [monitor],
          "two of the same monitor with one listed leave one hidden")
    check(DisplayPresence.hidden(connected: [monitor], online: [monitor, Id(vendor: 0x5058, product: 0x100)]).isEmpty,
          "a listed display that is not wired (Pocket XR's own) hides nothing")

    check(DisplayPresence.offDesktopGlasses(glassesOnUsb: true, glassesScreenListed: false,
                                            connected: [monitor, glasses], online: [monitor]) == glasses,
          "glasses on USB, wired, not listed: taken off the desktop")
    check(DisplayPresence.offDesktopGlasses(glassesOnUsb: false, glassesScreenListed: false,
                                            connected: [monitor, glasses], online: [monitor]) == nil,
          "nothing on USB: not the glasses")
    check(DisplayPresence.offDesktopGlasses(glassesOnUsb: true, glassesScreenListed: true,
                                            connected: [monitor, glasses], online: [monitor]) == nil,
          "a glasses screen listed: nothing to say")
    check(DisplayPresence.offDesktopGlasses(glassesOnUsb: true, glassesScreenListed: false,
                                            connected: [monitor], online: [monitor]) == nil,
          "glasses on USB with no display link (behind a USB hub, or still coming): not taken off the desktop")
    check(DisplayPresence.offDesktopGlasses(glassesOnUsb: true, glassesScreenListed: false,
                                            connected: [panel, monitor], online: [monitor]) == nil,
          "a closed MacBook's built-in panel is never taken for the glasses")
    check(DisplayPresence.offDesktopGlasses(glassesOnUsb: true, glassesScreenListed: false,
                                            connected: [monitor, glasses, Id(vendor: 0x1e6d, product: 0x5b11)],
                                            online: [monitor]) == nil,
          "two unlisted displays: which one is the glasses is not known")
}
