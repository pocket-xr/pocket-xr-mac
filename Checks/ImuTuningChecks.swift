import Foundation

// The motion sensor tuning: how a sensor axis map is built, saved and applied, and the gyro gain. The Pro 2's raw axes
// are not measured on a Mac yet, so these checks use made-up samples in the two layouts the app already knows.

func imuTuningChecks() {
    axisMapChecks()
    tuningChecks()
    mountChecks()
    fusionGainChecks()
    recentreChecks()
    tuningSettingsChecks()
    pro2ReportChecks()
}

private func viewRollDeg(_ q: Quat) -> Double {
    let right = q.rotate(SIMD3<Double>(1, 0, 0))
    return atan2(right.y, right.x) * 180 / Double.pi
}

private func viewPitchDeg(_ q: Quat) -> Double {
    let forward = q.rotate(SIMD3<Double>(0, 0, -1))
    return asin(min(1, max(-1, forward.y))) * 180 / Double.pi
}

private func axisMapChecks() {
    let v = SIMD3<Double>(1, 2, 3)
    check(ImuAxisMap.aura.apply(v) == v, "the Aura's axes keep x, y and z")
    check(ImuAxisMap.one.apply(v) == SIMD3<Double>(1, -2, -3), "the One's axes flip y and z")
    check(ImuAxisMap.aura.label == "x right, y up, z back", "the Aura's layout is named")
    check(ImuAxisMap.one.label == "x right, y down, z front", "the One's layout is named")
    check(ImuAxisMap.viturePro2.label == "x left, y back, z up", "the Pro 2's layout is named")
    check(ImuAxisMap.viturePro2.apply(v) == SIMD3<Double>(-1, 3, 2), "the Pro 2's axes turn sensor y to back and sensor z to up")
    check(ImuAxisMap.one.detail == "right <- x, up <- -y, back <- -z", "the exact map is written for the log")

    let json = (try? JSONEncoder().encode(ImuAxisMap.one)) ?? Data()
    check(String(decoding: json, as: UTF8.self).contains("\"y\":\"-y\""), "a source is saved as a short string")
    check((try? JSONDecoder().decode(ImuAxisMap.self, from: json)) == .one, "an axis map round trips")

    // A sensor axis already used by another app axis is swapped, never duplicated.
    var map = ImuAxisMap.aura
    map.set(ImuAxisMap.Source(.y, inverted: true), for: .x)
    check(map.x == ImuAxisMap.Source(.y, inverted: true), "the chosen source goes on its app axis")
    check(map.y == ImuAxisMap.Source(.x), "the old source moves to the other app axis")
    check(map.z == ImuAxisMap.Source(.z), "the third axis is left alone")
    check(map.isPermutation, "a swap keeps a signed permutation")

    var inverted = ImuAxisMap.aura
    inverted.set(ImuAxisMap.Source(.x, inverted: true), for: .x)
    check(inverted.apply(SIMD3<Double>(2, 3, 4)) == SIMD3<Double>(-2, 3, 4), "a sign on one app axis flips only that axis")
    check(inverted.isPermutation, "a sign change keeps a signed permutation")

    var duplicate = ImuAxisMap.aura
    duplicate.y = ImuAxisMap.Source(.x)
    check(!duplicate.isPermutation, "two app axes on one sensor axis are not a permutation")
    check(ImuAxisMap.Source.all.count == 6, "each row offers six signed choices")
    check(ImuAxisMap.Source(.z, inverted: true).label == "-Z", "a source has a short label")
}

private func tuningChecks() {
    var t = ImuTuning()
    check(t.axes == nil && t.sensitivity == 100 && t.gains == SIMD3<Double>(1, 1, 1), "the defaults keep the model's axes at 100%")

    t.sensitivity = 200
    t.xSensitivity = 50
    t.ySensitivity = 100
    t.zSensitivity = 150
    check(t.gains == SIMD3<Double>(1, 2, 3), "the general sensitivity multiplies each axis")
    check(t.text == "200% (x 50%, y 100%, z 150%)", "the sensitivity is written for the log")

    var wild = ImuTuning(sensitivity: 0, xSensitivity: 1000, ySensitivity: .nan, zSensitivity: -20)
    wild = wild.clamped
    check(wild.sensitivity == 25 && wild.xSensitivity == 300, "sensitivities are brought inside 25 to 300%")
    check(wild.ySensitivity == 100 && wild.zSensitivity == 25, "NaN takes 100% and a negative value the minimum")

    var duplicate = ImuTuning()
    duplicate.axes = ImuAxisMap(x: ImuAxisMap.Source(.x), y: ImuAxisMap.Source(.x), z: ImuAxisMap.Source(.z))
    check(duplicate.clamped.axes == nil, "a map that is not a permutation falls back to the model's axes")
    duplicate.axes = .one
    check(duplicate.clamped.axes == .one, "a valid map is kept")

    var custom = ImuTuning(axes: .one, sensitivity: 150)
    custom.xSensitivity = 50
    check(custom.logLine.contains("custom") && custom.logLine.contains("150%"), "the log line says the map and sensitivity")
}

