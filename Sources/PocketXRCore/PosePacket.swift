import Foundation

/// A head pose sent by another program on this Mac, for glasses whose maker's software works the pose out itself (the
/// VITURE Luma Ultra: Glasses.posedByMaker).
///
/// One UDP packet a pose, as OpenTrack takes it: six little endian doubles, x y z then yaw pitch roll in degrees. XR
/// Linux Driver sends the same packet and Pocket XR for Steam Deck reads it, so the frame is that one: x north, y west,
/// z up, yaw positive to the left, pitch positive down, q = qz(yaw) qy(pitch) qx(roll). A u32 frame counter may follow.
/// The place (x y z) is not used: the Mac app draws the head's turning only.
public enum PosePacket {
    public static let port: UInt16 = 4242
    public static let bytes = 48

    /// Pocket XR's head axes (x right, y up, z back) in the packet's: x right is -y, y up is z, z back is -x.
    private static let turn = Quat(0.5, 0.5, -0.5, -0.5)

    /// The head's orientation in [data] (world from head, x right, y up, z back), or nil when it is not a pose.
    public static func orientation(_ data: [UInt8]) -> Quat? {
        guard data.count >= bytes else { return nil }
        var v = [Double]()
        for i in 0..<6 {
            var bits: UInt64 = 0
            for b in 0..<8 { bits |= UInt64(data[i * 8 + b]) << UInt64(8 * b) }
            v.append(Double(bitPattern: bits))
        }
        guard v.allSatisfy(\.isFinite) else { return nil }
        return orientation(yawDeg: v[3], pitchDeg: v[4], rollDeg: v[5])
    }

    static func orientation(yawDeg: Double, pitchDeg: Double, rollDeg: Double) -> Quat {
        func half(_ deg: Double) -> (c: Double, s: Double) {
            let a: Double = deg.truncatingRemainder(dividingBy: 360) * .pi / 360
            return (cos(a), sin(a))
        }
        let y = half(yawDeg), p = half(pitchDeg), r = half(rollDeg)
        let q: Quat = Quat(y.c, 0, 0, y.s) * Quat(p.c, 0, p.s, 0) * Quat(r.c, r.s, 0, 0)
        return (turn.conjugate * q * turn).normalized
    }
}

/// How fast the head turns, from orientations alone: the pose chain predicts with it. Packets arrive a little early or
/// late, so the turn is measured over [spanS] or more, not from one packet to the next.
struct PoseRate {
    static let spanS = 0.008
    /// A longer gap says nothing about how fast the head turns now.
    static let gapS = 0.1
    /// Faster than any head: the maker's tracking found itself again and the pose jumped.
    static let mostRadS = 2000 * Double.pi / 180

    private var mark: (q: Quat, at: Double)?
    private var rate = SIMD3<Double>(0, 0, 0)

    mutating func update(_ q: Quat, at now: Double) -> SIMD3<Double> {
        guard let m = mark, now >= m.at, now - m.at <= Self.gapS else {
            mark = (q, now)
            rate = .zero
            return rate
        }
        let dt = now - m.at
        guard dt >= Self.spanS else { return rate }
        mark = (q, now)
        var d: Quat = (m.q.conjugate * q).normalized
        if d.w < 0 { d = Quat(-d.w, -d.x, -d.y, -d.z) }
        let s = (d.x * d.x + d.y * d.y + d.z * d.z).squareRoot()
        // For a small turn the angle is twice the vector part.
        let k: Double = s > 1e-9 ? 2 * atan2(s, d.w) / s / dt : 2 / dt
        rate = SIMD3(d.x * k, d.y * k, d.z * k)
        if (rate * rate).sum().squareRoot() > Self.mostRadS { rate = .zero }
        return rate
    }
}
