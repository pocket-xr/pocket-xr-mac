import Foundation

/// The XBX A01 and A01+'s own buttons, once Pocket XR has them.
///
/// Waking the XBX's MCU (AirImuProtocol.mcuBootstrap) ends with 0x31, the SDK version: without it the IMU streams
/// nothing, and with it the glasses hand every button press to the host instead of acting on it. Their menu (the OSD),
/// brightness and 2D / 3D switch stop working until they are unplugged; nothing sent brings them back (ermay12/xrdesk
/// NOTES-xreal.md, measured on firmware 19.1.01.125, October 2026; jayrinaldime/xbx-driver-macos, "Button Hijack
/// Side-Effect"). So Pocket XR takes the buttons on purpose and gives them jobs of its own.
///
/// A press comes as MCU message 0x6C05 (wheaney's nrealAirLinuxDriver, mcu_hid.h, P_BUTTON_PRESSED): data[0] the
/// button (1 the X button, 2 brighter, 3 dimmer), and on the A01+ data[4] what happened (16 down, 17 up, 1 a click,
/// 3 a long press of about a second), as xrdesk measured. Seen on an XBX A01+ (firmware 19.1.01.125) on a Mac,
/// 7 Dec 2026: a tap of X sends 16, 17, then 1.
public enum GlassesButton: Int, CaseIterable, Sendable {
    case x = 1
    case up = 2
    case down = 3

    /// The name on the glasses and in Settings.
    public var title: String {
        switch self {
        case .x: return "X"
        case .up: return "+"
        case .down: return "−"
        }
    }
}

/// What one 0x6C05 message says happened to a button.
public enum GlassesButtonHappening: Equatable, Sendable {
    case pressed
    case released
    case click
    case longPress
    /// A code not known yet (logged, not acted on).
    case other(Int)

    init(code: Int) {
        switch code {
        case 16: self = .pressed
        case 17: self = .released
        case 1: self = .click
        case 3: self = .longPress
        default: self = .other(code)
        }
    }
}

/// One button message from the glasses.
public struct GlassesButtonEvent: Equatable, Sendable {
    /// Nil for a button number not known (still logged).
    public var button: GlassesButton?
    public var buttonNumber: Int
    public var happening: GlassesButtonHappening

    public init(buttonNumber: Int, code: Int) {
        self.buttonNumber = buttonNumber
        button = GlassesButton(rawValue: buttonNumber)
        happening = GlassesButtonHappening(code: code)
    }
}

/// An XREAL MCU frame as the glasses send it (AirImuProtocol.mcuCommand's layout): 0xFD, a CRC32, the length (17 +
/// data, u16), a timestamp (u64), the message id (u16), 5 reserved bytes, the data.
public struct McuFrame: Equatable, Sendable {
    public var id: Int
    public var data: [UInt8]

    /// Where the data starts: 1 + 4 + 2 + 8 + 2 + 5.
    public static let dataOffset = 22
    /// The button message (P_BUTTON_PRESSED).
    public static let buttonId = 0x6C05

    /// The frame in [bytes] (a 64 byte report, padded), nil when it is not one: no 0xFD first, too short, or a length
    /// that does not fit. The CRC is not checked (the glasses' own answers are taken as they come).
    public static func parse(_ bytes: [UInt8]) -> McuFrame? {
        guard bytes.count >= dataOffset, bytes[0] == AirImuProtocol.mcuHead else { return nil }
        let length = Int(bytes[5]) | Int(bytes[6]) << 8
        guard length >= 17 else { return nil }
        let id = Int(bytes[15]) | Int(bytes[16]) << 8
        let end = min(bytes.count, 7 + length - 2) // the length counts itself, so the frame ends 5 + length bytes in
        let data = end > dataOffset ? Array(bytes[dataOffset..<end]) : []
        return McuFrame(id: id, data: data)
    }

