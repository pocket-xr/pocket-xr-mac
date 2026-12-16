import Foundation

/// Nods of the head up and down, read from the glasses' motion sensor: one quick nod recentres the screens.
///
/// A nod is one swing of the head up or down followed straight away by the opposite swing, both about the head's
/// right axis (pitch). The gyro arrives already mapped into head axes (x right, y up, z back): a nod is a swing of
/// `gyro.x`, and the speed setting is the least peak pitch speed each swing must reach, in degrees a second.
///
/// A swing also has to turn the head at least [minAngleDeg] degrees, so a jolt or a tiny shake is not a nod. Its
/// side-to-side and roll speeds must stay well under its pitch speed, so a shake or a turn of the head does not count.
/// The head must have been nearly still before the first swing, and the return swing must follow without a pause.
/// Once both swings have been made, the detector waits for the head to slow down (at most [settleMaxS]) before
/// reporting, so the recentre uses where the head rests rather than where a nod leans it. After reporting it ignores
/// movement for [cooldownS].
///
/// Every attempted nod goes to the log ([takeLog]), at most [logMax] lines a minute, so a missed nod shows in the
/// logs. Not yet tried on a Mac with glasses.
public struct HeadNods: Sendable {
    /// The least peak speed a swing needs, degrees a second.
    public static let speedRange = 20.0...80.0
    public static let defaultSpeedDegS = 50.0
    /// How far a swing must turn the head, degrees.
    public static let minAngleDeg = 3.0
    /// Under this pitch speed, degrees a second, the head counts as still before a nod.
    public static let quietSpeedDegS = 20.0
    /// How long the head must have been still before the first swing.
    public static let quietBeforeS = 0.12
    /// Under this pitch speed the head is between two swings.
    public static let deadbandDegS = 5.0
    /// How soon after one swing the opposite swing must start.
    public static let reversalGapS = 0.15
    /// The longest one swing, or the whole nod, may take. Long enough for a gentle swing at the lowest speed (20 deg/s)
    /// to turn its [minAngleDeg] degrees.
    public static let maxSwingS = 0.7
    public static let maxNodS = 1.5
    /// The shortest one swing may take (a jolt is not a nod).
    public static let minSwingS = 0.03
    /// Sideways (yaw and roll) speed allowed during a swing: [lateralRatio] of its pitch peak, or [lateralFloorDegS]
    /// degrees a second at least.
    public static let lateralFloorDegS = 20.0
    public static let lateralRatio = 0.6
    /// The head counts as back at rest under this pitch speed for [settleHoldS] (reported after [settleMaxS] anyway).
    public static let settleSpeedDegS = 25.0
    public static let settleHoldS = 0.06
    public static let settleMaxS = 0.4
    /// Movement ignored after a nod is reported.
    public static let cooldownS = 1.0
    /// Light smoothing of the gyro, seconds; keeps a single noisy report from opening a swing.
    public static let filterS = 0.015
    /// Reports ignored at the start of a stream while the filter settles.
    public static let warmupS = 0.3
    /// A gap in the reports longer than this starts the detector again.
    public static let gapResetS = 0.1
    /// Log lines a minute.
    public static let logMax = 120

    private struct Swing: Sendable {
        /// +1 pitching up, -1 pitching down.
        var sign: Int
        var start: Double
        var end: Double
        var peak: Double
        var angle: Double
        var lateralPeak: Double
        var quietBefore: Double

        var duration: Double { end - start }
        var dir: String { sign > 0 ? "up" : "down" }
    }

    private struct Pending: Sendable {
        var first: Swing
        var second: Swing
        var completedAt: Double
    }

    private enum Phase: Sendable {
        case idle
        /// The first swing was made; waiting for the quick return swing. [at] is when the first swing ended.
        case armed(first: Swing, at: Double)
        /// Both swings were made; waiting for the head to slow down.
        case settling(Pending)
    }

    public private(set) var speedDegS = HeadNods.defaultSpeedDegS

    private var phase: Phase = .idle
    private var swing: Swing?
    private var filtered = SIMD3<Double>(0, 0, 0)
    private var lastT: Double?
    private var t0: Double = 0
    private var quietSince: Double = 0
    private var cooldownUntil = -1e9
    private var settleQuietSince: Double?
    private var logged: [Double] = []
    private var lines: [String] = []

