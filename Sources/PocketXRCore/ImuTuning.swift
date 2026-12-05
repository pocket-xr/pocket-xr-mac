import Foundation

/// How the glasses' sensor axes map onto the head frame the app draws with: x right, y up, z back.
///
/// Each app axis reads one sensor axis with a sign. A map is always a signed permutation: the three app axes read
/// three different sensor axes. The automatic map comes from the glasses model (`Glasses.axes`); a custom map is kept
/// per model beside its sensitivity (`ImuTuning`).
public struct ImuAxisMap: Codable, Equatable, Sendable {
    /// An axis of the head frame: x right, y up, z back.
    public enum AppAxis: String, Codable, CaseIterable, Sendable {
        case x, y, z

        public var title: String {
            switch self {
            case .x: return "Right axis"
            case .y: return "Up axis"
            case .z: return "Back axis"
            }
        }
    }

    /// An axis as the glasses' motion sensor reports it.
    public enum SensorAxis: String, Codable, CaseIterable, Sendable {
        case x, y, z

        public var label: String { rawValue.uppercased() }
    }

    /// One app axis reads this sensor axis, negated when [inverted].
    public struct Source: Codable, Hashable, Sendable {
        public var axis: SensorAxis
        public var inverted: Bool

        public init(_ axis: SensorAxis, inverted: Bool = false) {
            self.axis = axis
            self.inverted = inverted
        }

        /// "x", "-y": the compact form saved in the settings file.
        public var text: String { (inverted ? "-" : "") + axis.rawValue }

        /// "X", "-Y": the short label the segmented control shows.
        public var label: String { (inverted ? "-" : "") + axis.label }

        /// The six choices one row offers.
        public static let all: [Source] = SensorAxis.allCases.flatMap { axis in
            [Source(axis), Source(axis, inverted: true)]
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            let text = try c.decode(String.self)
            let inverted = text.hasPrefix("-")
            let name = inverted ? String(text.dropFirst()) : text
            guard let axis = SensorAxis(rawValue: name.lowercased()) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "not a sensor axis: \(text)")
            }
            self.init(axis, inverted: inverted)
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            try c.encode(text)
        }

        func value(in v: SIMD3<Double>) -> Double {
            let raw: Double
            switch axis {
            case .x: raw = v.x
            case .y: raw = v.y
            case .z: raw = v.z
            }
            return inverted ? -raw : raw
        }
    }

    public var x: Source
    public var y: Source
    public var z: Source

    public init(x: Source, y: Source, z: Source) {
        self.x = x
        self.y = y
        self.z = z
    }

    public init() { self = .aura }

    public subscript(_ app: AppAxis) -> Source {
        get {
            switch app {
            case .x: return x
            case .y: return y
            case .z: return z
            }
        }
        set {
            switch app {
            case .x: x = newValue
            case .y: y = newValue
            case .z: z = newValue
            }
        }
    }

    /// The head axes the fusion takes: x right, y up, z back.
    public func apply(_ v: SIMD3<Double>) -> SIMD3<Double> {
        SIMD3(x.value(in: v), y.value(in: v), z.value(in: v))
    }

    /// Whether the three app axes read three different sensor axes.
    public var isPermutation: Bool {
        Set([x.axis, y.axis, z.axis]).count == SensorAxis.allCases.count
    }

    /// Sets [source] for [app]. A sensor axis another app axis uses is swapped with it, so the map stays a permutation.
    public mutating func set(_ source: Source, for app: AppAxis) {
        if let other = AppAxis.allCases.first(where: { $0 != app && self[$0].axis == source.axis }) {
            let old = self[app]
            self[app] = source
            self[other] = Source(old.axis, inverted: old.inverted)
        } else {
            self[app] = source
        }
    }

    /// "x right, y up, z back" for the layouts the app knows, the exact sources otherwise.
    public var label: String {
        if self == .aura { return "x right, y up, z back" }
        if self == .one { return "x right, y down, z front" }
        if self == .viturePro2 { return "x left, y back, z up" }
        return "\(x.text) to right, \(y.text) to up, \(z.text) to back"
    }

    /// The exact sources, for the log and the glasses report.
    public var detail: String { "right <- \(x.text), up <- \(y.text), back <- \(z.text)" }

    /// The Aura's sensor already reads x right, y up, z back.
    public static let aura = ImuAxisMap(x: Source(.x), y: Source(.y), z: Source(.z))
    /// The One family's and the VITURE Beast's sensor reads x right, y down, z front.
    public static let one = ImuAxisMap(x: Source(.x), y: Source(.y, inverted: true), z: Source(.z, inverted: true))
    /// The VITURE Pro 2's sensor reads x left, y back, z up: head x reads -sensor x, head y reads sensor z, and head z
    /// reads sensor y. Confirmed on the Pro 2 by the person testing it.
    public static let viturePro2 = ImuAxisMap(x: Source(.x, inverted: true), y: Source(.z), z: Source(.y))
}

