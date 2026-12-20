import Darwin
import Foundation
import ObjectiveC
import PocketXRCore

/// Reads the Mac's Night Shift state from CoreBrightness's private `CBBlueLightClient`.
///
/// Read-only: Pocket XR never calls `setEnabled:`, `setStrength:`, `setMode:` or `setSchedule:`. The schedule and
/// the warmth are set in System Settings, Displays, Night Shift; Pocket XR only draws the same colour temperature on
/// the screens in the glasses. The framework is loaded with `dlopen` and the selectors are looked up at runtime, so a
/// macOS that stops offering them only makes this feature unavailable, not the app.
@MainActor
final class NightShiftReader {
    struct Reading {
        var available = false
        var active = false
        var cctKelvin = 0.0
        var strength = 0.0
        var status: NightShiftStatus?
        var reason: String?
    }

    private struct StatusMethod {
        let fn: @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer) -> ObjCBool
        let sel: Selector
    }

    private struct FloatMethod {
        let fn: @convention(c) (AnyObject, Selector, UnsafeMutablePointer<Float>) -> ObjCBool
        let sel: Selector
    }

    private var client: NSObject?
    private var statusMethod: StatusMethod?
    private var cctMethod: FloatMethod?
    private var strengthMethod: FloatMethod?
    private var warningCCTMethod: FloatMethod?
    private var warningStrengthMethod: FloatMethod?
    private var loadReason: String?

    init() {
        load()
    }

    /// One read of macOS's state. The calls are read-only and cheap; the controller polls them every two seconds
    /// only while Night Shift in the glasses is on.
    func read() -> Reading {
        guard let client, let method = statusMethod else {
            return Reading(available: false, reason: loadReason ?? "Night Shift is not readable on this Mac")
        }
        var bytes = [UInt8](repeating: 0, count: 64)
        let ok = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            return method.fn(client, method.sel, base).boolValue
        }
        guard ok, let status = NightShiftStatusLayout.decode(bytes) else {
            return Reading(available: false, reason: "The Night Shift status could not be read")
        }

        var reading = Reading(available: status.available, active: status.active, status: status)
        if status.available {
            reading.strength = Double(readFloat(strengthMethod) ?? 0)
            if let cct = readCCT() {
                reading.cctKelvin = Double(cct)
            } else if reading.active, let cct = fallbackCCT(status: status, strength: reading.strength) {
                reading.cctKelvin = cct
            }
        } else {
            reading.reason = "Night Shift is not available on this Mac"
        }
        return reading
    }

    /// A line for the log; English, as logs are.
    func logLine(for reading: Reading) -> String {
        guard let status = reading.status else {
            return "not available (\(reading.reason ?? "unknown"))"
        }
        if !reading.available {
            return "not available (\(reading.reason ?? "unknown"))"
        }
        if !reading.active {
            return "off, \(status.scheduleDescription)"
        }
        let cct = reading.cctKelvin > 0
            ? "\(Int((reading.cctKelvin / 100).rounded()) * 100) K"
            : "warmth not readable"
        return "on, \(cct), \(status.scheduleDescription)"
    }

    /// Everything `--night-shift-test` prints: what macOS says and the gains Pocket XR would draw.
    func report() -> String {
        let reading = read()
        guard let status = reading.status else {
            return "Night Shift: unavailable (\(reading.reason ?? "unknown"))\nGlasses tint: neutral"
        }
        var lines = [
            "Night Shift: available \(reading.available ? "yes" : "no"), active \(reading.active ? "yes" : "no"), "
                + "enabled \(status.enabled ? "yes" : "no"), mode \(status.scheduleDescription)",
            "CCT: \(Int(reading.cctKelvin.rounded())) K, strength \(String(format: "%.2f", reading.strength))",
        ]
        if reading.available, reading.active, reading.cctKelvin > 0 {
            let gains = NightShiftTint.gains(cctKelvin: reading.cctKelvin)
            lines.append(String(format: "Glasses tint: R %.3f G %.3f B %.3f", gains.x, gains.y, gains.z))
        } else {
            lines.append("Glasses tint: neutral")
        }
        return lines.joined(separator: "\n")
    }

    private func load() {
        let path = "/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness"
        guard dlopen(path, RTLD_LAZY) != nil else {
            loadReason = "CoreBrightness could not be loaded"
            return
        }
        guard let cls = NSClassFromString("CBBlueLightClient") as? NSObject.Type else {
            loadReason = "CBBlueLightClient is not there"
            return
        }
        let client = cls.init()
        guard client.responds(to: NSSelectorFromString("getBlueLightStatus:")) else {
            loadReason = "CBBlueLightClient has no getBlueLightStatus:"
            return
        }
        self.client = client
        statusMethod = statusMethodFor(cls)
        cctMethod = floatMethod(cls, "getCCT:")
        strengthMethod = floatMethod(cls, "getStrength:")
        warningCCTMethod = floatMethod(cls, "getWarningCCT:")
        warningStrengthMethod = floatMethod(cls, "getWarningStrength:")
        if statusMethod == nil {
            loadReason = "CBBlueLightClient has no getBlueLightStatus:"
        }
    }

    private func statusMethodFor(_ cls: AnyClass) -> StatusMethod? {
        let sel = NSSelectorFromString("getBlueLightStatus:")
        guard let method = class_getInstanceMethod(cls, sel) else { return nil }
        let fn = unsafeBitCast(method_getImplementation(method),
                               to: (@convention(c) (AnyObject, Selector, UnsafeMutableRawPointer) -> ObjCBool).self)
        return StatusMethod(fn: fn, sel: sel)
    }

    private func floatMethod(_ cls: AnyClass, _ name: String) -> FloatMethod? {
        let sel = NSSelectorFromString(name)
        guard let method = class_getInstanceMethod(cls, sel) else { return nil }
        let fn = unsafeBitCast(method_getImplementation(method),
                               to: (@convention(c) (AnyObject, Selector, UnsafeMutablePointer<Float>) -> ObjCBool).self)
        return FloatMethod(fn: fn, sel: sel)
    }

    private func readFloat(_ method: FloatMethod?) -> Float? {
        guard let client, let method else { return nil }
        var value: Float = 0
        guard method.fn(client, method.sel, &value).boolValue, value.isFinite else { return nil }
        return value
    }

    private func readCCT() -> Float? {
        guard let cct = readFloat(cctMethod), cct > 0 else { return nil }
        return cct
    }

    /// When `getCCT:` is missing, the strength and macOS's own warning point give the same piecewise curve.
    private func fallbackCCT(status: NightShiftStatus, strength: Double) -> Double? {
        guard status.mode == 1 || status.mode == 2, strength > 0 else { return nil }
        let warningStrength = Double(readFloat(warningStrengthMethod) ?? 0.5)
        let warningCCT = Double(readFloat(warningCCTMethod) ?? 4100)
        return NightShiftTint.cct(forStrength: strength, warningStrength: warningStrength,
                                  warningCCT: warningCCT, warmCCT: NightShiftTint.warmCCT,
                                  coolCCT: NightShiftTint.coolCCT)
    }
}
