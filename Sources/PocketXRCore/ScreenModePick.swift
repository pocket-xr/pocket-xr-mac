import Foundation

/// One of the modes macOS lists for a floating screen: its size in points, its pixels, and its rate (0 when macOS
/// gives none).
public struct ScreenModeOffer: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var hz: Double

    public init(width: Int, height: Int, pixelWidth: Int, pixelHeight: Int, hz: Double) {
        self.width = width
        self.height = height
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.hz = hz
    }

    /// Twice the pixels or more each way: text and pictures are drawn at double size.
    public var hiDPI: Bool { pixelWidth >= width * 2 && pixelHeight >= height * 2 }

    public var words: String {
        "\(width)x\(height)\(hiDPI ? " HiDPI" : "")\(hz > 0 ? " \(Int(hz.rounded())) Hz" : "")"
    }
}

/// Which of the modes macOS lists for a floating screen gives the size Pocket XR asked for.
///
/// A tester's MacBook Air M1 (macOS 27, December 2026) had Readability on, which asks for 1440x810 points in HiDPI.
/// macOS opened the screen at 2880x1620 points instead, all of its pixels and no doubling, so everything on it was
/// half the size meant. Pocket XR now looks at the mode it was given and picks the one it asked for.
public enum ScreenModePick {
    /// What to do about a screen now in mode [now], asked to be [width] x [height] points with or without [hiDPI].
    public enum Choice: Equatable, Sendable {
        /// It already is as asked.
        case keep
        /// The mode to change to: its index in the list handed in.
        case change(Int)
        /// macOS lists no mode of the size asked for.
        case missing
    }

    public static func choose(now: ScreenModeOffer, width: Int, height: Int, hiDPI: Bool, hz: Int,
                              offers: [ScreenModeOffer]) -> Choice {
        func rightSize(_ m: ScreenModeOffer) -> Bool { m.width == width && m.height == height }
        if rightSize(now) && (now.hiDPI || !hiDPI) { return .keep }
        let sized = offers.indices.filter { rightSize(offers[$0]) }
        // The sharpness asked for, else the right size without it: text the right size matters more than sharp text.
        let sharp = sized.filter { offers[$0].hiDPI == hiDPI }
        let from = sharp.isEmpty ? sized : sharp
        // Changing to a mode that is no better than the one it has would only make the screens blink.
        if sharp.isEmpty && rightSize(now) { return .keep }
        let nearest = from.min { abs(offers[$0].hz - Double(hz)) < abs(offers[$1].hz - Double(hz)) }
        return nearest.map { .change($0) } ?? .missing
    }

    /// Whether a screen asked for in HiDPI is in the mode macOS falls back to: all of its pixels and no doubling.
    public static func undoubled(now: ScreenModeOffer, width: Int, height: Int, hiDPI: Bool) -> Bool {
        hiDPI && !now.hiDPI && now.width == width * 2 && now.height == height * 2
    }

    /// The listed modes for the log, each size once.
    public static func words(_ offers: [ScreenModeOffer]) -> String {
        var seen = [String]()
        for o in offers where !seen.contains(o.words) { seen.append(o.words) }
        return seen.isEmpty ? "none" : seen.joined(separator: ", ")
    }
}