/// How the IMU is mounted against the display: the roll and pitch its gravity reads while the display is level.
///
/// The mount is applied after the fusion, so the gyro and accelerometer keep being integrated in the sensor's own
/// axes and the display orientation is corrected at the end. This is what fixes a mounting tilt that turns a yaw into
/// a roll or leaves the view tilted although the glasses sit level.
public enum ImuMount {
    /// The IMU's up while the display is level, for [rollDeg] and [pitchDeg].
    public static func up(rollDeg: Double, pitchDeg: Double) -> SIMD3<Double> {
        let r = rollDeg * Double.pi / 180
        let p = pitchDeg * Double.pi / 180
        let v = SIMD3<Double>(tan(r), 1, tan(p))
        let n = (v * v).sum().squareRoot()
        return n > 0 ? v / n : SIMD3<Double>(0, 1, 0)
    }

    /// Display axes to IMU axes: the shortest rotation taking the display's up onto the IMU's up.
    public static func quaternion(rollDeg: Double, pitchDeg: Double) -> Quat {
        let target = up(rollDeg: rollDeg, pitchDeg: pitchDeg)
        let source = SIMD3<Double>(0, 1, 0)
        let axis = SIMD3<Double>(
            source.y * target.z - source.z * target.y,
            source.z * target.x - source.x * target.z,
            source.x * target.y - source.y * target.x
        )
        let s = (axis * axis).sum().squareRoot()
        let c = source.x * target.x + source.y * target.y + source.z * target.z
        if s < 1e-9 { return c > 0 ? .identity : Quat(0, 1, 0, 0) }
        let angle = atan2(s, c)
        let k = sin(angle / 2) / s
        return Quat(cos(angle / 2), axis.x * k, axis.y * k, axis.z * k).normalized
    }

    /// The mount's roll and pitch (degrees) from the IMU's up, as [ImuMount.up] builds it.
    public static func angles(up: SIMD3<Double>) -> (rollDeg: Double, pitchDeg: Double)? {
        guard up.y > 1e-6 else { return nil }
        return (atan2(up.x, up.y) * 180 / Double.pi, atan2(up.z, up.y) * 180 / Double.pi)
    }
}

/// The motion sensor tuning kept for one glasses model: a custom axis map and the gyro sensitivity.
///
/// Sensitivity scales the gyro's rate after its bias is taken out, so a still head still reads still and the learnt
/// bias is not changed by moving a slider. The accelerometer is only mapped, never scaled: gravity keeps its size and
/// keeps pitch and roll level.
public struct ImuTuning: Codable, Equatable, Sendable {
    /// nil: the model's own map (`Glasses.axes`).
    public var axes: ImuAxisMap?
    /// Head turn sensitivity, percent: 100 keeps the glasses' own motion.
    public var sensitivity: Double
    /// Per app axis, percent, multiplied by [sensitivity].
    public var xSensitivity: Double
    public var ySensitivity: Double
    public var zSensitivity: Double
    /// The IMU's mounting roll and pitch against the display, degrees: what its gravity reads while the display is
    /// level. 0 is level with the display.
    public var mountRollDeg: Double
    public var mountPitchDeg: Double

