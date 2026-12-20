import Foundation

/// How the glasses' sensor axes map onto the head frame the app draws with: x right, y up, z back.
///
/// Each app axis reads one sensor axis with a sign. A map is a signed permutation: the three app axes read three
/// different sensor axes. It must also be a real rotation, not a mirror, so the gyro and gravity agree.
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

        /// The next app axis in the cycle used to keep a sign change a rotation.
        var next: AppAxis {
            switch self {
            case .x: return .y
            case .y: return .z
            case .z: return .x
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

        /// "X", "-Y": the short label a segmented control shows.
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

    /// Whether the map is a real rotation, not a mirror: a signed permutation with a positive determinant. A single
    /// sign flip would make the gyro and gravity disagree, so the UI flips a second sign with it.
    public var isRotation: Bool {
        guard isPermutation else { return false }
        let order = [x.axis, y.axis, z.axis].compactMap { SensorAxis.allCases.firstIndex(of: $0) }
        var inversions = 0
        for i in order.indices {
            for j in order.indices where j > i && order[i] > order[j] { inversions += 1 }
        }
        let permutationEven = inversions % 2 == 0
        let signsPositive = [x.inverted, y.inverted, z.inverted].filter { $0 }.count % 2 == 0
        return permutationEven == signsPositive
    }

    /// The same signed permutation with a rotation's sign: x is flipped when the map is a mirror. A map that is not a
    /// permutation is returned unchanged.
    public var rotationNormalized: ImuAxisMap {
        guard isPermutation, !isRotation else { return self }
        var map = self
        map.x = Source(x.axis, inverted: !x.inverted)
        return map
    }

    /// Sets [source] for [app]. A sensor axis another app axis uses is swapped with it, so the map stays a permutation.
    /// If the choice would make the map a mirror, the next app axis's sign is flipped too, so the chosen sign is kept
    /// and the map stays a real rotation.
    public mutating func set(_ source: Source, for app: AppAxis) {
        if let other = AppAxis.allCases.first(where: { $0 != app && self[$0].axis == source.axis }) {
            let old = self[app]
            self[app] = source
            self[other] = Source(old.axis, inverted: old.inverted)
        } else {
            self[app] = source
        }
        if isPermutation && !isRotation {
            let next = app.next
            self[next] = Source(self[next].axis, inverted: !self[next].inverted)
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

    /// The three sources in one compact word, for the keys that keep a learnt bias per sensor layout ("x|z|-y").
    public var key: String { "\(x.text)|\(y.text)|\(z.text)" }

    /// The Aura's sensor already reads x right, y up, z back.
    public static let aura = ImuAxisMap(x: Source(.x), y: Source(.y), z: Source(.z))
    /// The One family's and the VITURE Beast's sensor reads x right, y down, z front.
    public static let one = ImuAxisMap(x: Source(.x), y: Source(.y, inverted: true), z: Source(.z, inverted: true))
    /// The VITURE Pro 2's sensor reads x left, y back, z up: head x reads -sensor x, head y reads sensor z, and head z
    /// reads sensor y. Confirmed on the Pro 2 by the person testing it.
    public static let viturePro2 = ImuAxisMap(x: Source(.x, inverted: true), y: Source(.z), z: Source(.y))
}
