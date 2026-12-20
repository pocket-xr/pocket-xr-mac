import Foundation

/// The gyro bias learnt for one glasses model and sensor layout, kept between runs like the hand calibration: it
/// lets a run start with the drift already corrected instead of learning it again. The value is in head axes, rad/s.
///
/// UserDefaults, not the settings file: this is calibration, not a preference. A value from another pair of the same
/// model is a starting point only; the fusion's first quiet run corrects it. A changed sensor layout uses another
/// key, as the same rates mean other axes.
public enum HeadBiasStore {
    static let prefix = "head_gyro_bias_v1."
    /// No learnt bias is bigger than this, radians a second (about 5.7 deg/s): anything larger is a corrupt or
    /// differently scaled value and is ignored.
    static let limit = 0.1

    /// The key for glasses model [model] ("35CA:1301") and [axes].
    public static func key(for model: String, axes: HeadFusion.Axes) -> String {
        "\(model)|\(axes.key)"
    }

    /// The bias kept for [key], or nil when none is kept or it is not usable.
    public static func load(key: String, defaults: UserDefaults = .standard) -> SIMD3<Double>? {
        guard let values = defaults.array(forKey: prefix + key) as? [Double], values.count == 3 else { return nil }
        let bias = SIMD3<Double>(values[0], values[1], values[2])
        guard bias.x.isFinite, bias.y.isFinite, bias.z.isFinite,
              abs(bias.x) <= limit, abs(bias.y) <= limit, abs(bias.z) <= limit else { return nil }
        return bias
    }

    /// Keeps [bias] for [key]. A value that is not finite or too large is not kept.
    public static func save(_ bias: SIMD3<Double>, key: String, defaults: UserDefaults = .standard) {
        guard bias.x.isFinite, bias.y.isFinite, bias.z.isFinite,
              abs(bias.x) <= limit, abs(bias.y) <= limit, abs(bias.z) <= limit else { return }
        defaults.set([bias.x, bias.y, bias.z], forKey: prefix + key)
    }

    /// Forgets the bias kept for [key] (the next run learns it again).
    public static func clear(key: String, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: prefix + key)
    }

    /// Forgets every sensor layout kept for glasses model [model], so a change of axes cannot bring back an old bias.
    public static func clear(model: String, defaults: UserDefaults = .standard) {
        let start = prefix + model + "|"
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(start) {
            defaults.removeObject(forKey: key)
        }
    }
}