    public static let sensitivityRange = 25.0...300.0
    public static let mountRollRange = -20.0...20.0
    public static let mountPitchRange = -50.0...50.0

    public init(axes: ImuAxisMap? = nil, sensitivity: Double = 100, xSensitivity: Double = 100,
                ySensitivity: Double = 100, zSensitivity: Double = 100,
                mountRollDeg: Double = 0, mountPitchDeg: Double = 0) {
        self.axes = axes
        self.sensitivity = sensitivity
        self.xSensitivity = xSensitivity
        self.ySensitivity = ySensitivity
        self.zSensitivity = zSensitivity
        self.mountRollDeg = mountRollDeg
        self.mountPitchDeg = mountPitchDeg
    }

    /// The gain the fusion applies to each head axis: the general sensitivity times the axis's own.
    public var gains: SIMD3<Double> {
        let base = sensitivity / 100
        return SIMD3(base * xSensitivity / 100, base * ySensitivity / 100, base * zSensitivity / 100)
    }

    /// The mounting rotation the fusion applies after integration.
    public var mount: Quat { ImuMount.quaternion(rollDeg: mountRollDeg, pitchDeg: mountPitchDeg) }

    public static func clampPercent(_ value: Double) -> Double {
        guard value.isFinite else { return 100 }
        return min(max(value, sensitivityRange.lowerBound), sensitivityRange.upperBound)
    }

    public static func clampMount(_ value: Double, in range: ClosedRange<Double>) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    public var clamped: ImuTuning {
        var t = self
        t.sensitivity = Self.clampPercent(t.sensitivity)
        t.xSensitivity = Self.clampPercent(t.xSensitivity)
        t.ySensitivity = Self.clampPercent(t.ySensitivity)
        t.zSensitivity = Self.clampPercent(t.zSensitivity)
        t.mountRollDeg = Self.clampMount(t.mountRollDeg, in: Self.mountRollRange)
        t.mountPitchDeg = Self.clampMount(t.mountPitchDeg, in: Self.mountPitchRange)
        if t.axes?.isPermutation != true { t.axes = nil }
        return t
    }

    /// "100%" or "150% (x 50%, y 100%, z 200%)".
    public var text: String {
        func percent(_ v: Double) -> String { "\(Int(v.rounded()))%" }
        if xSensitivity == 100 && ySensitivity == 100 && zSensitivity == 100 { return percent(sensitivity) }
        return "\(percent(sensitivity)) (x \(percent(xSensitivity)), y \(percent(ySensitivity)), z \(percent(zSensitivity)))"
    }

    /// One line for the log and the glasses report.
    public var logLine: String {
        let mount: String
        if mountRollDeg == 0 && mountPitchDeg == 0 {
            mount = ""
        } else {
            mount = String(format: ", mount roll %+.1f, pitch %+.1f deg", mountRollDeg, mountPitchDeg)
        }
        return "\(axes.map { "custom (\($0.detail))" } ?? "automatic"), sensitivity \(text)\(mount)"
    }

    private enum CodingKeys: String, CodingKey {
        case axes, sensitivity, xSensitivity, ySensitivity, zSensitivity, mountRollDeg, mountPitchDeg
    }

    // A missing field takes its default, so an older or hand-edited entry still reads.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        axes = try c.decodeIfPresent(ImuAxisMap.self, forKey: .axes)
        sensitivity = try c.decodeIfPresent(Double.self, forKey: .sensitivity) ?? 100
        xSensitivity = try c.decodeIfPresent(Double.self, forKey: .xSensitivity) ?? 100
        ySensitivity = try c.decodeIfPresent(Double.self, forKey: .ySensitivity) ?? 100
        zSensitivity = try c.decodeIfPresent(Double.self, forKey: .zSensitivity) ?? 100
        mountRollDeg = try c.decodeIfPresent(Double.self, forKey: .mountRollDeg) ?? 0
        mountPitchDeg = try c.decodeIfPresent(Double.self, forKey: .mountPitchDeg) ?? 0
    }
}