private func mountChecks() {
    // The mount takes the display's up onto the IMU's up.
    let up = ImuMount.up(rollDeg: 10, pitchDeg: 20)
    let mount = ImuMount.quaternion(rollDeg: 10, pitchDeg: 20)
    let turned = mount.rotate(SIMD3<Double>(0, 1, 0))
    check(near(turned.x, up.x, 1e-9) && near(turned.y, up.y, 1e-9) && near(turned.z, up.z, 1e-9),
          "the mount takes the display's up onto the IMU's up: \(turned)")
    check(ImuMount.quaternion(rollDeg: 0, pitchDeg: 0) == .identity, "a level mount is the identity")
    let angles = ImuMount.angles(up: up)
    check(angles.map { near($0.rollDeg, 10, 1e-6) && near($0.pitchDeg, 20, 1e-6) } ?? false,
          "the mount's angles read back: \(String(describing: angles))")

    var tilted = ImuTuning(mountRollDeg: 100, mountPitchDeg: -100)
    tilted = tilted.clamped
    check(tilted.mountRollDeg == 20 && tilted.mountPitchDeg == -50,
          "mount angles are brought inside -20 to 20 and -50 to 50 degrees")

    // A sensor rolled 10 degrees against the display, with the mount measured: the view is level.
    var ns: UInt64 = 0
    func feed(_ fusion: HeadFusion, seconds: Double, accel: SIMD3<Double>) {
        let n = Int(seconds * 1000)
        for _ in 0..<n {
            fusion.report(ImuSample(timestampNs: ns, gyro: .zero, accel: accel), arrived: Double(ns) / 1e9)
            ns += 1_000_000
        }
    }
    let sensorUp = ImuMount.up(rollDeg: 10, pitchDeg: 0) * 9.81
    let fusion = HeadFusion(axes: .aura, mount: ImuMount.quaternion(rollDeg: 10, pitchDeg: 0))
    feed(fusion, seconds: 4, accel: sensorUp)
    check(abs(viewRollDeg(fusion.view())) < 1, "the mount takes a 10 degree sensor roll out of the view: \(viewRollDeg(fusion.view()))")
    check(abs(viewPitchDeg(fusion.view())) < 1, "and leaves it level in pitch: \(viewPitchDeg(fusion.view()))")

    // The level button's reading is the mount while the display is level.
    let reading = HeadFusion(axes: .aura)
    feed(reading, seconds: 4, accel: ImuMount.up(rollDeg: 8, pitchDeg: -5) * 9.81)
    let got = reading.levelReading()
    check(got.map { near($0.rollDeg, 8, 1) && near($0.pitchDeg, -5, 1) } ?? false,
          "the level reading gives the sensor's mount: \(String(describing: got))")
}

