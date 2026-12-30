import Foundation

/// The newest fused head sample, for the pose chain (HeadPose): everything read under the fusion's lock at once.
public struct HeadSample: Equatable, Sendable {
    /// The head relative to the recentred forward (x right, y up, z back).
    public var orientation: Quat
    /// The gyro's rate with the learnt bias taken out, in the head's own axes, rad/s.
    public var rate: SIMD3<Double>
    /// When the sample was taken, on the host's clock (ProcessInfo.processInfo.systemUptime), seconds: the glasses'
    /// own time stamp carried over by ImuClock, so a burst of reports is not all stamped with the burst's arrival.
    public var hostTime: Double
    /// How many recentres the fusion has made: a change means the orientation's frame jumped.
    public var recentres: Int

    public init(orientation: Quat, rate: SIMD3<Double>, hostTime: Double, recentres: Int) {
        self.orientation = orientation
        self.rate = rate
        self.hostTime = hostTime
        self.recentres = recentres
    }
}

/// Head orientation from gyro and accelerometer: a small complementary filter, ported as it is from Pocket XR for
/// Steam Deck's fusion.py (tuned there on Mike's Aura, 11 and 12 November 2026).
///
/// Head axes are x right, y up, z back. `ImuAxisMap` maps the sensor's axes onto them: the Aura's sensor already uses
/// them; the One family is x right, y down, z front; the Pro 2 is x left, y back, z up.
public final class HeadFusion: @unchecked Sendable {
    /// The sensor axes map: `ImuAxisMap` has the `.aura`, `.one` and `.viturePro2` presets.
    public typealias Axes = ImuAxisMap

    static let kp = 1.0 // how hard tilt follows gravity, 1/s
    static let restBlock = 500 // reports, half a second at 1 kHz
    // A worn head turning slowly once passed an older test and was learnt as bias (the windows crept sideways), so the
    // bias is learnt only from two seconds of real stillness: four quiet half seconds in a row, each axis's mean under
    // 1 deg/s (3 on glasses not calibrated on board) and its spread under 0.6 deg/s.
    static let restSd = 0.6 * Double.pi / 180
    static let restMaxAura = 1.0 * Double.pi / 180
    static let restMaxOther = 3.0 * Double.pi / 180
    static let restRun = 4
    static let restGain = 0.5
    static let firstRecentreS = 5.0
    /// Looking nearly straight up or down, the forward's heading is noise: the head's right side gives it instead.
    static let nearVerticalDeg = 80.0

    private let lock = NSLock()
    private let axes: Axes
    private var gain: SIMD3<Double>
    private let restMax: Double
    private var q = Quat.identity // world from head
    private var ref = Quat.identity // the recentre's heading
    // What a recentre by hand took as the middle besides the heading: how far the head's pitch was from the screen's,
    // radians, and its roll, taken off on the head's side ([relative]). None after a plain recentre.
    private var pitchOff = 0.0
    private var rollOff = Quat.identity
    private var lastTs: UInt64?
    private var firstTs: UInt64 = 0
    private var bias = SIMD3<Double>(0, 0, 0)
    private var biasSum = SIMD3<Double>(0, 0, 0)
    private var biasSq = SIMD3<Double>(0, 0, 0)
    private var biasN = 0
    private var restRunMeans = [SIMD3<Double>]()
    private var gMag: Double?
    private var wantRecentre = true
    private var recentreYaw = 0.0
    private var recentrePitch: Double?
    private var clock = ImuClock()
    private var newest: HeadSample?
    private var sink: ((HeadSample) -> Void)?
    private var stepCounts = FusionSteps()
    private var poseRate = PoseRate()
    private var lastPoseAt: Double?

    /// Recentres made so far (the first sample's and the one when the bias is first known count too).
    public private(set) var recentres = 0

    public private(set) var count = 0
    public private(set) var biasReady = false
    public private(set) var restBlocks = 0
    public private(set) var lastGyro = SIMD3<Double>(0, 0, 0)

    /// The steps used and dropped so far, for the glasses report.
    public var steps: FusionSteps {
        lock.lock(); defer { lock.unlock() }
        return stepCounts
    }

    public init(axes: Axes, gain: SIMD3<Double> = SIMD3(1, 1, 1)) {
        self.axes = axes
        self.gain = Self.safeGain(gain)
        restMax = axes == .aura ? Self.restMaxAura : Self.restMaxOther
    }

    /// Rate gain per head axis, from the settings. Live: neither the reader nor the pose chain is restarted.
    public func setRateGain(_ gain: SIMD3<Double>) {
        lock.lock(); defer { lock.unlock() }
        self.gain = Self.safeGain(gain)
    }