    /// The button event this frame carries, nil when it is not a button message (or too short to be one).
    public var buttonEvent: GlassesButtonEvent? {
        guard id == Self.buttonId, data.count >= 5 else { return nil }
        return GlassesButtonEvent(buttonNumber: Int(data[0]), code: Int(data[4]))
    }
}

/// What Pocket XR does with a press. The glasses' X button: a tap brings the screens in front, a hold takes the head
/// as level now (the XBX's sensor sits tilted in the frame); + and − stay brightness, of Pocket XR's picture.
public enum GlassesButtonJob: Equatable, Sendable {
    case recentre
    case level
    case brighter
    case dimmer

    public var title: String {
        switch self {
        case .recentre: return "Recentre"
        case .level: return "Set level"
        case .brighter: return "Brighter"
        case .dimmer: return "Dimmer"
        }
    }

    /// The job for [button] tapped, or held with [long].
    public static func job(_ button: GlassesButton, long: Bool) -> GlassesButtonJob {
        switch button {
        case .x: return long ? .level : .recentre
        case .up: return .brighter
        case .down: return .dimmer
        }
    }
}

/// A finished press: which button and whether it was held.
public struct GlassesPress: Equatable, Sendable {
    public var button: GlassesButton
    public var long: Bool

    public init(_ button: GlassesButton, long: Bool) {
        self.button = button
        self.long = long
    }

    public var job: GlassesButtonJob { GlassesButtonJob.job(button, long: long) }
}

/// Turns the glasses' button messages into presses, once each. The glasses say "click" or "long press" themselves
/// (xrdesk); should a firmware send only down and up, the press is worked out from how long the button was held, but
/// only after [settleS] with no click or long press of the glasses' own, so one press never counts twice.
/// Not thread safe: fed on the main thread.
public struct GlassesButtonReader: Sendable {
    /// How long a hold makes a long press, when the glasses do not say, seconds.
    public static let longS = 0.8
    /// How long to wait after an up for the glasses' own click or long press, seconds.
    public static let settleS = 0.35

    /// The buttons held down now.
    public private(set) var held = Set<GlassesButton>()
    private var downAt = [GlassesButton: Double]()
    /// Ups waiting to become presses: the button, when it went up, and whether it was held long.
    private var waiting = [(button: GlassesButton, at: Double, long: Bool)]()

    public init() {}

    /// Takes one event at [now] (seconds, any steady clock). Returns the presses it finishes.
    public mutating func take(_ e: GlassesButtonEvent, now: Double) -> [GlassesPress] {
        guard let b = e.button else { return [] }
        switch e.happening {
        case .pressed:
            held.insert(b)
            downAt[b] = now
            return []
        case .released:
            held.remove(b)
            if let at = downAt.removeValue(forKey: b) {
                waiting.append((button: b, at: now, long: now - at >= Self.longS))
            }
            return []
        case .click, .longPress:
            // The glasses' word ends the press, but how long it was held decides tap or hold: an XBX A01+ (firmware
            // 19.1.01.125, 11 Dec 2026) sent a click after X was held 1.7 and 1.8 s, never a long press.
            let measured = waiting.first(where: { $0.button == b })?.long
                ?? downAt[b].map { now - $0 >= Self.longS } ?? false
            held.remove(b)
            downAt[b] = nil
            waiting.removeAll { $0.button == b }
            return [GlassesPress(b, long: e.happening == .longPress || measured)]
        case .other:
            return []
        }
    }

    /// Presses whose up has waited [settleS] with no word from the glasses, at [now].
    public mutating func settle(now: Double) -> [GlassesPress] {
        let due = waiting.filter { now - $0.at >= Self.settleS }
        waiting.removeAll { now - $0.at >= Self.settleS }
        return due.map { GlassesPress($0.button, long: $0.long) }
    }

    /// Whether an up is still waiting (so settle should be called again).
    public var hasWaiting: Bool { !waiting.isEmpty }

    /// Forgets everything (the glasses unplugged, the MCU woken again).
    public mutating func reset() {
        held = []
        downAt = [:]
        waiting = []
    }
}