private func fusionGainChecks() {
    let deg = Double.pi / 180
    let level = SIMD3<Double>(0, 9.81, 0)
    var ns: UInt64 = 0

    func feed(_ fusion: HeadFusion, seconds: Double, gyro: SIMD3<Double>, accel: SIMD3<Double>, hz: Double = 1000) {
        let n = Int(seconds * hz)
        for _ in 0..<n {
            fusion.report(ImuSample(timestampNs: ns, gyro: gyro, accel: accel), arrived: Double(ns) / 1e9)
            ns += UInt64(1e9 / hz)
        }
    }

    // 100%: a 30 degree a second yaw for one second turns the view 30 degrees.
    let plain = HeadFusion(axes: .aura)
    feed(plain, seconds: 4, gyro: .zero, accel: level)
    feed(plain, seconds: 1, gyro: SIMD3<Double>(0, 30 * deg, 0), accel: level)
    let plainYaw = plain.view().yaw / deg
    check(abs(plainYaw - 30) < 2, "100% turns a 30 degree head turn into a 30 degree view turn: \(plainYaw)")

    // 200% on yaw: the same turn moves the view twice as far.
    let doubled = HeadFusion(axes: .aura, gain: SIMD3<Double>(1, 2, 1))
    feed(doubled, seconds: 4, gyro: .zero, accel: level)
    feed(doubled, seconds: 1, gyro: SIMD3<Double>(0, 30 * deg, 0), accel: level)
    let doubledYaw = doubled.view().yaw / deg
    check(abs(doubledYaw - 60) < 3, "200% turns the same head turn into 60 degrees: \(doubledYaw)")

    // The gain can change while the fusion runs: the bias is not learnt again and the turn keeps adding.
    let live = HeadFusion(axes: .aura)
    feed(live, seconds: 4, gyro: .zero, accel: level)
    feed(live, seconds: 1, gyro: SIMD3<Double>(0, 30 * deg, 0), accel: level)
    live.setRateGain(SIMD3<Double>(1, 0.5, 1))
    feed(live, seconds: 1, gyro: SIMD3<Double>(0, 30 * deg, 0), accel: level)
    let liveYaw = live.view().yaw / deg
    check(abs(liveYaw - 45) < 3, "a live gain change adds half of the next turn: \(liveYaw)")

    // The One's sensor sends y down. Its mapped samples read level, and a positive sensor y is a turn to the right.
    let one = HeadFusion(axes: .one)
    feed(one, seconds: 4, gyro: .zero, accel: SIMD3<Double>(0, -9.81, 0))
    feed(one, seconds: 1, gyro: SIMD3<Double>(0, 30 * deg, 0), accel: SIMD3<Double>(0, -9.81, 0))
    let oneYaw = one.view().yaw / deg
    check(abs(oneYaw + 30) < 2, "the One's mapped axes turn a positive sensor yaw right: \(oneYaw)")

    // The Pro 2's sensor sends x left, y back, z up. A yaw about the head's up is +z in the sensor, and no roll.
    let pro2 = HeadFusion(axes: .viturePro2)
    let pro2Level = SIMD3<Double>(0, 0, 9.81)
    feed(pro2, seconds: 4, gyro: .zero, accel: pro2Level)
    feed(pro2, seconds: 1, gyro: SIMD3<Double>(0, 0, 30 * deg), accel: pro2Level)
    let pro2Yaw = pro2.view().yaw / deg
    check(abs(pro2Yaw - 30) < 2, "the Pro 2's mapped axes turn a sensor +z yaw left: \(pro2Yaw)")
    check(abs(viewRollDeg(pro2.view())) < 1, "a pure yaw with the Pro 2's axes does not roll: \(viewRollDeg(pro2.view()))")
}

private func recentreChecks() {
    let deg = Double.pi / 180
    var ns: UInt64 = 0

    func feed(_ fusion: HeadFusion, seconds: Double, accel: SIMD3<Double>) {
        let n = Int(seconds * 1000)
        for _ in 0..<n {
            fusion.report(ImuSample(timestampNs: ns, gyro: .zero, accel: accel), arrived: Double(ns) / 1e9)
            ns += 1_000_000
        }
    }

    // A head rolled 10 degrees: the accelerometer's reaction to gravity tilts with it. Recentre takes the whole pose
    // as the target, so the view reads no yaw, pitch or roll.
    let roll = 10 * deg
    let level = SIMD3<Double>(0, 9.81, 0)
    let rolled = SIMD3<Double>(sin(roll) * 9.81, cos(roll) * 9.81, 0)
    let fusion = HeadFusion(axes: .aura)
    feed(fusion, seconds: 4, accel: level)
    feed(fusion, seconds: 5, accel: rolled)
    let before = viewRollDeg(fusion.view())
    check(abs(abs(before) - 10) < 2, "the fusion draws a 10 degree head roll: \(before)")
    fusion.recentre(yawDeg: 0)
    feed(fusion, seconds: 0.2, accel: rolled)
    check(abs(viewRollDeg(fusion.view())) < 1, "recentre zeroes the roll: \(viewRollDeg(fusion.view()))")
    check(abs(fusion.view().yaw / deg) < 1, "recentre zeroes the yaw: \(fusion.view().yaw / deg)")
}

