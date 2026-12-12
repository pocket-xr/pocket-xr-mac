import Foundation

/// What macOS's Night Shift says about itself, read through CoreBrightness's private `CBBlueLightClient`.
///
/// Pocket XR only reads this: the schedule and the warmth stay in System Settings, Displays, Night Shift. The status
/// is a C struct of 40 bytes; [NightShiftStatusLayout] reads it from a raw buffer because Swift's layout of the same
/// fields has no trailing padding (33 bytes instead of 40).
public struct NightShiftStatus: Equatable, Sendable {
    /// Night Shift is on now, whether from its schedule or from "Turn on until tomorrow".
    public var active: Bool
    /// The manual switch is on. A scheduled Night Shift can be active with this false, so it is logged and not used
    /// to decide whether the glasses warm.
    public var enabled: Bool
    public var sunSchedulePermitted: Bool
    /// 0 no schedule, 1 sunset to sunrise, 2 a custom from and to time.
    public var mode: Int
    /// The custom schedule's start and end, minutes from midnight.
    public var fromMinutes: Int
    public var toMinutes: Int
    /// macOS says Night Shift is available on this Mac.
    public var available: Bool

    public init(active: Bool, enabled: Bool, sunSchedulePermitted: Bool, mode: Int, fromMinutes: Int,
                toMinutes: Int, available: Bool) {
        self.active = active
        self.enabled = enabled
        self.sunSchedulePermitted = sunSchedulePermitted
        self.mode = mode
        self.fromMinutes = fromMinutes
        self.toMinutes = toMinutes
        self.available = available
    }

    /// The schedule in plain, unlocalised words for logs and `--night-shift-test`.
    public var scheduleDescription: String {
        switch mode {
        case 1:
            return "sunset to sunrise"
        case 2:
            return String(format: "%02d:%02d-%02d:%02d", fromMinutes / 60, fromMinutes % 60,
                          toMinutes / 60, toMinutes % 60)
        default:
            return "manual"
        }
    }
}

/// The layout of `CBBlueLightClient`'s status blob, as measured on macOS 27.2.1:
///
/// ```
/// 0  BOOL active       1  BOOL enabled      2  BOOL sunSchedulePermitted   3 padding
/// 4  int  mode          8  int  from hour   12  int  from minute
/// 16 int  to hour      20  int  to minute
/// 24 unsigned long long disableFlags
/// 32 BOOL available     33..39 padding
/// ```
///
/// The buffer handed to `getBlueLightStatus:` must be at least 40 bytes; Pocket XR uses 64 so a future macOS that
/// grows the struct cannot overflow it. Reading by offsets, not by a Swift struct, avoids the missing trailing
/// padding.
public enum NightShiftStatusLayout {
    public static let byteCount = 40

    /// The bytes read on macOS 27.2.1 at 17:13 on 12 December 2026: active, solar, 22:00-07:00, available.
    public static let sample: [UInt8] = [
        0x01, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x00, 0x16, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x07, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    ]

    /// Nil when the blob is too short. A blob saying `available` is false still decodes: the caller needs to know
    /// that Night Shift is not available on this Mac. The schedule times are clamped to a day so a bad field cannot
    /// say 25:00.
    public static func decode(_ bytes: [UInt8]) -> NightShiftStatus? {
        guard bytes.count >= byteCount else { return nil }
        func u8(_ offset: Int) -> UInt8 { bytes[offset] }
        func i32(_ offset: Int) -> Int {
            let raw = UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8
                | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
            return Int(Int32(bitPattern: raw))
        }
        // A layout that changed under us should leave the glasses neutral, not read garbage as a schedule.
        let mode = i32(4)
        guard (0...2).contains(mode) else { return nil }
        let fromHour = i32(8), fromMinute = i32(12), toHour = i32(16), toMinute = i32(20)
        // The custom schedule is the only mode whose times mean anything; in the other modes the fields can be stale.
        if mode == 2 {
            guard (0...24).contains(fromHour), (0...59).contains(fromMinute),
                  (0...24).contains(toHour), (0...59).contains(toMinute) else { return nil }
        }
        let from = max(0, min(24 * 60 - 1, fromHour * 60 + fromMinute))
        let to = max(0, min(24 * 60 - 1, toHour * 60 + toMinute))
        return NightShiftStatus(
            active: u8(0) != 0,
            enabled: u8(1) != 0,
            sunSchedulePermitted: u8(2) != 0,
            mode: mode,
            fromMinutes: from,
            toMinutes: to,
            available: u8(32) != 0
        )
    }
}

