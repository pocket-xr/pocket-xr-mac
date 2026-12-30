import Foundation

/// The six doubles of a pose packet.
private func packet(_ v: [Double], extra: [UInt8] = []) -> [UInt8] {
    v.flatMap { d in (0..<8).map { UInt8((d.bitPattern >> (UInt64($0) * 8)) & 0xFF) } } + extra
}

private func same(_ a: SIMD3<Double>, _ x: Double, _ y: Double, _ z: Double) -> Bool {
    near(a.x, x, 1e-9) && near(a.y, y, 1e-9) && near(a.z, z, 1e-9)
}

/// Head poses worked out by another program on this Mac (PosePacket, HeadFusion.pose), and the Luma Ultra's place in it.
func poseLinkChecks() {
    // The frame, by where the head's forward, up and right end up.
    let forward = SIMD3<Double>(0, 0, -1), up = SIMD3<Double>(0, 1, 0), right = SIMD3<Double>(1, 0, 0)
    let level = PosePacket.orientation(packet([1, 2, 3, 0, 0, 0]))
    check(level.map { same($0.rotate(forward), 0, 0, -1) && same($0.rotate(up), 0, 1, 0) } == true, "level and ahead")
    let left = PosePacket.orientation(packet([0, 0, 0, 90, 0, 0]))
    check(left.map { same($0.rotate(forward), -1, 0, 0) && same($0.rotate(up), 0, 1, 0) } == true, "yaw positive looks left")
    let down = PosePacket.orientation(packet([0, 0, 0, 0, 90, 0]))
    check(down.map { same($0.rotate(forward), 0, -1, 0) && same($0.rotate(right), 1, 0, 0) } == true, "pitch positive looks down")
    let tilt = PosePacket.orientation(packet([0, 0, 0, 0, 0, 90]))
    check(tilt.map { same($0.rotate(forward), 0, 0, -1) && same($0.rotate(up), 1, 0, 0) } == true, "roll positive tilts right")
    check(PosePacket.orientation(packet([0, 0, 0, 30, 10, 5], extra: [1, 0, 0, 0])) != nil, "with XR Linux Driver's frame counter")
    check(PosePacket.orientation(Array(packet([0, 0, 0, 0, 0, 0]).dropLast())) == nil, "too short")
    check(PosePacket.orientation(packet([0, 0, 0, .nan, 0, 0])) == nil, "not a number")
    check(PosePacket.orientation(packet([0, .infinity, 0, 0, 0, 0])) == nil, "infinite")

    // A steady turn to the left at 50 degrees a second, 200 poses a second, from a heading of 40.
    func at(_ deg: Double) -> Quat { PosePacket.orientation(yawDeg: deg, pitchDeg: 0, rollDeg: 0) }
    let f = HeadFusion(axes: .aura)
    var got = [HeadSample]()
    f.setSampleSink { got.append($0) }
    for i in 0...200 { f.pose(at(40 + 0.25 * Double(i)), arrived: 100 + Double(i) * 0.005) }
    check(got.count == 201 && f.count == 201, "every pose is handed on")
    check(got.first.map { near($0.orientation.yaw, 0, 1e-9) } == true, "the first pose is straight ahead")
    check(got.last.map { near($0.orientation.yaw * 180 / .pi, 50, 1e-6) } == true, "the turn since then")
    check(got.last.map { near($0.rate.y * 180 / .pi, 50, 1e-6) && near($0.rate.x, 0, 1e-9) } == true, "the head's rate")
    check(got.last?.hostTime == 101 && f.biasReady && f.recentres == 1, "stamped as it arrived; no bias to learn")
    f.recentre()
    f.pose(at(90), arrived: 101.005)
    check(near(f.view().yaw, 0, 1e-9) && f.recentres == 2, "a recentre takes the next pose")
    f.pose(at(95), arrived: 103)
    check(got.last.map { $0.rate == .zero } == true, "no rate across a gap")
    check(f.recentres == 2 && near(f.view().yaw * 180 / .pi, 5, 1e-6), "a short gap keeps the heading")
    f.pose(at(170), arrived: 110)
    check(f.recentres == 3 && near(f.view().yaw, 0, 1e-9), "a long silence takes the heading anew")
    f.pose(at(10), arrived: 110.01)
    check(got.last.map { $0.rate == .zero } == true, "a jump is not a turn")
    let before = got.count
    f.pose(Quat(.nan, 0, 0, 0), arrived: 111)
    check(got.count == before, "a pose that is not a number is dropped")

    // A recentre by hand with the head 18 degrees down and leaning 4 (a tester's Luma Ultra on 0.5.26: the more they
    // looked to a side the more the screens leant, unless they recentred with the head held up). The screens stay level
    // wherever the head turns, and the head's turn rate is in the axes the pose is in.
    let m = HeadFusion(axes: .aura)
    var clock = 100.0
    func pose(_ yaw: Double, _ pitchDown: Double, _ roll: Double) {
        clock += 0.005
        m.pose(PosePacket.orientation(yawDeg: yaw, pitchDeg: pitchDown, rollDeg: roll), arrived: clock)
    }
    pose(20, 18, 4)
    m.recentre(yawDeg: 18, pitchDeg: 5)
    pose(20, 18, 4)
    func leanDeg(_ q: Quat) -> Double { asin(max(-1, min(1, q.rotate(right).y))) * 180 / .pi }
    func upDeg(_ q: Quat) -> Double { asin(max(-1, min(1, q.rotate(forward).y))) * 180 / .pi }
    check(near(m.view().yaw * 180 / .pi, 18, 1e-6) && near(upDeg(m.view()), 5, 1e-6) && near(leanDeg(m.view()), 0, 1e-6),
          "a recentre by hand puts the screen in the middle, level")
    for turn in [-90.0, -45, -20, 20, 45, 90] {
        pose(20 + turn, 18, 4)
        check(near(leanDeg(m.view()), 0, 1e-6) && near(upDeg(m.view()), 5, 1e-6), "the screens stay level \(turn) degrees to the side (\(leanDeg(m.view())))")
    }
    var rolledRate: HeadSample?
    m.setSampleSink { rolledRate = $0 }
    m.recentre(yawDeg: 0, pitchDeg: 0)
    for i in 0...40 { pose(Double(i) * 0.25, 0, 30) }
    check(rolledRate.map { near($0.rate.y * 180 / .pi, 50, 1e-6) && near($0.rate.x, 0, 1e-6) } == true, "the rate is turned with the roll taken off")

    // The Luma Ultra as a tester's MacBook lists it: a vendor specific device, and HID only on its microphone.
    let usb = [
        UsbDeviceInfo(vendor: Glasses.viture, product: Glasses.vitureMicrophone, interfaceClasses: [1, 1, 3, 3, 3], name: "VITURE Microphone"),
        UsbDeviceInfo(vendor: Glasses.viture, product: 0x1104, interfaceClasses: [0xFF], name: "VITURE Luma Ultra XR GLASSES"),
    ]
    let luma = Glasses.detect(usb)
    check(luma?.product == 0x1104 && luma?.posedByMaker == true, "the Luma Ultra")
    check(luma?.hidImu == false && luma?.trackingOnMac == false, "nothing of its own to read")
    check(luma.map { g in GlassesReport.modelLines(g).contains { $0.contains("VITURE's own software") } } == true, "the report says so")
    check(luma.map { g in GlassesReport.modelLines(g).contains { $0.hasPrefix("Head axes") } } == false, "no sensor axes")
    check(!GlassesReport.transport(usb[1]).contains("USB HID, "), "not called USB HID in the USB list")
    let pro = Glasses(name: "VITURE Pro XR", family: .viture, vendor: Glasses.viture, product: 0x1019)
    check(pro.hidImu && !pro.posedByMaker, "other VITURE glasses as before")
    check(Glasses.posedByMaker(key: "35CA:1104") && !Glasses.posedByMaker(key: "35CA:1019") && !Glasses.posedByMaker(key: nil), "by settings key")
}