    public init(speedDegS: Double = HeadNods.defaultSpeedDegS) {
        setSpeed(speedDegS)
    }

    /// The least peak speed a swing needs, degrees a second (clamped to [speedRange]; not a number takes the default).
    public mutating func setSpeed(_ degS: Double) {
        guard degS.isFinite else {
            speedDegS = Self.defaultSpeedDegS
            return
        }
        speedDegS = min(max(degS, Self.speedRange.lowerBound), Self.speedRange.upperBound)
    }

    /// Starts again (a new stream, or a gap in the reports). The speed is kept.
    public mutating func reset() {
        phase = .idle
        swing = nil
        filtered = .zero
        lastT = nil
        t0 = 0
        quietSince = 0
        cooldownUntil = -1e9
        settleQuietSince = nil
        logged = []
    }

    /// The log lines since the last call.
    public mutating func takeLog() -> [String] {
        defer { lines = [] }
        return lines
    }

    /// One motion report: [t] in seconds, gyro in rad/s in head axes (x right, y up, z back). Returns true when a
    /// quick up-and-down nod has just been made and the head has settled.
    public mutating func feed(t: Double, gyro: SIMD3<Double>) -> Bool {
        guard t.isFinite, gyro.x.isFinite, gyro.y.isFinite, gyro.z.isFinite else {
            reset()
            return false
        }
        guard let last = lastT, t - last > 0, t - last < Self.gapResetS else {
            // The first report, or a gap in the reports: start again.
            reset()
            t0 = t
            lastT = t
            quietSince = t
            filtered = gyro * (180 / .pi)
            return false
        }
        let dt = t - last
        lastT = t
        let deg = gyro * (180 / .pi)
        let k = 1 - exp(-dt / Self.filterS)
        filtered += (deg - filtered) * k
        let w = filtered.x
        let lateral = (filtered.y * filtered.y + filtered.z * filtered.z).squareRoot()
        let speed = abs(w)

        // How long the head had been still before this report. Updated before a swing opens so a nod that starts
        // abruptly still knows how quiet the time before it was.
        let quietBeforeNow = t - quietSince
        if speed >= Self.quietSpeedDegS { quietSince = t }

        if t - t0 < Self.warmupS { return false }

        if case .settling(let pending) = phase {
            if speed < Self.settleSpeedDegS {
                if settleQuietSince == nil { settleQuietSince = t }
                if t - (settleQuietSince ?? t) >= Self.settleHoldS || t - pending.completedAt >= Self.settleMaxS {
                    emit(pending, at: t)
                    cooldownUntil = t + Self.cooldownS
                    phase = .idle
                    swing = nil
                    settleQuietSince = nil
                    return true
                }
            } else {
                settleQuietSince = nil
                if t - pending.completedAt >= Self.settleMaxS {
                    emit(pending, at: t)
                    cooldownUntil = t + Self.cooldownS
                    phase = .idle
                    swing = nil
                    settleQuietSince = nil
                    return true
                }
            }
            return false
        }

        if t < cooldownUntil {
            swing = nil
            return false
        }

        // A first swing that got no quick return in time is dropped.
        if case .armed(let first, let at) = phase, swing == nil, t - at > Self.reversalGapS {
            log(t, "nod: \(first.dir) swing at \(Self.f0(first.peak)) deg/s, \(Self.f1(first.angle)) deg in "
                + "\(Self.ms(first.duration)) ms, no quick return swing: not counted")
            phase = .idle
        }

        if speed < Self.deadbandDegS {
            if let s = swing {
                swing = nil
                finish(s, at: t)
            }
            return false
        }

        let sign = w > 0 ? 1 : -1
        if var s = swing {
            if s.sign != sign {
                // Passed through the middle into the opposite swing: the old one is over, the new one starts here.
                swing = nil
                finish(s, at: t)
                open(sign: sign, at: t, dt: dt, speed: speed, lateral: lateral, quietBefore: quietBeforeNow)
            } else {
                s.peak = max(s.peak, speed)
                s.angle += speed * dt
                s.lateralPeak = max(s.lateralPeak, lateral)
                swing = s
            }
        } else {
            open(sign: sign, at: t, dt: dt, speed: speed, lateral: lateral, quietBefore: quietBeforeNow)
        }
        return false
    }

