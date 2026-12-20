import XCTest
import simd
@testable import PocketXRCore

final class ImuFramerTests: XCTestCase {
    func testReadsAReportSplitAcrossReads() {
        let s = ImuSample(timestampNs: 123_456_789, gyro: SIMD3(0.1, -0.2, 0.3), accel: SIMD3(0, 9.8, 0), temperature: 31)
        let frame = ImuFramer.encode(s)
        XCTAssertEqual(frame.count, 134)
        let f = ImuFramer()
        XCTAssertTrue(f.feed(Array(frame[0..<50])).isEmpty)
        let got = f.feed(Array(frame[50...]))
        XCTAssertEqual(got.count, 1)
        XCTAssertEqual(got[0].timestampNs, 123_456_789)
        XCTAssertEqual(got[0].gyro.y, -0.2, accuracy: 1e-6)
        XCTAssertEqual(got[0].accel.y, 9.8, accuracy: 1e-5)
    }

    func testSkipsNoiseAndOtherReportTypesAndTheOlderMagic() {
        let a = ImuFramer.encode(ImuSample(timestampNs: 1, gyro: .zero, accel: SIMD3(0, 9.8, 0)))
        let mag = ImuFramer.encode(ImuSample(timestampNs: 2, gyro: .zero, accel: .zero), type: 0x04)
        let b = ImuFramer.encode(ImuSample(timestampNs: 3, gyro: .zero, accel: SIMD3(0, 9.8, 0)), magic0: 0x27)
        let f = ImuFramer()
        let got = f.feed([0x00, 0x28, 0x99] + a + mag + b)
        XCTAssertEqual(got.map(\.timestampNs), [1, 3])
        XCTAssertEqual(f.reports, 3)
    }
}

final class HeadFusionTests: XCTestCase {
    private func feed(_ f: HeadFusion, seconds: Double, gyro: SIMD3<Double>, hz: Double = 1000,
                      accel: SIMD3<Double> = SIMD3(0, 9.81, 0), start: inout UInt64) {
        f.logs = false
        let step = UInt64((1e9 / hz).rounded())
        for _ in 0..<Int((seconds * hz).rounded()) {
            start += step
            f.report(ImuSample(timestampNs: start, gyro: gyro, accel: accel))
        }
    }

    func testAStillHeadLooksAheadAndLearnsItsBias() {
        let f = HeadFusion(axes: .aura)
        var t: UInt64 = 0
        feed(f, seconds: 3, gyro: SIMD3(0, 0.5 * .pi / 180, 0), start: &t)
        XCTAssertTrue(f.biasReady)
        let before = f.view().yaw
        feed(f, seconds: 5, gyro: SIMD3(0, 0.5 * .pi / 180, 0), start: &t)
        // With the bias learnt, a still head stays still: well under the 2.5 degrees 5 s of drift would give.
        XCTAssertEqual(f.view().yaw, before, accuracy: 0.2 * .pi / 180)
    }

    func testAHundredReportsASecondStillLearnInTwoSeconds() {
        // The Pro 2 reports sensor z as up (app yaw): 1.5 deg/s there is above the Aura's own 1 deg/s cap.
        let f = HeadFusion(axes: .viturePro2)
        var t: UInt64 = 0
        let bias = SIMD3<Double>(0, 0, 1.5 * .pi / 180)
        let up = SIMD3<Double>(0, 0, 9.81) // the Pro 2's sensor z is up
        feed(f, seconds: 2.5, gyro: bias, hz: 100, accel: up, start: &t)
        XCTAssertTrue(f.biasReady, "two and a half still seconds at 100 reports a second teach the bias")
        let before = f.view().yaw
        feed(f, seconds: 5, gyro: bias, hz: 100, accel: up, start: &t)
        XCTAssertEqual(f.view().yaw, before, accuracy: 0.2 * .pi / 180, "a still head stays still at 100 reports a second")
    }

