import Foundation

// 0.5.17, from a Reddit report (an XREAL Aura plugged into a MacBook Pro M3 Pro, 2 Dec 2026): "for awhile, I thought I
// lost my cursor", text "very pixelated" with the screens smaller than about 90 %, and a far-sighted user who cannot
// read the laptop's own screen and asked for it in the glasses.

/// How many samples a side the renderer takes of a screen's picture for one glasses pixel. A screen drawn smaller than
/// its own pixels (a 1920 pixel screen across fewer than 1920 glasses pixels) used to be read with one bilinear sample:
/// most screen pixels were skipped, so text broke up. Now the samples cover the whole glasses pixel. The Metal shader
/// in Renderer works this out itself, the same way; this is the rule written down where the checks can reach it.
///
/// Three samples a side (nine in all) are the most by default: 16:9 HiDPI at 120 Hz keeps text and small details
/// smooth with 3 x 3. The low performance setting takes one a side (one sample), for a lighter GPU load on modest
/// Macs; text and small details then look jagged or shimmer on screens drawn smaller than their pixels.
public enum ScreenSampling {
    /// The most samples a side by default (nine in all).
    public static let mostTaps = 3
    /// The samples a side in the low performance setting (one in all).
    public static let mostTapsLowPerformance = 1

    /// [texelsPerPixel]: how many screen pixels one glasses pixel spans, along its longer side. At or below 1 (the
    /// screen drawn at its size or larger) one sample, as before; above it, one to [cap] a side.
    public static func taps(texelsPerPixel: Double, cap: Int = mostTaps) -> Int {
        guard texelsPerPixel.isFinite, texelsPerPixel > 1 else { return 1 }
        return min(max(Int(texelsPerPixel.rounded(.up)), 1), cap)
    }
}

/// A ring drawn in the glasses where the pointer is, for a moment after it arrives on a floating screen, so it is
/// found at once on screens that are small or far away.
public enum PointerLocator {
    /// How long the ring shows, seconds.
    public static let seconds = 1.2
    /// The ring's radius as it starts and as it ends, in a screen's own pixels at 1080 high.
    public static let startRadius = 150.0
    public static let endRadius = 36.0

    /// Shown when the pointer comes onto a floating screen from anywhere that is not one (the Mac's own screen, or
    /// at the start), not when it crosses from one floating screen to the next.
    public static func shows(from: Int?, to: Int?) -> Bool { from == nil && to != nil }

    /// 1 as it starts, easing to 0 at [seconds]; 0 before and after.
    public static func strength(sinceS: Double) -> Double {
        guard sinceS.isFinite, sinceS >= 0, sinceS < seconds else { return 0 }
        let t = sinceS / seconds
        return 1 - t * t
    }

    /// The ring closes in on the pointer.
    public static func radius(sinceS: Double) -> Double {
        let t = min(max(sinceS.isFinite ? sinceS / seconds : 1, 0), 1)
        let ease = 1 - (1 - t) * (1 - t)
        return startRadius + (endRadius - startRadius) * ease
    }
}

/// "This Mac's screen in the glasses": one more screen in the Space showing the Mac's own screen (a copy, as macOS's
/// mirroring would make), to the left of the floating screens, where macOS has it. The floating screens keep their
/// numbers 0 to n - 1, so everything that goes by them (the pointer, Quick pointer, PC screens) is unchanged; the
/// Mac's screen is the one after them.
public enum OwnScreenPanel {
    /// The shapes to lay out: the Mac's screen first, so the layout puts it on the left, then the floating screens.
    public static func aspects(floating: [Double], own: Double?) -> [Double] {
        guard let own, own.isFinite, own > 0 else { return floating }
        return [own] + floating
    }

    /// Placements laid out from [aspects] (the Mac's screen first) put back in the screens' order: the floating
    /// screens first, the Mac's screen last.
    public static func ownLast<T>(_ laidOut: [T], hasOwn: Bool) -> [T] {
        guard hasOwn, laidOut.count > 1 else { return laidOut }
        return Array(laidOut.dropFirst()) + [laidOut[0]]
    }

    /// The least and greatest turn of the head among [panels], degrees: how far Head scroll slides the row. With the
    /// Mac's screen kept last but shown on the left, the first and last screens are no longer the row's two ends.
    public static func yawRange(_ panels: [PanelPlacement]) -> (lowDeg: Double, highDeg: Double)? {
        guard let first = panels.first else { return nil }
        var low = first.yawDeg, high = first.yawDeg
        for p in panels.dropFirst() {
            low = min(low, p.yawDeg)
            high = max(high, p.yawDeg)
        }
        return (lowDeg: low, highDeg: high)
    }
}