    /// Starts following a swing in [sign] direction (the head just left the deadband or crossed the middle).
    private mutating func open(sign: Int, at t: Double, dt: Double, speed: Double, lateral: Double, quietBefore: Double) {
        if case .armed(let first, let at) = phase {
            // The return swing must be the opposite one and must follow straight away.
            if sign == first.sign || t - at > Self.reversalGapS {
                log(t, "nod: \(first.dir) swing at \(Self.f0(first.peak)) deg/s, \(Self.f1(first.angle)) deg: "
                    + "no quick return swing: not counted")
                phase = .idle
            }
        }
        swing = Swing(sign: sign, start: t, end: t, peak: speed, angle: speed * dt * 0.5,
                      lateralPeak: lateral, quietBefore: quietBefore)
    }

    /// Judges a swing that has just ended (at rest or reversed).
    private mutating func finish(_ s0: Swing, at t: Double) {
        var s = s0
        s.end = t
        switch phase {
        case .idle:
            if let why = refusal(s, checkQuiet: true) {
                if s.peak >= speedDegS {
                    log(t, "nod: \(s.dir) swing at \(Self.f0(s.peak)) deg/s, \(Self.f1(s.angle)) deg in "
                        + "\(Self.ms(s.duration)) ms: \(why)")
                }
            } else {
                phase = .armed(first: s, at: t)
            }
        case .armed(let first, _):
            // The return swing follows straight on from the first, so the head is still moving as it starts.
            if let why = refusal(s, checkQuiet: false) {
                log(t, "nod: \(s.dir) return swing at \(Self.f0(s.peak)) deg/s, \(Self.f1(s.angle)) deg in "
                    + "\(Self.ms(s.duration)) ms: \(why)")
                phase = .idle
            } else if t - first.start > Self.maxNodS {
                log(t, "nod: \(first.dir) then \(s.dir) took \(Self.ms(t - first.start)) ms "
                    + "(a nod is under \(Self.ms(Self.maxNodS)) ms): not counted")
                phase = .idle
            } else {
                settleQuietSince = nil
                phase = .settling(Pending(first: first, second: s, completedAt: t))
            }
        case .settling:
            break
        }
    }

    /// Why [s] is not one of a nod's swings, or nil when it is. Only the first swing needs the head to have been
    /// still before it; the return swing follows straight on from the first.
    private func refusal(_ s: Swing, checkQuiet: Bool) -> String? {
        if s.peak < speedDegS {
            return "too slow (needs \(Self.f0(speedDegS)) deg/s)"
        }
        if s.angle < Self.minAngleDeg {
            return "too small (under \(Self.f0(Self.minAngleDeg)) deg)"
        }
        if s.duration < Self.minSwingS {
            return "too sudden (under \(Self.ms(Self.minSwingS)) ms)"
        }
        if s.duration > Self.maxSwingS {
            return "too long (a swing is under \(Self.ms(Self.maxSwingS)) ms)"
        }
        if s.lateralPeak > max(Self.lateralFloorDegS, Self.lateralRatio * s.peak) {
            return "not a nod (sideways \(Self.f0(s.lateralPeak)) deg/s)"
        }
        if checkQuiet && s.quietBefore < Self.quietBeforeS {
            return "the head was already moving (still for \(Self.ms(min(s.quietBefore, 0.999))) ms before)"
        }
        return nil
    }

    private mutating func emit(_ p: Pending, at t: Double) {
        log(t, "nod: \(p.first.dir) \(Self.f0(p.first.peak)) deg/s \(Self.f1(p.first.angle)) deg in "
            + "\(Self.ms(p.first.duration)) ms, \(p.second.dir) \(Self.f0(p.second.peak)) deg/s "
            + "\(Self.f1(p.second.angle)) deg in \(Self.ms(p.second.duration)) ms, \(Self.ms(t - p.first.start)) ms: recentre")
    }

    private mutating func log(_ t: Double, _ line: String) {
        logged = logged.filter { t - $0 < 60 }
        guard logged.count < Self.logMax else { return }
        logged.append(t)
        lines.append(line)
    }

    private static func f0(_ x: Double) -> String { String(format: "%.0f", x) }
    private static func f1(_ x: Double) -> String { String(format: "%.1f", x) }
    private static func ms(_ s: Double) -> String { String(format: "%.0f", s * 1000) }
}
