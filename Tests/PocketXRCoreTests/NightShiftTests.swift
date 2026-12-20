import XCTest
@testable import PocketXRCore

final class NightShiftTests: XCTestCase {
    func testTheStatusBlobIsReadByItsMeasuredOffsets() throws {
        let status = try XCTUnwrap(NightShiftStatusLayout.decode(NightShiftStatusLayout.sample))
        XCTAssertTrue(status.active)
        XCTAssertFalse(status.enabled)
        XCTAssertTrue(status.sunSchedulePermitted)
        XCTAssertEqual(status.mode, 1)
        XCTAssertEqual(status.fromMinutes, 22 * 60)
        XCTAssertEqual(status.toMinutes, 7 * 60)
        XCTAssertTrue(status.available)
        XCTAssertEqual(status.scheduleDescription, "sunset to sunrise")
        XCTAssertNil(NightShiftStatusLayout.decode(Array(NightShiftStatusLayout.sample.prefix(39))))
    }

    func testAnUnavailableStatusStillDecodes() throws {
        var bytes = NightShiftStatusLayout.sample
        bytes[32] = 0
        let status = try XCTUnwrap(NightShiftStatusLayout.decode(bytes))
        XCTAssertFalse(status.available)

        var oddMode = NightShiftStatusLayout.sample
        oddMode[4] = 3
        XCTAssertNil(NightShiftStatusLayout.decode(oddMode))
    }

    func testTheTintIsNeutralAt6500AndWarmAt2700() {
        let neutral = NightShiftTint.gains(cctKelvin: 6500)
        XCTAssertEqual(neutral.x, 1, accuracy: 1e-4)
        XCTAssertEqual(neutral.y, 1, accuracy: 1e-4)
        XCTAssertEqual(neutral.z, 1, accuracy: 1e-4)

        let warm = NightShiftTint.gains(cctKelvin: 2700)
        XCTAssertEqual(warm.x, 1, accuracy: 0.01)
        XCTAssertEqual(warm.y, 0.656, accuracy: 0.01)
        XCTAssertEqual(warm.z, 0.350, accuracy: 0.01)

        let middle = NightShiftTint.gains(cctKelvin: 4100)
        XCTAssertGreaterThan(middle.y, warm.y)
        XCTAssertLessThan(middle.y, neutral.y)
        XCTAssertGreaterThan(middle.z, warm.z)
        XCTAssertLessThan(middle.z, neutral.z)
    }

    func testTheTintIsMonotoneAndClamped() {
        var last = NightShiftTint.gains(cctKelvin: 6500)
        for cct in stride(from: 6400.0, through: 2700.0, by: -100.0) {
            let gains = NightShiftTint.gains(cctKelvin: cct)
            XCTAssertLessThanOrEqual(gains.x, last.x + 1e-5)
            XCTAssertLessThanOrEqual(gains.y, last.y + 1e-5)
            XCTAssertLessThanOrEqual(gains.z, last.z + 1e-5)
            last = gains
        }
        XCTAssertEqual(NightShiftTint.gains(cctKelvin: .nan), NightShiftTint.neutral)
        XCTAssertEqual(NightShiftTint.gains(cctKelvin: 1000), NightShiftTint.gains(cctKelvin: 2700))
    }

    func testTheStrengthCurveMatchesMacOS() {
        XCTAssertEqual(NightShiftTint.cct(forStrength: 0), 6000, accuracy: 1e-9)
        XCTAssertEqual(NightShiftTint.cct(forStrength: 0.5), 4100, accuracy: 1e-9)
        XCTAssertEqual(NightShiftTint.cct(forStrength: 1), 2700, accuracy: 1e-9)
        XCTAssertEqual(NightShiftTint.cct(forStrength: 0.25), 5050, accuracy: 1e-9)
    }

    func testTheSettingLoadsFromAnOlderFileAndRoundTrips() throws {
        let old = Data(#"{"screens":2}"#.utf8)
        let loaded = try JSONDecoder().decode(SpaceSettings.self, from: old)
        XCTAssertFalse(loaded.followNightShift)

        var settings = SpaceSettings()
        settings.followNightShift = true
        let data = try JSONEncoder().encode(settings)
        XCTAssertTrue(try JSONDecoder().decode(SpaceSettings.self, from: data).followNightShift)
    }
}
