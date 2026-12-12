import Foundation

/// The shape of each floating screen. The width grows with the ratio, the height stays 1080 except for 16:10, so the
/// sizes are the usual monitor resolutions: 16:9 1920x1080, 16:10 1920x1200, 24:9 2880x1080, 32:9 3840x1080. They
/// are in points; Sharper text (HiDPI) draws each at twice the pixels.
public enum ScreenRatio: String, Codable, CaseIterable, Sendable {
    case ratio16x9 = "16:9"
    case ratio16x10 = "16:10"
    case ratio24x9 = "24:9"
    case ratio32x9 = "32:9"

    /// The virtual display's size in points at 100% text size.
    public var baseSize: (width: Int, height: Int) {
        switch self {
        case .ratio16x9: return (1920, 1080)
        case .ratio16x10: return (1920, 1200)
        case .ratio24x9: return (2880, 1080)
        case .ratio32x9: return (3840, 1080)
        }
    }

    /// Width over height.
    public var aspect: Double {
        let s = baseSize
        return Double(s.width) / Double(s.height)
    }

    /// A screen's size in points for [scale] percent of text, its shape kept and its sides whole and even. At 100%
    /// that is [baseSize]; a wider ratio keeps its shape when Text size gives it fewer points.
    public func size(textScale scale: Int) -> (width: Int, height: Int) {
        let s = Double(min(max(scale, 100), 400)) / 100
        let base = baseSize
        let w = Int((Double(base.width) / s / 16).rounded()) * 16
        let h = Int((Double(base.height) / s / 2).rounded()) * 2
        return (w, h)
    }
}