    private static func safeGain(_ gain: SIMD3<Double>) -> SIMD3<Double> {
        func one(_ v: Double) -> Double { v.isFinite ? min(max(v, 0.01), 10) : 1 }
        return SIMD3(one(gain.x), one(gain.y), one(gain.z))
    }

    /// One sample from the glasses, which arrived at [arrived] on the host's clock (seconds, the clock HeadPose's
    /// drawPose is called with).
    public func report(_ s: ImuSample, arrived: Double = ProcessInfo.processInfo.systemUptime) {
        let g = axes.apply(s.gyro)
        let a = axes.apply(s.accel)
        lock.lock()
        var out: HeadSample?
        var to: ((HeadSample) -> Void)?
        if integrate(s, g, a) {
            let host: Int64 = clock.toHost(deviceNs: Int64(bitPattern: s.timestampNs), arrivedNs: Int64(arrived * 1e9))
            let made = HeadSample(
                orientation: relative(), rate: relativeRate(), hostTime: Double(host) / 1e9, recentres: recentres
            )
            newest = made
            out = made
            to = sink
        }
        lock.unlock()
        // Outside the lock, so the receiver may call back into the fusion.
        if let made = out, let receiver = to { receiver(made) }
    }

    /// One orientation (world from head) from a source that works it out itself (PoseReader), in place of [report]:
    /// there is nothing to fuse, and only the recentre is applied. After a silence longer than the pose chain holds the
    /// view, the sender may have started again with another forward, so the heading is taken anew.
    public func pose(_ orientation: Quat, arrived: Double = ProcessInfo.processInfo.systemUptime) {
        guard HeadMath.isFinite(orientation) else { return }
        lock.lock()
        count += 1
        stepCounts.used += 1
        biasReady = true // no gyro bias of ours to learn
        q = orientation.normalized
        lastGyro = poseRate.update(q, at: arrived)
        if let last = lastPoseAt, arrived - last > HeadHold.holdS { wantRecentre = true }
        lastPoseAt = arrived
        if wantRecentre {
            applyRecentre()
            wantRecentre = false
        }
        let made = HeadSample(
            orientation: relative(), rate: relativeRate(), hostTime: arrived, recentres: recentres
        )
        newest = made
        let to = sink
        lock.unlock()
        to?(made)
    }

    /// The fusion's step for one sample (the lock is held). True when the orientation moved on with it.
    private func integrate(_ s: ImuSample, _ g: SIMD3<Double>, _ a: SIMD3<Double>) -> Bool {
        count += 1
        guard let last = lastTs else {
            lastTs = s.timestampNs
            firstTs = s.timestampNs
            levelFrom(a)
            return false
        }
        let dt = Double(Int64(bitPattern: s.timestampNs &- last)) / 1e9
        lastTs = s.timestampNs
        guard dt > 0, dt < 0.05 else {
            stepCounts.dropped += 1
            stepCounts.lastDroppedS = dt
            return false
        }
        stepCounts.used += 1
        let an = (a * a).sum().squareRoot()
        gMag = gMag.map { 0.999 * $0 + 0.001 * an } ?? an
        learnBias(g, s.timestampNs)
        var w = (g - bias) * gain
        lastGyro = w
        // Tilt: the accelerometer reads the reaction to gravity, "up", in head axes.
        if an > 0, let gm = gMag, abs(an / gm - 1) < 0.1 {
            let upEst = q.conjugate.rotate(SIMD3(0, 1, 0))
            let am = a / an
            let e = SIMD3(
                am.y * upEst.z - am.z * upEst.y,
                am.z * upEst.x - am.x * upEst.z,
                am.x * upEst.y - am.y * upEst.x
            )
            w += Self.kp * e
        }
        let half = 0.5 * dt
        q = (q * Quat(1, w.x * half, w.y * half, w.z * half)).normalized
        if wantRecentre {
            applyRecentre()
            wantRecentre = false
        }
        return true
    }

    /// Recentres the heading, and with a target pitch the whole screen (roll zero); the room stays level with gravity
    /// either way ([relative]). The lock is held.
    private func applyRecentre() {
        let f = q.rotate(SIMD3(0, 0, -1))
        let headPitch = asin(min(1.0, max(-1.0, f.y)))
        let yaw = Self.heading(q)
        ref = Quat.aboutY(yaw - recentreYaw)
        pitchOff = 0
        rollOff = .identity
        if let targetPitch = recentrePitch {
            pitchOff = headPitch - targetPitch
            // q is the heading, then the pitch, then this.
            let roll = ((Quat.aboutY(yaw) * Quat.aboutX(headPitch)).conjugate * q).normalized
            rollOff = roll.conjugate
        }
        recentres += 1
    }