    private struct TestNoise {
        var state: UInt64
        mutating func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let top = state >> 11
            return Double(top) / 9007199254740992.0 * 2 - 1
        }
    }

    func testNoisyPitchDoesNotBlockTheYawBias() {
        // The Pro 2's pitch axis is the noisy one on a worn head; the yaw bias must learn without it.
        let f = HeadFusion(axes: .viturePro2)
        f.logs = false
        var t: UInt64 = 0
        var noise = TestNoise(state: 42)
        let up = SIMD3<Double>(0, 0, 9.81) // the Pro 2's sensor z is up
        let rad = Double.pi / 180
        func sample() -> ImuSample {
            t += 10_000_000
            let g = SIMD3<Double>(1.6 * noise.next(),
                                  1.0 * noise.next(),
                                  -0.3 * rad + 0.1 * rad * noise.next())
            return ImuSample(timestampNs: t, gyro: g, accel: up)
        }
        for _ in 0..<250 { f.report(sample()) } // 2.5 s at 100 a second
        XCTAssertTrue(f.biasReady, "the yaw bias learns even with a noisy pitch axis")
        XCTAssertEqual(f.learntBias?.y ?? 0, -0.3 * rad, accuracy: 0.1 * rad, "the yaw bias is the calm axis's")
        let before = f.view().yaw
        for _ in 0..<500 { f.report(sample()) } // 5 s more
        XCTAssertEqual(f.view().yaw, before, accuracy: 0.5 * rad, "the noisy pitch axis does not drift the yaw")
    }

    func testNoisyPitchOnTheAuraDoesNotBlockTheYawBias() {
        let f = HeadFusion(axes: .aura)
        f.logs = false
        var t: UInt64 = 0
        var noise = TestNoise(state: 99)
        let rad = Double.pi / 180
        let up = SIMD3<Double>(0, 9.81, 0)
        for _ in 0..<250 {
            t += 10_000_000
            let g = SIMD3<Double>(1.6 * noise.next(),
                                  -0.3 * rad + 0.1 * rad * noise.next(),
                                  1.0 * noise.next())
            f.report(ImuSample(timestampNs: t, gyro: g, accel: up))
        }
        XCTAssertTrue(f.biasReady, "the Aura's yaw bias learns through a noisy pitch axis")
        XCTAssertEqual(f.learntBias?.y ?? 0, -0.3 * rad, accuracy: 0.1 * rad)
    }

    func testAModelKeepsItsCapWithACustomAxesMap() {
        let rad = Double.pi / 180
        let auraCap = HeadFusion.restMax(for: .aura)
        let otherCap = HeadFusion.restMax(for: .one)
        // A 1.5 deg/s yaw bias fits the usual glasses' 3 deg/s cap, not the Aura's 1 deg/s one.
        XCTAssertTrue(HeadFusion(axes: .one, bias: SIMD3(0, 1.5 * rad, 0),
                                 modelRestMax: otherCap).biasReady)
        XCTAssertFalse(HeadFusion(axes: .one, bias: SIMD3(0, 1.5 * rad, 0),
                                  modelRestMax: auraCap).biasReady,
                       "a custom map keeps the Aura's tighter cap")
        let learning = HeadFusion(axes: .one, modelRestMax: auraCap)
        learning.logs = false
        var t: UInt64 = 0
        feed(learning, seconds: 3, gyro: SIMD3(0, 1.5 * rad, 0),
             accel: SIMD3(0, -9.81, 0), start: &t)
        XCTAssertFalse(learning.biasReady, "the Aura's cap is used to refuse a block, not only for a seed")
    }

    func testAStoredBiasIsCorrectedEvenWithNoisyPitch() {
        // What the log showed: a stored yaw bias of the wrong sign stayed for half a minute because the pitch was
        // noisy. The first quiet run must replace it even so.
        let rad = Double.pi / 180
        let f = HeadFusion(axes: .viturePro2, bias: SIMD3<Double>(0, 0, 0.2 * rad))
        f.logs = false
        XCTAssertTrue(f.biasReady)
        var t: UInt64 = 0
        var noise = TestNoise(state: 7)
        let up = SIMD3<Double>(0, 0, 9.81)
        for _ in 0..<250 {
            t += 10_000_000
            let g = SIMD3<Double>(1.6 * noise.next(),
                                  1.0 * noise.next(),
                                  -0.3 * rad + 0.1 * rad * noise.next())
            f.report(ImuSample(timestampNs: t, gyro: g, accel: up))
        }
        XCTAssertEqual(f.learntBias?.y ?? 0, -0.3 * rad, accuracy: 0.1 * rad,
                       "a stored bias is replaced in the first quiet run, not after the pitch settles")
    }

    func testASeededBiasStartsCorrected() {
        let bias = SIMD3<Double>(0, 0.5 * .pi / 180, 0)
        let f = HeadFusion(axes: .aura, bias: bias)
        XCTAssertTrue(f.biasReady)
        var t: UInt64 = 0
        feed(f, seconds: 5, gyro: bias, start: &t)
        XCTAssertEqual(f.view().yaw, 0, accuracy: 0.05 * .pi / 180)
    }

    func testASlowTurnDoesNotReplaceTheLearntBias() {
        let f = HeadFusion(axes: .aura)
        var t: UInt64 = 0
        let bias = SIMD3<Double>(0, 0.5 * .pi / 180, 0)
        feed(f, seconds: 3, gyro: bias, start: &t)
        guard let learnt = f.learntBias else { return XCTFail("the bias is learnt") }
        // A slow turn passes the stillness spread test but is 2 deg/s from the learnt bias: it must not change it.
        feed(f, seconds: 2.5, gyro: bias + SIMD3(0, 2.0 * .pi / 180, 0), start: &t)
        guard let after = f.learntBias else { return XCTFail("the bias is still known") }
        XCTAssertEqual(after.y, learnt.y, accuracy: 0.1 * .pi / 180, "a slow turn is not taken for drift")
    }

    func testTurningLeftTurnsTheViewLeft() {
        let f = HeadFusion(axes: .aura)
        var t: UInt64 = 0
        feed(f, seconds: 2.5, gyro: .zero, start: &t)
        feed(f, seconds: 1, gyro: SIMD3(0, 30 * .pi / 180, 0), start: &t) // 30 deg/s for 1 s, left
        XCTAssertEqual(f.view().yaw * 180 / .pi, 30, accuracy: 1.5)
        f.recentre()
        feed(f, seconds: 0.01, gyro: .zero, start: &t)
        XCTAssertEqual(f.view().yaw, 0, accuracy: 0.01)
    }

    func testTheOneFamilysAxesAreFlipped() {
        let f = HeadFusion(axes: .one)
        f.logs = false
        var t: UInt64 = 0
        // The One reports y down, so "up" gravity reads negative y and a left turn is a negative y rate.
        for _ in 0..<2500 {
            t += 1_000_000
            f.report(ImuSample(timestampNs: t, gyro: .zero, accel: SIMD3(0, -9.81, 0)))
        }
        for _ in 0..<1000 {
            t += 1_000_000
            f.report(ImuSample(timestampNs: t, gyro: SIMD3(0, -30 * .pi / 180, 0), accel: SIMD3(0, -9.81, 0)))
        }
        XCTAssertEqual(f.view().yaw * 180 / .pi, 30, accuracy: 1.5)
    }
}

