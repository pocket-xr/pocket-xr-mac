import Foundation

// First generation VITURE glasses (VitureGen1Protocol, VitureGen1Framer): the ports of Pocket XR's
// VitureGen1ProtocolTest, and which glasses take this reader. No real glasses' packets: the project has none.

func vitureGen1Checks() {
    let digits: [UInt8] = Array("123456789".utf8)
    // CRC-16/CCITT-FALSE (start 0xFFFF) and CRC-16/XMODEM (start 0) of "123456789"
    check(VitureGen1Protocol.crc16(digits, from: 0, count: digits.count, start: 0xFFFF) == 0x29B1, "the CRC from 0xFFFF is CCITT-FALSE's")
    check(VitureGen1Protocol.crc16(digits, from: 0, count: digits.count, start: 0) == 0x31C3, "the CRC from 0 is XMODEM's")

    check(VitureGen1Protocol.isGen1(0x1131), "the Luma (and Luma XR) is first generation")
    check(VitureGen1Protocol.isGen1(0x101D), "the Pro is first generation")
    check(VitureGen1Protocol.isGen1(0x1019) && VitureGen1Protocol.isGen1(0x1121) && VitureGen1Protocol.isGen1(0x1141), "the other Pro and Luma Pro ids are first generation")
    check(!VitureGen1Protocol.isGen1(0x1211) && !VitureGen1Protocol.isGen1(0x1201), "the Beast is not")
    check(!VitureGen1Protocol.isGen1(nil), "no product is not")

    let luma = Glasses(name: "VITURE Luma XR", family: .viture, vendor: Glasses.viture, product: 0x1131)
    check(luma.isVitureGen1 && !luma.isBeast, "Luma XR glasses take the first generation reader")
    check(luma.axes == .aura, "its samples are in head axes")
    check(luma.hidImu, "it is read over USB HID")
    let beast = Glasses(name: "VITURE Beast", family: .viture, vendor: Glasses.viture, product: 0x1211)
    check(!beast.isVitureGen1, "the Beast keeps the later reader")
    let air = Glasses(name: "XREAL Air", family: .air, vendor: Glasses.xreal, product: 0x1131)
    check(!air.isVitureGen1, "another maker's product with the same number is not VITURE")

    // The start, built as VITURE_PROTOCOL.md builds it
    let w: [UInt8] = VitureGen1Protocol.imuOn(counter: 0, variant: .webxr)
    check(w.count == 64, "a command is 64 bytes")
    check(w[0] == 0xFF && w[1] == 0xFE, "a command starts FF FE")
    check(w[4] == 14 && w[5] == 0, "its length: 8 + 2 + 2 + 1 data + 1 end marker")
    check(w[14] == 0x15 && w[15] == 0, "command 0x15")
    check(w[18] == 1 && w[19] == 3, "data 1, then the end marker")
    let wc: Int = VitureGen1Protocol.crc16(w, from: 4, count: 16, start: 0xFFFF)
    check(Int(w[2]) == wc >> 8 && Int(w[3]) == wc & 0xFF, "its CRC from 0xFFFF, big endian")

    // ... and as viture_connection.c builds it
    let c: [UInt8] = VitureGen1Protocol.imuOn(counter: 0, variant: .c)
    check(c[4] == 13, "its length: 0x0c + 1 data byte, no end marker")
    check(c[18] == 1 && c[19] == 0, "data 1, no end marker")
    let cc: Int = VitureGen1Protocol.crc16(c, from: 4, count: 15, start: 0)
    check(Int(c[2]) == cc & 0xFF && Int(c[3]) == cc >> 8, "its CRC from 0, little endian")
    check(VitureGen1Protocol.Variant.webxr.other == .c && VitureGen1Protocol.Variant.c.other == .webxr, "the two ways take turns")

    let off: [UInt8] = VitureGen1Protocol.imuOff(counter: 3, variant: .webxr)
    check(off[18] == 0, "the stop sends 0")
    check(off[16] == 3, "with the message counter")

    // Motion: three big endian floats
    if let a = VitureGen1Protocol.angles(VitureGen1Protocol.encodeImu(1.5, -20, 90)) {
        check(a.x == 1.5 && a.y == -20 && a.z == 90, "the angles read back: \(a)")
    } else {
        check(false, "a motion packet holds angles")
    }
    var answer: [UInt8] = VitureGen1Protocol.encodeImu(1, 2, 3)
    answer[1] = 0xFD
    check(VitureGen1Protocol.angles(answer) == nil, "an answer holds no angles")
    check(VitureGen1Protocol.angles(Array(VitureGen1Protocol.encodeImu(1, 2, 3)[0..<20])) == nil, "a short packet holds none")
    check(VitureGen1Protocol.angles(VitureGen1Protocol.encodeImu(.nan, 0, 0)) == nil, "a packet that holds no number is refused")
    check(VitureImuProtocol.readFrame(VitureGen1Protocol.encodeImu(1, 2, 3)) == nil, "a first generation packet is not a later VITURE frame")

    // Level: gravity's reaction straight up, no turn
    var level = VitureGen1Framer()
    if let s = level.sample(VitureGen1Protocol.encodeImu(0, 0, 0), hostNs: 0) {
        check(near(s.accel.x, 0, 1e-4) && near(s.accel.y, AirImuProtocol.g, 1e-4) && near(s.accel.z, 0, 1e-4), "level reads gravity up: \(s.accel)")
        check(s.gyro == .zero, "the first pose has no turn")
    } else {
        check(false, "a level pose gives a sample")
    }

    // a1 is the up and down angle (pitch, a turn about x by -a1): gravity's reaction leaves y by 30 degrees, toward
    // the head's back, and keeps its size.
    var down = VitureGen1Framer()
    if let s = down.sample(VitureGen1Protocol.encodeImu(0, 30, 0), hostNs: 0) {
        let size: Double = (s.accel.x * s.accel.x + s.accel.y * s.accel.y + s.accel.z * s.accel.z).squareRoot()
        check(near(size, AirImuProtocol.g, 1e-3), "gravity keeps its size")
        check(near(s.accel.y, AirImuProtocol.g * cos(Double.pi / 6), 1e-3), "and leaves y by 30 degrees")
        check(near(s.accel.x, 0, 1e-4), "with none of it to the side")
        check(near(s.accel.z, AirImuProtocol.g * 0.5, 1e-3), "toward +z: \(s.accel)")
    } else {
        check(false, "a tilted pose gives a sample")
    }

    // a2 is the left and right angle: 1 degree a sample at 100 Hz is 100 deg/s about y
    var turn = VitureGen1Framer(nominalHz: 100)
    var last: ImuSample?
    for i in 0...5 {
        if let s = turn.sample(VitureGen1Protocol.encodeImu(0, 0, Float(i)), hostNs: UInt64(i) * 10_000_000) { last = s }
    }
    if let g = last?.gyro {
        check(near(g.y, 100 * Double.pi / 180, 0.02), "turning left reads as a turn about up: \(g)")
        check(abs(g.x) < 1e-3 && abs(g.z) < 1e-3, "and about nothing else")
    } else {
        check(false, "the turn gives samples")
    }

    // Android 1.6.59 (pocket-xr/pocket-xr#240): a roll of a0 is the same turn about the head's own front at every
    // heading; built roll first, it was about a fixed axis, inverted facing backwards
    for heading: Double in [0, 90, 180, -135] {
        let level: Quat = VitureGen1Protocol.orientation(SIMD3<Double>(0, 0, heading))
        let rolled: Quat = VitureGen1Protocol.orientation(SIMD3<Double>(10, 0, heading))
        let inHead: Quat = level.conjugate * rolled
        let want: Quat = VitureGen1Protocol.aboutZ(-10 * Double.pi / 180)
        let off: Double = VitureGen1Protocol.angleBetween(inHead, want)
        check(off < 1e-3, "heading \(heading): a roll is about the head's front (\(off) rad off)")
    }
    // The reported case through the framer: facing away from the zero heading, a roll still reads as a turn about the
    // head's z with the same sign, not a nod and not inverted
    for heading: Float in [0, 180] {
        var f = VitureGen1Framer(nominalHz: 100)
        var g: SIMD3<Double>?
        for i in 0...5 {
            if let s = f.sample(VitureGen1Protocol.encodeImu(Float(i), 0, heading), hostNs: UInt64(i) * 10_000_000) { g = s.gyro }
        }
        if let g {
            check(near(g.z, -100 * Double.pi / 180, 0.02), "heading \(heading): rolling reads as a turn about z: \(g)")
            check(abs(g.x) < 1e-3 && abs(g.y) < 1e-3, "heading \(heading): and about nothing else: \(g)")
        } else {
            check(false, "heading \(heading): the roll gives samples")
        }
    }

    // Through the fusion: a 30 degree turn to the left in 1 s turns the view left about 30 degrees
    let fusion = HeadFusion(axes: luma.axes)
    fusion.logs = false
    var feed = VitureGen1Framer(nominalHz: 100)
    var ns: UInt64 = 0
    for _ in 0..<300 { // 3 s still at 100 reports a second: the fusion learns its bias
        if let s = feed.sample(VitureGen1Protocol.encodeImu(0, 0, 0), hostNs: ns) { fusion.report(s) }
        ns += 10_000_000
    }
    check(fusion.biasReady, "3 s still at 100 reports a second teach the bias")
    for i in 1...100 {
        if let s = feed.sample(VitureGen1Protocol.encodeImu(0, 0, Float(i) * 0.3), hostNs: ns) { fusion.report(s) }
        ns += 10_000_000
    }
    check(near(fusion.view().yaw * 180 / Double.pi, 30, 2), "a 30 degree turn left turns the view about 30 degrees left: \(fusion.view().yaw * 180 / Double.pi)")

    var answers = VitureGen1Framer()
    var a: [UInt8] = [UInt8](repeating: 0, count: 64)
    a[0] = 0xFF
    a[1] = 0xFD
    check(answers.sample(a, hostNs: 0) == nil, "an answer is no sample")
    check(answers.other == 1 && answers.imu == 0, "it is counted as another report")
    check(answers.sample([0x10, 0x00, 0x01], hostNs: 0) == nil && answers.bad == 1, "a stranger is counted as bad")

    check(VitureGen1Framer.turnRate(from: .identity, to: .identity, dt: 0.01) == .zero, "no turn reads as none")
}