/// The warm tint the glasses draw when Night Shift is on, as per-channel gains on the picture's gamma-encoded
/// colours. This is the same shape as a gamma table (a multiplier per channel), which is how Night Shift, f.lux and
/// Lunar's software dimming shift a display's white point.
public enum NightShiftTint {
    public static let neutral = SIMD3<Float>(1, 1, 1)
    /// The white point the gains are relative to: the coolest a display's white is taken to be.
    public static let neutralCCT = 6500.0
    /// The cool end of macOS's Night Shift warmth (its slider at 0) and the warm end.
    public static let coolCCT = 6000.0
    public static let warmCCT = 2700.0

    /// Gains at [cctKelvin], clamped to 2700...6500 K. A non-finite value is neutral.
    public static func gains(cctKelvin: Double) -> SIMD3<Float> {
        guard cctKelvin.isFinite else { return neutral }
        let cct = min(max(cctKelvin, warmCCT), neutralCCT)
        let target = whitePoint(cct)
        let base = whitePoint(neutralCCT)
        guard base.x > 0, base.y > 0, base.z > 0 else { return neutral }
        let r = min(max(target.x / base.x, 0), 1)
        let g = min(max(target.y / base.y, 0), 1)
        let b = min(max(target.z / base.z, 0), 1)
        return SIMD3(Float(r), Float(g), Float(b))
    }

    /// The piecewise curve macOS uses between its warmth slider (0...1) and its colour temperature, with 4100 K at
    /// the halfway point. Used only when `getCCT:` cannot be read and the strength can.
    public static func cct(forStrength strength: Double, warningStrength: Double = 0.5,
                           warningCCT: Double = 4100, warmCCT: Double = NightShiftTint.warmCCT,
                           coolCCT: Double = NightShiftTint.coolCCT) -> Double {
        guard strength.isFinite, warningStrength.isFinite, warningCCT.isFinite, warmCCT.isFinite, coolCCT.isFinite
        else { return coolCCT }
        let s = min(max(strength, 0), 1)
        let ws = min(max(warningStrength, 0.0001), 0.9999)
        if s <= ws {
            return coolCCT + (warningCCT - coolCCT) * (s / ws)
        }
        return warningCCT + (warmCCT - warningCCT) * ((s - ws) / (1 - ws))
    }

    /// A black-body white point in sRGB's gamma-encoded values, 0 to 1 (Tanner Helland's approximation). The result
    /// is a ratio away from 6500 K, so 6500 K is exactly neutral.
    private static func whitePoint(_ kelvin: Double) -> SIMD3<Double> {
        let t = min(max(kelvin, 1000), 40000)
        let r: Double
        let g: Double
        let b: Double
        if t <= 6500 {
            r = 255
            g = 99.4708025861 * log(t / 100) - 161.1195681661
            b = t <= 1900 ? 0 : 138.5177312231 * log((t - 1000) / 100) - 305.0447927307
        } else {
            r = 329.698727446 * pow((t - 6000) / 100, -0.1332047592)
            g = 288.1221695283 * pow((t - 6000) / 100, -0.0755148492)
            b = 255
        }
        func unit(_ value: Double) -> Double { min(max(value / 255, 0), 1) }
        return SIMD3(unit(r), unit(g), unit(b))
    }
}
