import Foundation

func nightShiftChecks() {
    // The 40-byte status blob read from macOS 27.2.1: active, solar, 22:00-07:00, available.
    let sample = NightShiftStatusLayout.sample
    check(sample.count == 40, "night shift: the sample is a 40-byte status")
    guard let status = NightShiftStatusLayout.decode(sample) else {
        check(false, "night shift: the sample decodes")
        return
    }
    check(status.active && !status.enabled && status.sunSchedulePermitted, "night shift: active, not manual, sun schedule allowed")
    check(status.mode == 1 && status.available, "night shift: solar mode, available")
    check(status.fromMinutes == 22 * 60 && status.toMinutes == 7 * 60, "night shift: 22:00 to 07:00")
    check(status.scheduleDescription == "sunset to sunrise", "night shift: solar schedule text")
    check(NightShiftStatusLayout.decode(Array(sample.prefix(39))) == nil, "night shift: a short status is not read")

    var unavailable = sample
    unavailable[32] = 0
    check(NightShiftStatusLayout.decode(unavailable)?.available == false, "night shift: available can be false")
    var oddMode = sample
    oddMode[4] = 3
    check(NightShiftStatusLayout.decode(oddMode) == nil, "night shift: an unknown mode is not read")

    // Gains: neutral at 6500 K, monotone and warm at 2700 K.
    let neutral = NightShiftTint.gains(cctKelvin: 6500)
    check(near(Double(neutral.x), 1, 1e-4) && near(Double(neutral.y), 1, 1e-4) && near(Double(neutral.z), 1, 1e-4),
          "night shift: 6500 K is neutral")
    let warm = NightShiftTint.gains(cctKelvin: 2700)
    check(near(Double(warm.x), 1, 0.01) && near(Double(warm.y), 0.656, 0.01) && near(Double(warm.z), 0.350, 0.01),
          "night shift: 2700 K is the warm white point")
    let middle = NightShiftTint.gains(cctKelvin: 4100)
    check(middle.y > warm.y && middle.y < neutral.y, "night shift: green between 2700 and 6500 K")
    check(middle.z > warm.z && middle.z < neutral.z, "night shift: blue between 2700 and 6500 K")

    var last = neutral
    for cct in stride(from: 6400.0, through: 2700.0, by: -100.0) {
        let gains = NightShiftTint.gains(cctKelvin: cct)
        check(gains.x <= last.x + 1e-5 && gains.y <= last.y + 1e-5 && gains.z <= last.z + 1e-5,
              "night shift: gains fall as the temperature falls")
        last = gains
    }
    check(NightShiftTint.gains(cctKelvin: .nan) == NightShiftTint.neutral, "night shift: not a number is neutral")
    check(NightShiftTint.gains(cctKelvin: 1000) == warm, "night shift: below 2700 K is clamped to 2700 K")

    // The strength curve: 6000 K at 0, 4100 K at the warning point, 2700 K at 1.
    check(near(NightShiftTint.cct(forStrength: 0), 6000, 1e-9), "night shift: strength 0 is 6000 K")
    check(near(NightShiftTint.cct(forStrength: 0.5), 4100, 1e-9), "night shift: strength 0.5 is 4100 K")
    check(near(NightShiftTint.cct(forStrength: 1), 2700, 1e-9), "night shift: strength 1 is 2700 K")
    check(near(NightShiftTint.cct(forStrength: 0.25), 5050, 1e-9), "night shift: strength 0.25 is halfway down the cool part")

    // Older settings files keep the default, and the new field round-trips.
    let old = Data(#"{"screens":2}"#.utf8)
    if let loaded = try? JSONDecoder().decode(SpaceSettings.self, from: old) {
        check(!loaded.followNightShift, "night shift: an older settings file has it off")
    } else {
        check(false, "night shift: an older settings file decodes")
    }
    var settings = SpaceSettings()
    settings.followNightShift = true
    if let data = try? JSONEncoder().encode(settings),
       let loaded = try? JSONDecoder().decode(SpaceSettings.self, from: data) {
        check(loaded.followNightShift, "night shift: the setting round-trips")
    } else {
        check(false, "night shift: the setting encodes and decodes")
    }
}