    private func learnBias(_ g: SIMD3<Double>, _ ts: UInt64) {
        biasSum += g
        biasSq += g * g
        biasN += 1
        guard biasN >= Self.restBlock else { return }
        let n = Double(biasN)
        let mean = biasSum / n
        let variance = biasSq / n - mean * mean
        let sd = SIMD3(max(0, variance.x).squareRoot(), max(0, variance.y).squareRoot(), max(0, variance.z).squareRoot())
        biasSum = .zero
        biasSq = .zero
        biasN = 0
        guard sd.max() < Self.restSd, abs(mean.x) < restMax, abs(mean.y) < restMax, abs(mean.z) < restMax else {
            restRunMeans.removeAll()
            return
        }
        restRunMeans.append(mean)
        guard restRunMeans.count >= Self.restRun else { return }
        let runMean = restRunMeans.reduce(SIMD3<Double>.zero, +) / Double(restRunMeans.count)
        restRunMeans.removeAll()
        let gain = biasReady ? Self.restGain : 1.0 // the first two still seconds are taken as they are
        bias += gain * (runMean - bias)
        restBlocks += 1
        if !biasReady {
            biasReady = true
            if Double(ts &- firstTs) / 1e9 < Self.firstRecentreS { wantRecentre = true }
        }
    }

    /// Starts with tilt from gravity, yaw zero.
    private func levelFrom(_ a: SIMD3<Double>) {
        let n = (a * a).sum().squareRoot()
        guard n > 0 else { return }
        let up = a / n
        let c = up.y
        let axis = SIMD3(-up.z, 0, up.x) // up x (0, 1, 0)
        let s = (axis.x * axis.x + axis.z * axis.z).squareRoot()
        if s < 1e-6 {
            q = c > 0 ? .identity : Quat(0, 1, 0, 0)
            return
        }
        let ang = atan2(s, c)
        let k = sin(ang / 2) / s
        q = Quat(cos(ang / 2), axis.x * k, 0, axis.z * k).normalized
    }

    /// Recentres the heading. When [pitchDeg] is given, the whole target screen is centred, roll zero; without it,
    /// only the heading is recentred and the room stays level with gravity. Takes effect with the next sample.
    public func recentre(yawDeg: Double = 0, pitchDeg: Double? = nil) {
        lock.lock(); defer { lock.unlock() }
        recentreYaw = yawDeg * .pi / 180
        recentrePitch = pitchDeg.map { $0 * .pi / 180 }
        wantRecentre = true
    }

    /// The newest sample: orientation, rate and host time together. Nil before the second report.
    public func latest() -> HeadSample? {
        lock.lock(); defer { lock.unlock() }
        return newest
    }

    /// Every sample from now on is also handed to [receiver], on the thread that reports (HeadPose's predictor needs
    /// each one, not only the newest). One receiver at a time; nil stops it.
    public func setSampleSink(_ receiver: ((HeadSample) -> Void)?) {
        lock.lock(); defer { lock.unlock() }
        sink = receiver
    }

    /// The head's orientation relative to the recentred forward.
    public func view() -> Quat {
        lock.lock(); defer { lock.unlock() }
        return relative()
    }

    /// The head relative to the recentre (the lock is held): its turn since then, less the pitch the recentre took as the
    /// screen's, about the head's own sideways axis. A recentre by hand used to take the whole pose as one fixed turn, so
    /// with the head 20 degrees down the room was tilted by those 20 degrees, and the screens leant the more the head
    /// turned to a side (a tester's Luma Ultra, 0.5.26; Windows 0.4.25 had the same, dann1551).
    private func relative() -> Quat {
        let turned = (ref.conjugate * q * rollOff).normalized
        if pitchOff == 0 { return turned }
        let heading = Self.heading(turned)
        return (Quat.aboutY(heading) * Quat.aboutX(-pitchOff) * Quat.aboutY(-heading) * turned).normalized
    }

    /// The turn rate in the axes [relative] has the head in: turned by the roll taken off it.
    private func relativeRate() -> SIMD3<Double> { rollOff.conjugate.rotate(lastGyro) }

    /// Where [h] faces along the floor, radians: from its sideways axis when it looks nearly straight up or down.
    private static func heading(_ h: Quat) -> Double {
        let f = h.rotate(SIMD3(0, 0, -1))
        if abs(f.y) >= sin(nearVerticalDeg * Double.pi / 180) {
            // up x right: where the head faces along the floor.
            let r = h.rotate(SIMD3(1, 0, 0))
            if (r.z * r.z + r.x * r.x).squareRoot() >= 0.2 { return atan2(-r.z, r.x) }
        }
        return h.yaw
    }
}
