import Foundation

// Checks for nodding to recentre (Sources/PocketXRCore/HeadNods.swift). The signals are made up: smooth half-sine
// swings of pitch (gyro.x), or of yaw (gyro.y), at 1000 reports a second.

private typealias MotionSample = (t: Double, gyro: SIMD3<Double>)

/// One swing of the head: [sign] +1 up, -1 down; [amplitudeDeg] degrees turned over [duration] seconds, at a speed
/// shaped like a half sine.
private func nodSwing(sign: Double, amplitudeDeg: Double, duration: Double, lateralRatio: Double = 0) -> [(dt: Double, gyro: SIMD3<Double>)] {
    let rate = 1000.0
    let n = max(1, Int((duration * rate).rounded()))
    let dt = duration / Double(n)
    let peak = amplitudeDeg * Double.pi / (2 * duration) * Double.pi / 180 // rad/s
    var out = [(dt: Double, gyro: SIMD3<Double>)]()
    out.reserveCapacity(n)
    for i in 0..<n {
        let u = (Double(i) + 0.5) / Double(n)
        let w = peak * sin(Double.pi * u)
        let pitch = sign * w
        // A sideways component in phase with the swing, for shakes that are not nods.
        out.append((dt, SIMD3(pitch, pitch * lateralRatio, 0)))
    }
    return out
}

private func quiet(seconds: Double) -> [(dt: Double, gyro: SIMD3<Double>)] {
    let rate = 1000.0
    let n = max(1, Int((seconds * rate).rounded()))
    return Array(repeating: (1 / rate, SIMD3<Double>(0, 0, 0)), count: n)
}

private func timeline(_ parts: [[(dt: Double, gyro: SIMD3<Double>)]]) -> [MotionSample] {
    var out = [MotionSample]()
    var t = 0.0
    for part in parts {
        for p in part {
            t += p.dt
            out.append((t, p.gyro))
        }
    }
    return out
}

private func nodSignal(up: Double = 15, down: Double = 15, duration: Double = 0.13, firstSign: Double = 1,
                       before: Double = 0.4, after: Double = 0.6, lateralRatio: Double = 0) -> [MotionSample] {
    timeline([
        quiet(seconds: before),
        nodSwing(sign: firstSign, amplitudeDeg: up, duration: duration, lateralRatio: lateralRatio),
        nodSwing(sign: -firstSign, amplitudeDeg: down, duration: duration, lateralRatio: lateralRatio),
        quiet(seconds: after),
    ])
}

/// Feeds [samples] to [detector] and returns when it reported a nod, with every log line.
private func nodFeed(_ detector: inout HeadNods, _ samples: [MotionSample]) -> (fires: [Double], logs: [String]) {
    var fires = [Double]()
    var logs = [String]()
    for s in samples {
        if detector.feed(t: s.t, gyro: s.gyro) { fires.append(s.t) }
        logs.append(contentsOf: detector.takeLog())
    }
    return (fires, logs)
}

