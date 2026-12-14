import Foundation
import simd

/// The maths of the 2D mode view: a screen's logical pixels, the glasses' pixels a degree, and where a screen's
/// rectangle sits in the glasses' picture when the head has turned. No projection, no curve, no perspective: the
/// picture is a rectangle translated by the head, not a panel seen in space.
public enum FlatLayout {
    /// The 2D scale's range: half the screen's own resolution to twice it. 1 is its own logical resolution.
    public static let minScale = 0.5
    public static let maxScale = 2.0

    /// Pixels a degree across and up for a glasses picture [viewportWidth] by [viewportHeight] pixels with the
    /// vertical field [fovYDeg] (GlassesOptics.fovYDeg). The horizontal field follows the picture's shape.
    public static func pixelsPerDegree(fovYDeg: Double, viewportWidth: Int, viewportHeight: Int) -> (x: Double, y: Double) {
        let w = max(Double(viewportWidth), 1)
        let h = max(Double(viewportHeight), 1)
        let fov = fovYDeg.isFinite && fovYDeg > 0 ? fovYDeg : GlassesOptics.auraFovYDeg
        let hfov = 2 * atan(tan(fov * .pi / 360) * (w / h)) * 180 / .pi
        return (w / max(hfov, 1e-6), h / fov)
    }

    /// A screen's size in the glasses' picture, pixels: its logical size times [scale], kept to the allowed range.
    public static func size(logical: (width: Int, height: Int), scale: Double) -> SIMD2<Double> {
        let s = clampedScale(scale)
        return SIMD2(Double(max(logical.width, 1)) * s, Double(max(logical.height, 1)) * s)
    }

    /// The screen's rectangle in the glasses' picture, pixels, its top left at (0, 0): its centre is the picture's
    /// centre moved by the screen's turn from the head, [placementYawDeg] and [placementPitchDeg] minus the head's,
    /// in pixels a degree. The screen is pinned by its own yaw and pitch; a screen larger than the picture extends
    /// past it, and a screen turned away goes off it. There is no clamp: an off-screen screen stays off-screen until
    /// the head comes back or Recentre brings it around.
    public static func rect(placementYawDeg: Double, placementPitchDeg: Double, headYawDeg: Double, headPitchDeg: Double,
                            logical: (width: Int, height: Int), scale: Double,
                            ppd: (x: Double, y: Double), viewport: (width: Int, height: Int)) -> SIMD4<Double> {
        let s = size(logical: logical, scale: scale)
        let dyaw = (placementYawDeg.isFinite ? placementYawDeg : 0) - (headYawDeg.isFinite ? headYawDeg : 0)
        let dpitch = (placementPitchDeg.isFinite ? placementPitchDeg : 0) - (headPitchDeg.isFinite ? headPitchDeg : 0)
        let cx = Double(max(viewport.width, 1)) / 2 - dyaw * ppd.x
        let cy = Double(max(viewport.height, 1)) / 2 - dpitch * ppd.y
        return SIMD4(cx - s.x / 2, cy - s.y / 2, s.x, s.y)
    }

    /// The angular width a screen takes in the Space, degrees: its logical width times the scale, at [ppdX] pixels a
    /// degree. The layout uses it in 2D mode so the pointer, the map and the picture agree on the screen's size.
    public static func widthDeg(logicalWidth: Int, scale: Double, ppdX: Double) -> Double {
        guard ppdX.isFinite, ppdX > 0 else { return 40 }
        return Double(max(logicalWidth, 1)) * clampedScale(scale) / ppdX
    }

    /// A row of screens side by side, in the order given, each at its own angular width [widthsDeg], with [gapDeg]
    /// of clear space between neighbours and the whole row centred on straight ahead (yaw 0). The first screen sits
    /// on the left (its yaw is the largest, left positive), as SpaceLayout.row has it. Widths and aspects must be
    /// the same length; extra entries are ignored.
    public static func row(widthsDeg: [Double], aspects: [Double], distance: Double,
                           gapDeg: Double = SpaceLayout.gapDeg) -> [PanelPlacement] {
        let n = min(widthsDeg.count, aspects.count)
        guard n > 0 else { return [] }
        let widths = widthsDeg.prefix(n).map { $0.isFinite && $0 > 0 ? $0 : 1 }
        let gap = gapDeg.isFinite ? max(gapDeg, 0) : 0
        let total = widths.reduce(0, +) + gap * Double(max(n - 1, 0))
        var edge = total / 2 // the left edge of the next screen, yaw left positive
        var out = [PanelPlacement]()
        out.reserveCapacity(n)
        for i in 0..<n {
            let w = widths[i]
            out.append(PanelPlacement(yawDeg: edge - w / 2, widthDeg: w, aspect: aspects[i], distance: distance, curve: 0))
            edge -= w + gap
        }
        return out
    }

    public static func clampedScale(_ scale: Double) -> Double {
        let s = scale.isFinite ? scale : 1
        return min(max(s, minScale), maxScale)
    }
}