final class HeadAnglesTests: XCTestCase {
    private let rad = Double.pi / 180

    func testTheHeadingIsLeftPositiveAndTheRollRightPositive() {
        let left = HeadMath.yawPitchRollDeg(Quat.aboutY(20 * rad))
        XCTAssertEqual(left.yaw, 20, accuracy: 1e-6)
        XCTAssertEqual(left.pitch, 0, accuracy: 1e-6)
        XCTAssertEqual(left.roll, 0, accuracy: 1e-6)
        let right = HeadMath.yawPitchRollDeg(Quat.aboutY(-20 * rad))
        XCTAssertEqual(right.yaw, -20, accuracy: 1e-6)
        // A head tilted to the right is a turn about the back axis the other way.
        let rolled = HeadMath.yawPitchRollDeg(Quat(cos(-12 * rad / 2), 0, 0, sin(-12 * rad / 2)))
        XCTAssertEqual(rolled.roll, 12, accuracy: 1e-6)
    }

    func testTheThreeAnglesComeBackTogether() {
        let q = (Quat.aboutY(30 * rad) * Quat.aboutX(20 * rad)
            * Quat(cos(-10 * rad / 2), 0, 0, sin(-10 * rad / 2))).normalized
        let a = HeadMath.yawPitchRollDeg(q)
        XCTAssertEqual(a.yaw, 30, accuracy: 1e-6)
        XCTAssertEqual(a.pitch, 20, accuracy: 1e-6)
        XCTAssertEqual(a.roll, 10, accuracy: 1e-6)
    }

