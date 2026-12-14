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
    /// A quiet block's length in seconds of sample time, whatever the glasses' report rate: 500 reports at 1 kHz,
    /// 50 on the VITURE Pro 2's 100 a second.
    static let restBlockS = 0.5
    /// Enough samples to tell a still head from a noisy one at a low report rate too.
    static let restMinSamples = 16
    /// The most samples one quiet block keeps, for its trimmed mean and spread. 1 kHz needs 500; the buffer leaves
    /// room for faster streams, and a full one simply keeps the first samples of the block.
    static let restMaxSamples = 4096
    // A worn head turning slowly once passed an older test and was learnt as bias (the windows crept sideways), so the
    // bias is learnt only from two seconds of real stillness: four quiet half seconds in a row, each axis's mean under
    // 1 deg/s (3 on glasses not calibrated on board) and its spread under 0.6 deg/s, both with the worst tenth of the
    // samples left out so a knock or a jolt does not refuse an otherwise still block.
    static let restSd = 0.6 * Double.pi / 180
    static let restMaxAura = 1.0 * Double.pi / 180
    static let restMaxOther = 3.0 * Double.pi / 180
    /// Once an axis's bias is known, a later quiet block changes it only when its mean sits this close to it: a slow
    /// head turn (2 deg/s or more) is refused instead of being taken for the glasses' drift.
    static let restAdaptMax = 0.75 * Double.pi / 180
    static let restRun = 4
    static let restGain = 0.5
    /// The last quiet runs whose median sets the yaw bias: one slow turn or one bad run does not move it.
    static let yawHistory = 5
    static let firstRecentreS = 5.0
    /// Looking nearly straight up or down, the forward's heading is noise: the head's right side gives it instead.
    static let nearVerticalDeg = 80.0

    private let lock = NSLock()
    private let axes: Axes
    private var gain: SIMD3<Double>
    private let restMax: Double
    private var q = Quat.identity // world from head
    private var ref = Quat.identity // the recentre
    private var lastTs: UInt64?
    private var firstTs: UInt64 = 0
    private var bias = SIMD3<Double>(0, 0, 0)
    /// The quiet block being gathered, sample by sample, and the block's sample time.
    private var restSamples = [SIMD3<Double>](repeating: .zero, count: HeadFusion.restMaxSamples)
    private var restSampleCount = 0
    private var restBlockTime = 0.0
    /// One reusable buffer for sorting an axis of the block, so nothing is allocated for each sample.
    private var restSort = [Double](repeating: 0, count: HeadFusion.restMaxSamples)
    /// The quiet block means accepted for each bias axis, four of them make a run. The axes are learnt apart: a noisy
    /// pitch or roll axis must not refuse a calm yaw block, as the yaw drift is the one gravity cannot correct.
    private var restRunX = [Double]()
    private var restRunY = [Double]()
    private var restRunZ = [Double]()
    /// The yaw bias is the median of the last few quiet runs, so one slow turn or one bad run cannot move it.
    private var yawRuns = [Double]()
    /// An axis whose bias came from the last session and has not had a quiet run yet takes the first run as it is,
    /// as another pair of the same model may have another bias.
    private var yawProvisional = false
    private var xProvisional = true
    private var zProvisional = true
    /// When a refused yaw block or a learnt bias was last logged, on the host's clock, so the log stays readable.
    private var lastRestLogS = -10.0
    private var lastBiasLogS = -10.0
    private var gMag: Double?
    private var wantRecentre = true
    private var recentreYaw = 0.0
    private var recentrePitch: Double?
    private var clock = ImuClock()
    private var newest: HeadSample?
    private var sink: ((HeadSample) -> Void)?
    private var stepCounts = FusionSteps()

    /// Whether a learnt or refused drift goes to the app's log. Set before the first report; checks turn it off.
    public var logs = true
    /// Recentres made so far (the first sample's and the one when the bias is first known count too).
    public private(set) var recentres = 0

    /// The gyro bias the fusion is using, in head axes, rad/s; nil until it has been learnt.
    public var learntBias: SIMD3<Double>? {
        lock.lock(); defer { lock.unlock() }
        return biasReady ? bias : nil
    }

    /// How far the two seconds of stillness have got, 0 to 1 (1 once the yaw bias is known).
    public var restProgress: Double {
        lock.lock(); defer { lock.unlock() }
        if biasReady { return 1 }
        let partial = min(1, restBlockTime / Self.restBlockS)
        return min(1, (Double(restRunY.count) + partial) / Double(Self.restRun))
    }

    public private(set) var count = 0
    public private(set) var biasReady = false
    public private(set) var restBlocks = 0
    public private(set) var lastGyro = SIMD3<Double>(0, 0, 0)

    /// The steps used and dropped so far, for the glasses report.
    public var steps: FusionSteps {
        lock.lock(); defer { lock.unlock() }
        return stepCounts
    }

    /// The quiet mean a model's glasses allow before a block is refused. It comes from the model's own automatic
    /// axes, not from the map in use, so an Aura keeps its tighter 1 deg/s cap even with a custom sensor map.
    public static func restMax(for modelAxes: Axes) -> Double {
        modelAxes == .aura ? Self.restMaxAura : Self.restMaxOther
    }

    /// [bias] is the gyro bias learnt for these glasses in an earlier run, in head axes: it is used at once and the
    /// first quiet run of the session corrects it, as another pair of the same model may have another bias.
    /// [modelRestMax] is the cap for the model's own axes (see [restMax(for:)]); nil takes the cap of [axes].
    public init(axes: Axes, gain: SIMD3<Double> = SIMD3(1, 1, 1), bias seed: SIMD3<Double>? = nil,
                modelRestMax: Double? = nil) {
        self.axes = axes
        self.gain = Self.safeGain(gain)
        restMax = Self.safeRestMax(modelRestMax ?? Self.restMax(for: axes))
        if let seed, HeadFusion.usable(seed, max: restMax) {
            bias = seed
            biasReady = true
            yawProvisional = true
        }
    }

    private static func safeRestMax(_ value: Double) -> Double {
        guard value.isFinite, value > 0 else { return restMaxOther }
        return min(max(value, 0.1 * Double.pi / 180), 10.0 * Double.pi / 180)
    }

    /// A gyro bias small enough to be one: a value from a corrupt file, or in another unit, is not used.
    private static func usable(_ b: SIMD3<Double>, max: Double) -> Bool {
        b.x.isFinite && b.y.isFinite && b.z.isFinite
            && abs(b.x) <= max && abs(b.y) <= max && abs(b.z) <= max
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
                orientation: (ref.conjugate * q).normalized, rate: lastGyro, hostTime: Double(host) / 1e9, recentres: recentres
            )
            newest = made
            out = made
            to = sink
        }
        lock.unlock()
        // Outside the lock, so the receiver may call back into the fusion.
        if let made = out, let receiver = to { receiver(made) }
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
        learnBias(g, s.timestampNs, dt)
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

    /// Recentres the heading, and with a target pitch the whole screen (roll zero). Without a target pitch only the
    /// heading is recentred, keeping the room level with gravity. The lock is held.
    private func applyRecentre() {
        let f = q.rotate(SIMD3(0, 0, -1))
        let headPitch = asin(min(1.0, max(-1.0, f.y)))
        var yaw = q.yaw
        if abs(headPitch) >= Self.nearVerticalDeg * Double.pi / 180 {
            // up x right: where the head faces along the floor.
            let r = q.rotate(SIMD3(1, 0, 0))
            let sideLength = (r.z * r.z + r.x * r.x).squareRoot()
            if sideLength >= 0.2 { yaw = atan2(-r.z, r.x) }
        }
        if let targetPitch = recentrePitch {
            let target = (Quat.aboutY(recentreYaw) * Quat.aboutX(targetPitch)).normalized
            ref = (q * target.conjugate).normalized
        } else {
            ref = Quat.aboutY(yaw - recentreYaw)
        }
        recentres += 1
    }

    /// One sample into the quiet block; a block of [restBlockS] of sample time gives a trimmed mean and spread for
    /// each axis. The axes are learnt apart: a noisy pitch or roll axis must not refuse a calm yaw block, as the yaw
    /// drift is the one gravity cannot correct.
    private func learnBias(_ g: SIMD3<Double>, _ ts: UInt64, _ dt: Double) {
        if restSampleCount < Self.restMaxSamples {
            restSamples[restSampleCount] = g
            restSampleCount += 1
        }
        restBlockTime += dt
        guard restBlockTime >= Self.restBlockS, restSampleCount >= Self.restMinSamples else { return }
        let n = restSampleCount
        let x = robustStats(.x, n)
        let y = robustStats(.y, n)
        let z = robustStats(.z, n)
        restSampleCount = 0
        restBlockTime = 0

        var yawUpdated = false
        var firstYaw = false
        var provisionalYaw = false
        var yawRunTarget: Double?
        let wideYaw = !biasReady || yawProvisional
        let yawLimit = wideYaw ? restMax : Self.restAdaptMax
        let yawTarget = wideYaw ? 0 : bias.y
        if y.sd < Self.restSd, abs(y.mean - yawTarget) < yawLimit {
            restRunY.append(y.mean)
            if restRunY.count >= Self.restRun {
                let target = median(restRunY)
                restRunY.removeAll()
                firstYaw = !biasReady
                provisionalYaw = yawProvisional
                yawRunTarget = target
                let gain = (firstYaw || provisionalYaw) ? 1.0 : Self.restGain
                bias.y += gain * (yawGoal(target) - bias.y)
                yawProvisional = false
                if firstYaw { biasReady = true }
                restBlocks += 1
                if firstYaw || provisionalYaw,
                   Double(ts &- firstTs) / 1e9 < Self.firstRecentreS { wantRecentre = true }
                yawUpdated = true
            }
        } else {
            restRunY.removeAll()
            let phase = !biasReady ? "before the bias is known" : (yawProvisional ? "checking the stored bias" : "off the learnt bias")
            logYawRefused(mean: y.mean, sd: y.sd, phase: phase)
        }

        // Pitch and roll are pulled back to gravity, so their biases matter less: each waits for its own calm blocks
        // and never holds the yaw back.
        var axisUpdated = false
        let wideX = xProvisional
        let wideZ = zProvisional
        let xLimit = wideX ? restMax : Self.restAdaptMax
        let zLimit = wideZ ? restMax : Self.restAdaptMax
        if x.sd < Self.restSd, abs(x.mean - (wideX ? 0 : bias.x)) < xLimit {
            restRunX.append(x.mean)
            if restRunX.count >= Self.restRun {
                let target = median(restRunX)
                restRunX.removeAll()
                bias.x += (xProvisional ? 1.0 : Self.restGain) * (target - bias.x)
                xProvisional = false
                axisUpdated = true
            }
        } else {
            restRunX.removeAll()
        }
        if z.sd < Self.restSd, abs(z.mean - (wideZ ? 0 : bias.z)) < zLimit {
            restRunZ.append(z.mean)
            if restRunZ.count >= Self.restRun {
                let target = median(restRunZ)
                restRunZ.removeAll()
                bias.z += (zProvisional ? 1.0 : Self.restGain) * (target - bias.z)
                zProvisional = false
                axisUpdated = true
            }
        } else {
            restRunZ.removeAll()
        }

        if yawUpdated {
            logBias(ts: ts, first: firstYaw, provisional: provisionalYaw, yawRun: yawRunTarget)
        } else if axisUpdated {
            logBias(ts: ts, first: false, provisional: false, yawRun: nil)
        }
    }

    /// One axis of the quiet block: its mean and spread with the worst tenth of the samples left out, so a knock or a
    /// jolt does not refuse an otherwise still block. The samples are sorted in [restSort], reused for each axis.
    private enum Axis { case x, y, z }

    private func robustStats(_ axis: Axis, _ n: Int) -> (mean: Double, sd: Double) {
        for i in 0..<n {
            switch axis {
            case .x: restSort[i] = restSamples[i].x
            case .y: restSort[i] = restSamples[i].y
            case .z: restSort[i] = restSamples[i].z
            }
        }
        restSort[0..<n].sort()
        let trim = max(1, n / 10)
        let lo = trim
        let hi = n - trim
        guard hi > lo else { return (restSort[n / 2], 0) }
        var sum = 0.0
        for i in lo..<hi { sum += restSort[i] }
        let mean = sum / Double(hi - lo)
        var squares = 0.0
        for i in lo..<hi {
            let d = restSort[i] - mean
            squares += d * d
        }
        return (mean, (squares / Double(hi - lo)).squareRoot())
    }

    /// The median of four quiet block means: one bad block does not decide the run.
    private func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }

    /// The yaw bias's goal: the median of the last few quiet runs, so one slow turn or one bad run does not move it.
    private func yawGoal(_ target: Double) -> Double {
        yawRuns.append(target)
        if yawRuns.count > Self.yawHistory { yawRuns.removeFirst(yawRuns.count - Self.yawHistory) }
        return median(yawRuns)
    }

    /// A refused yaw block, in the log at most every ten seconds, with the numbers that let the thresholds be checked
    /// against the glasses really at rest.
    private func logYawRefused(mean: Double, sd: Double, phase: String) {
        guard logs else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastRestLogS >= 10 else { return }
        lastRestLogS = now
        let deg = 180 / Double.pi
        let why: String = sd < Self.restSd ? "mean" : "spread"
        plog(String(format: "head tracking: yaw drift block refused (%@, %@): mean %+.2f, spread %.2f deg/s; learning restarts",
                    phase, why, mean * deg, sd * deg))
    }

    /// A quiet run's bias in the log: the first or the stored one's correction at once; a later refinement at most
    /// every thirty seconds. [yawRun] is the run that moved the yaw, for judging the correction against it.
    private func logBias(ts: UInt64, first: Bool, provisional: Bool, yawRun: Double?) {
        guard logs else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard first || provisional || now - lastBiasLogS >= 30 else { return }
        lastBiasLogS = now
        let what: String
        if first {
            what = String(format: "learnt after %.1f s", Double(ts &- firstTs) / 1e9)
        } else if provisional {
            what = "corrected from the stored value"
        } else {
            what = yawRun.map { String(format: "refined (yaw run %+.2f)", $0 * 180 / .pi) } ?? "refined"
        }
        let deg = 180 / Double.pi
        plog(String(format: "head tracking: gyro drift %@: x %+.2f, y %+.2f, z %+.2f deg/s", what,
                    bias.x * deg, bias.y * deg, bias.z * deg))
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
        return ref.conjugate * q
    }
}