func nodChecks() {
    // One quick up-and-down nod reports once, after the head has slowed down.
    var fast = HeadNods()
    let signal = nodSignal()
    let result = nodFeed(&fast, signal)
    let nodEnd = 0.4 + 0.13 + 0.13
    check(result.fires.count == 1, "nod: one quick up-and-down nod reports once (got \(result.fires.count))")
    check((result.fires.first ?? 0) > nodEnd, "nod: reports after the nod has finished")
    check((result.fires.first ?? 0) < nodEnd + HeadNods.settleMaxS + 0.1, "nod: reports shortly after the head settles")
    check(result.logs.contains { $0.contains("recentre") && $0.contains("up") && $0.contains("down") },
          "nod: the log says what the nod was and that it recentred")
    check(result.logs.contains { $0.contains("deg/s") && $0.contains("deg") }, "nod: the log gives speeds and angles")

    // A downward-then-upward nod counts too.
    var downFirst = HeadNods()
    let down = nodFeed(&downFirst, nodSignal(firstSign: -1))
    check(down.fires.count == 1, "nod: a down-then-up nod reports once")

    // A small nod (about 4 degrees each way) counts at the default speed.
    var small = HeadNods()
    let smallResult = nodFeed(&small, nodSignal(up: 4, down: 4, duration: 0.10))
    check(smallResult.fires.count == 1, "nod: a small 4 degree nod reports at the default 50 deg/s")

    // The slider is the least speed, from 20 to 80 deg/s, 50 by default.
    check(HeadNods.speedRange == 20.0...80.0 && HeadNods().speedDegS == 50, "nod: speed range is 20 to 80, default 50")
    // A moderate nod (peak about 65 deg/s) counts at 50 and not at 80.
    let moderate = nodSignal(up: 12, down: 12, duration: 0.29)
    var usual = HeadNods()
    check(nodFeed(&usual, moderate).fires.count == 1, "nod: a moderate nod reports at the default 50 deg/s")
    var high = HeadNods(speedDegS: 80)
    check(nodFeed(&high, moderate).fires.isEmpty, "nod: the same moderate nod does not report at 80 deg/s")
    // A gentle nod (peak about 39 deg/s) counts at 20, not at the default 50.
    let gentle = nodSignal(up: 10, down: 10, duration: 0.40)
    var usualGentle = HeadNods()
    check(nodFeed(&usualGentle, gentle).fires.isEmpty, "nod: a gentle nod does not report at the default 50 deg/s")
    var low = HeadNods(speedDegS: 20)
    check(nodFeed(&low, gentle).fires.count == 1, "nod: the same gentle nod reports at 20 deg/s")

    // A single quick look up (no return swing) does not report.
    var single = HeadNods()
    let singleSignal = timeline([
        quiet(seconds: 0.4),
        nodSwing(sign: 1, amplitudeDeg: 15, duration: 0.13),
        quiet(seconds: 0.6),
    ])
    let singleResult = nodFeed(&single, singleSignal)
    check(singleResult.fires.isEmpty, "nod: one swing with no return does not report")
    check(singleResult.logs.contains { $0.contains("no quick return") }, "nod: the log says the return swing was missing")

    // A pause between the two swings (looking up, waiting, looking down) is not a nod.
    var paused = HeadNods()
    let pausedSignal = timeline([
        quiet(seconds: 0.4),
        nodSwing(sign: 1, amplitudeDeg: 15, duration: 0.13),
        quiet(seconds: 0.25),
        nodSwing(sign: -1, amplitudeDeg: 15, duration: 0.13),
        quiet(seconds: 0.6),
    ])
    let pausedResult = nodFeed(&paused, pausedSignal)
    check(pausedResult.fires.isEmpty, "nod: a pause before the return swing does not report")

    // A sideways shake (yaw only) is not a nod.
    var shake = HeadNods()
    let shakeSignal = timeline([
        quiet(seconds: 0.4),
        nodSwing(sign: 1, amplitudeDeg: 20, duration: 0.13, lateralRatio: 6),
        nodSwing(sign: -1, amplitudeDeg: 20, duration: 0.13, lateralRatio: 6),
        quiet(seconds: 0.6),
    ])
    let shakeResult = nodFeed(&shake, shakeSignal)
    check(shakeResult.fires.isEmpty, "nod: a sideways shake does not report")

    // A nod that also turns the head strongly sideways is not counted.
    var diagonal = HeadNods()
    let diagonalResult = nodFeed(&diagonal, nodSignal(lateralRatio: 0.8))
    check(diagonalResult.fires.isEmpty, "nod: a strong sideways component stops it counting")
    check(diagonalResult.logs.contains { $0.contains("sideways") }, "nod: the log says it was not a nod sideways")
    // A slight sideways drift is fine.
    var slight = HeadNods()
    check(nodFeed(&slight, nodSignal(lateralRatio: 0.1)).fires.count == 1, "nod: a slight sideways drift still counts")

    // A tiny or too sudden jolt is not a nod.
    var tiny = HeadNods()
    let tinySignal = timeline([
        quiet(seconds: 0.4),
        nodSwing(sign: 1, amplitudeDeg: 2, duration: 0.06),
        nodSwing(sign: -1, amplitudeDeg: 2, duration: 0.06),
        quiet(seconds: 0.6),
    ])
    check(nodFeed(&tiny, tinySignal).fires.isEmpty, "nod: a tiny jolt does not report")
    var jolt = HeadNods()
    let joltSignal = timeline([
        quiet(seconds: 0.4),
        nodSwing(sign: 1, amplitudeDeg: 10, duration: 0.02),
        nodSwing(sign: -1, amplitudeDeg: 10, duration: 0.02),
        quiet(seconds: 0.6),
    ])
    check(nodFeed(&jolt, joltSignal).fires.isEmpty, "nod: a very sudden jolt does not report")

    // Small noise is ignored.
    var noisy = HeadNods()
    var noise = [MotionSample]()
    var t = 0.0
    for i in 0..<3000 {
        t += 0.001
        let a = 1.5 * sin(Double(i) * 0.37) * Double.pi / 180
        noise.append((t, SIMD3(a, a * 0.5, 0)))
    }
    let noiseResult = nodFeed(&noisy, noise)
    check(noiseResult.fires.isEmpty && noiseResult.logs.isEmpty, "nod: small noise neither reports nor logs")

    // A second nod during the cooldown is ignored; one after it reports.
    var cool = HeadNods()
    let swingUp = nodSwing(sign: 1, amplitudeDeg: 15, duration: 0.13)
    let swingDown = nodSwing(sign: -1, amplitudeDeg: 15, duration: 0.13)
    let coolSignal = timeline([
        quiet(seconds: 0.4), swingUp, swingDown,          // first nod, then its cooldown starts
        quiet(seconds: 0.24), swingUp, swingDown,         // second nod, still inside the cooldown
        quiet(seconds: 0.7), swingUp, swingDown,          // third nod, after the cooldown
        quiet(seconds: 0.6),
    ])
    let coolResult = nodFeed(&cool, coolSignal)
    check(coolResult.fires.count == 2, "nod: a second nod during the cooldown is ignored, a later one reports (got \(coolResult.fires.count))")

    // A gap in the reports starts the detector again.
    var gapped = HeadNods()
    var gapSignal = timeline([quiet(seconds: 0.4), nodSwing(sign: 1, amplitudeDeg: 15, duration: 0.13)])
    let gapAt = gapSignal.last?.t ?? 0
    let afterGap = timeline([quiet(seconds: 0.2), nodSwing(sign: -1, amplitudeDeg: 15, duration: 0.13), quiet(seconds: 0.6)])
    gapSignal.append(contentsOf: afterGap.map { ($0.t + gapAt, $0.gyro) })
    check(nodFeed(&gapped, gapSignal).fires.isEmpty, "nod: a gap in the reports drops the first swing")

    // Reset forgets a swing in progress, and keeps the chosen speed.
    var resetDetector = HeadNods(speedDegS: 70)
    let beforeGap = timeline([quiet(seconds: 0.4), nodSwing(sign: 1, amplitudeDeg: 15, duration: 0.13)])
    _ = nodFeed(&resetDetector, beforeGap)
    resetDetector.reset()
    check(resetDetector.speedDegS == 70, "nod: reset keeps the chosen speed")
    let afterReset = timeline([quiet(seconds: 0.4), nodSwing(sign: -1, amplitudeDeg: 15, duration: 0.13), quiet(seconds: 0.6)])
    check(nodFeed(&resetDetector, afterReset).fires.isEmpty, "nod: reset forgets the first swing")

    // Out-of-range speeds are brought inside the range; a bad number takes the default.
    var clamp = HeadNods()
    clamp.setSpeed(-5)
    check(clamp.speedDegS == 20, "nod: a speed below 20 is brought to 20")
    clamp.setSpeed(1000)
    check(clamp.speedDegS == 80, "nod: a speed above 80 is brought to 80")
    clamp.setSpeed(.nan)
    check(clamp.speedDegS == 50, "nod: a speed that is not a number takes the default")
}