private func tuningSettingsChecks() {
    let older = try? JSONDecoder().decode(SpaceSettings.self, from: Data(#"{"screens": 3}"#.utf8))
    check(older?.imuTunings.isEmpty == true, "an older settings file has no motion sensor tuning")

    var s = SpaceSettings()
    let pro2 = ImuTuning(axes: .one, sensitivity: 150, xSensitivity: 50, mountRollDeg: 2.5, mountPitchDeg: -8.5)
    s.setImuTuning(pro2, for: "35CA:1301")
    check(s.imuTuning(for: "35CA:1301") == pro2.clamped, "a model's tuning is kept under its USB key")
    check(s.imuTuning(for: "3318:0439") == ImuTuning(), "another model keeps the defaults")
    check(s.imuTunings.count == 1, "only the model that was changed is stored")

    let json = (try? JSONEncoder().encode(s)) ?? Data()
    let back = try? JSONDecoder().decode(SpaceSettings.self, from: json)
    check(back?.imuTuning(for: "35CA:1301") == pro2.clamped, "a model's tuning round trips")
    check(back?.imuTuning(for: "35CA:1301").mountRollDeg == 2.5 && back?.imuTuning(for: "35CA:1301").mountPitchDeg == -8.5,
          "the mount is saved and read back")
    check(String(decoding: json, as: UTF8.self).contains("35CA:1301"), "the USB key is the settings key")

    s.setImuTuning(ImuTuning(), for: "35CA:1301")
    check(s.imuTunings.isEmpty, "resetting a model forgets its entry")

    var wild = ImuTuning()
    wild.sensitivity = 0
    wild.xSensitivity = 1000
    let read = try? JSONDecoder().decode(SpaceSettings.self, from: Data(#"{"imuTunings":{"35CA:1301":{"sensitivity":0,"xSensitivity":1000}}}"#.utf8))
    check(read?.imuTuning(for: "35CA:1301").clamped == wild.clamped, "a file's out-of-range values are clamped")
    let partial = try? JSONDecoder().decode(SpaceSettings.self, from: Data(#"{"imuTunings":{"35CA:1301":{"sensitivity":150}}}"#.utf8))
    check(partial?.imuTuning(for: "35CA:1301").xSensitivity == 100, "a missing field takes its default")
}

private func pro2ReportChecks() {
    check(Glasses.viturePro2 == 0x1301, "the Pro 2's USB product is 1301")
    check(Glasses.vitureNames[Glasses.viturePro2] == "VITURE Pro 2", "the Pro 2 has its own name")
    let pro2 = Glasses(name: "VITURE Pro 2", family: .viture, vendor: Glasses.viture, product: Glasses.viturePro2)
    check(pro2.key == "35CA:1301", "the Pro 2's settings key")
    check(pro2.isVitureGen2 && !pro2.isBeast, "the Pro 2 is second generation but not a Beast")
    check(!pro2.isVitureGen1 && pro2.hidImu, "the Pro 2 keeps the later reader over USB HID")
    check(pro2.axes == .viturePro2, "the Pro 2 starts with x left, y back, z up")
    check(GlassesOptics.diagonalDeg(glasses: pro2) == 50, "the Pro 2 shows the published 50 degree diagonal")
    check(VitureImuProtocol.imuInterface(Glasses.viturePro2) == 0, "the Pro 2's stream is on interface 0")
    check(VitureImuProtocol.imuInterface(Glasses.vitureBeast) == 5, "the Beast's stream is on interface 5")
    check(VitureImuProtocol.imuInterface(0x9999) == nil, "an unknown VITURE model's interface is not assumed")

    let lines = GlassesReport.modelLines(pro2)
    check(lines.contains { $0.contains("VITURE Pro 2") }, "the report names the Pro 2")
    check(lines.contains { $0.contains("interface 0") }, "the report names its HID interface")
    check(lines.contains { $0.contains("x left, y back, z up") }, "the report names its automatic axes")
    check(lines.contains { $0.contains("has been run with Pocket XR on a Mac") }, "the report says the Pro 2 has been run on a Mac")
    check(!lines.contains { $0.contains("untested here") }, "the report does not call the Pro 2 untested")

    let custom = ImuTuning(axes: .one, sensitivity: 150, mountRollDeg: 2.5, mountPitchDeg: -8.5)
    let tuned = GlassesReport.modelLines(pro2, tuning: custom)
    check(tuned.contains { $0.contains("(custom)") }, "the report marks a custom axis map")
    check(tuned.contains { $0.contains("Motion sensor tuning") }, "the report includes the tuning")
    check(tuned.contains { $0.contains("mount roll") }, "the report includes the mount")
}