    func testTheViturePoseGivesBackTheAnglesItWasBuiltFrom() {
        // Roll 12 right, pitch 5 up, heading 30 left.
        let a = HeadMath.yawPitchRollDeg(VitureGen1Protocol.orientation(SIMD3<Double>(12, -5, 30)))
        XCTAssertEqual(a.yaw, 30, accuracy: 1e-6)
        XCTAssertEqual(a.pitch, 5, accuracy: 1e-6)
        XCTAssertEqual(a.roll, 12, accuracy: 1e-6)
    }
}

final class ControlWireTests: XCTestCase {
    func testThe3DSetIsTheBytesPocketXRSends() throws {
        // Pocket XR's capture: `2822 00000008 <id> 1a020801` goes out when a 3D space starts.
        let id = ControlWire.rpcId(0)
        let f = try ControlWire.stereoSetFrame(id, sbs: true)
        XCTAssertEqual(f, [0x28, 0x22, 0, 0, 0, 8, 0x80, 0, 0, 1, 0x1A, 0x02, 0x08, 0x01])
        // Off is an empty request.
        XCTAssertEqual(try ControlWire.stereoSetFrame(id, sbs: false), [0x28, 0x22, 0, 0, 0, 6, 0x80, 0, 0, 1, 0x1A, 0x00])
    }

    func testNothingOutsideTheAllowListIsBuilt() {
        for t in [10079, 10325, 10326, 10327, 10328, 10116, 10110] {
            XCTAssertThrowsError(try ControlWire.rpc(t, 0x8000_0001))
        }
        XCTAssertTrue(ControlWire.sendable.isDisjoint(with: ControlWire.forbidden))
    }

    func testAnswersAreReadAndHeartbeatsSkipped() {
        let answerBody: [UInt8] = [0, 0, 0, 1] + ControlWire.pbMessage(4, ControlWire.pbVarint(2, 1))
        let stream = ControlWire.heartbeatFrame(42) + ControlWire.header(ControlWire.stereoGet, answerBody.count) + answerBody
        let got = ControlWire.Framer().feed(Array(stream))
        XCTAssertEqual(got.count, 1)
        XCTAssertEqual(got[0].type, ControlWire.stereoGet)
        XCTAssertEqual(got[0].result, 0)
        XCTAssertEqual(got[0].flag, 1)
    }

    func testAFloatAnswerAndAText() {
        let body: [UInt8] = [0, 0, 0, 2] + ControlWire.pbMessage(4, ControlWire.pbFloat(2, 1.2) + ControlWire.pbFloat(3, 0.85))
        let a = ControlWire.Framer().feed(ControlWire.header(ControlWire.sizeRange, body.count) + body)
        XCTAssertEqual(a.first?.value ?? 0, 1.2, accuracy: 1e-6)
        XCTAssertEqual(a.first?.value2 ?? 0, 0.85, accuracy: 1e-6)
    }
}

final class HeadBiasStoreTests: XCTestCase {
    private let suite = "PocketXRCoreTests.headBias"
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }

    override func setUp() {
        super.setUp()
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testABiasIsKeptPerModelAndAxes() {
        let key = HeadBiasStore.key(for: "35CA:1301", axes: .viturePro2)
        let bias = SIMD3<Double>(0.01, -0.02, 0.03)
        HeadBiasStore.save(bias, key: key, defaults: defaults)
        let read = HeadBiasStore.load(key: key, defaults: defaults)
        XCTAssertEqual(read?.x ?? 0, bias.x, accuracy: 1e-9)
        XCTAssertEqual(read?.y ?? 0, bias.y, accuracy: 1e-9)
        XCTAssertEqual(read?.z ?? 0, bias.z, accuracy: 1e-9)
        XCTAssertNil(HeadBiasStore.load(key: HeadBiasStore.key(for: "35CA:1301", axes: .aura), defaults: defaults))
        HeadBiasStore.clear(key: key, defaults: defaults)
        XCTAssertNil(HeadBiasStore.load(key: key, defaults: defaults))
    }

    func testForgettingAModelClearsEverySensorLayoutItKept() {
        let auto = HeadBiasStore.key(for: "35CA:1301", axes: .viturePro2)
        let custom = HeadBiasStore.key(for: "35CA:1301", axes: .one)
        let other = HeadBiasStore.key(for: "3318:0439", axes: .aura)
        HeadBiasStore.save(SIMD3(0.01, 0, 0), key: auto, defaults: defaults)
        HeadBiasStore.save(SIMD3(0, 0.02, 0), key: custom, defaults: defaults)
        HeadBiasStore.save(SIMD3(0, 0, 0.03), key: other, defaults: defaults)
        XCTAssertEqual(HeadBiasStore.load(key: auto, defaults: defaults)?.x ?? 0, 0.01, accuracy: 1e-9)
        XCTAssertEqual(HeadBiasStore.load(key: custom, defaults: defaults)?.y ?? 0, 0.02, accuracy: 1e-9,
                       "each axes map keeps its own bias")
        HeadBiasStore.clear(model: "35CA:1301", defaults: defaults)
        XCTAssertNil(HeadBiasStore.load(key: auto, defaults: defaults))
        XCTAssertNil(HeadBiasStore.load(key: custom, defaults: defaults))
        XCTAssertNotNil(HeadBiasStore.load(key: other, defaults: defaults), "another model keeps its bias")
    }

    func testAnUnusableValueIsNotRead() {
        let key = HeadBiasStore.key(for: "3318:0439", axes: .aura)
        defaults.set([0.5, 0, 0], forKey: "head_gyro_bias_v1." + key)
        XCTAssertNil(HeadBiasStore.load(key: key, defaults: defaults), "a bias over the limit is refused")
        defaults.set([.nan, 0, 0], forKey: "head_gyro_bias_v1." + key)
        XCTAssertNil(HeadBiasStore.load(key: key, defaults: defaults), "a value that is not a number is refused")
    }
}

final class SpaceLayoutTests: XCTestCase {
    func testTheMiddleScreenIsAheadAndTheOthersBesideIt() {
        let row = SpaceLayout.row(aspects: [16.0 / 9, 16.0 / 9, 16.0 / 9], widthDeg: 40, distance: 1.4)
        XCTAssertEqual(row.map(\.yawDeg), [42, 0, -42])
        XCTAssertEqual(SpaceLayout.middleYawDeg(row), 0)
        let two = SpaceLayout.row(aspects: [16.0 / 9, 16.0 / 9], widthDeg: 40, distance: 1.4)
        XCTAssertEqual(two.map(\.yawDeg), [21, -21])
    }

    func testAPanelStraightAheadLandsInTheMiddleOfTheView() {
        let p = PanelPlacement(yawDeg: 0, widthDeg: 40, aspect: 16.0 / 9, distance: 1.4)
        let mvp = SpaceMath.perspective(fovYDeg: 38, aspect: 16.0 / 9) * SpaceMath.view(head: .identity, eyeX: 0) * p.modelMatrix
        let c = mvp * SIMD4<Float>(0, 0, 0, 1)
        XCTAssertEqual(c.x / c.w, 0, accuracy: 1e-5)
        XCTAssertEqual(c.y / c.w, 0, accuracy: 1e-5)
        XCTAssertTrue(c.z / c.w > 0 && c.z / c.w < 1, "inside Metal's depth range")
        // Its right edge is 20 degrees right: tan(20) / tan(fovX / 2) of the way across.
        let r = mvp * SIMD4<Float>(0.5, 0, 0, 1)
        let fovX = 2 * atan(tan(19 * Double.pi / 180) * 16 / 9)
        XCTAssertEqual(Double(r.x / r.w), tan(20 * .pi / 180) / tan(fovX / 2), accuracy: 1e-3)
    }

    func testTurningTheHeadLeftMovesTheScreenRightInTheView() {
        let p = PanelPlacement(yawDeg: 0, widthDeg: 40, aspect: 16.0 / 9, distance: 1.4)
        let head = Quat.aboutY(10 * .pi / 180) // looking 10 degrees left
        let mvp = SpaceMath.perspective(fovYDeg: 38, aspect: 16.0 / 9) * SpaceMath.view(head: head, eyeX: 0) * p.modelMatrix
        let c = mvp * SIMD4<Float>(0, 0, 0, 1)
        XCTAssertGreaterThan(c.x / c.w, 0.1)
    }
}
