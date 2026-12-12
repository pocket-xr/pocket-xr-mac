import Foundation

/// The XBX's own buttons once Pocket XR has them (GlassesButtons): the MCU's frames, the button messages, presses.
func glassesButtonChecks() {
    // A frame as the glasses send it, built with the same layout Pocket XR writes (AirImuProtocol.mcuCommand).
    func buttonFrame(_ button: UInt8, _ code: UInt8) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: 12)
        data[0] = button
        data[4] = code
        var f = AirImuProtocol.mcuCommand(McuFrame.buttonId, data)
        f += [UInt8](repeating: 0, count: 64 - f.count) // a 64 byte report, padded
        return f
    }
    let click = McuFrame.parse(buttonFrame(1, 1))
    check(click?.id == 0x6C05 && click?.data.count == 12, "a button frame is read with its 12 data bytes (\(String(describing: click)))")
    check(click?.buttonEvent == GlassesButtonEvent(buttonNumber: 1, code: 1), "button 1, code 1: X clicked")
    check(click?.buttonEvent?.button == .x && click?.buttonEvent?.happening == .click, "X, a click")
    check(McuFrame.parse(buttonFrame(2, 16))?.buttonEvent?.happening == .pressed, "code 16: down")
    check(McuFrame.parse(buttonFrame(3, 17))?.buttonEvent?.happening == .released, "code 17: up")
    check(McuFrame.parse(buttonFrame(1, 3))?.buttonEvent?.happening == .longPress, "code 3: a long press")
    check(McuFrame.parse(buttonFrame(1, 9))?.buttonEvent?.happening == .other(9), "an unknown code is kept as it is")
    check(McuFrame.parse(buttonFrame(7, 1))?.buttonEvent?.button == nil, "an unknown button has none")
    // The heartbeat's answer seen in the log (7 Dec 2026): length 0x2a, id 0x1a, not a button.
    let heartbeat = McuFrame.parse([0xfd, 0xd1, 0x4e, 0xa7, 0x17, 0x2a, 0x00] + [UInt8](repeating: 0, count: 8) + [0x1a, 0x00]
                                   + [UInt8](repeating: 0, count: 47))
    check(heartbeat?.id == 0x1a && heartbeat?.data.count == 25 && heartbeat?.buttonEvent == nil, "the heartbeat's answer: 25 data bytes, no button")
    check(McuFrame.parse([0x01, 0x02, 0x90]) == nil, "an IMU report is no MCU frame")
    check(McuFrame.parse([0xfd] + [UInt8](repeating: 0, count: 10)) == nil, "too short: none")

    // Presses.
    func ev(_ b: Int, _ code: Int) -> GlassesButtonEvent { GlassesButtonEvent(buttonNumber: b, code: code) }
    var r = GlassesButtonReader()
    check(r.take(ev(1, 16), now: 0).isEmpty && r.held == [.x], "X down: held, no press yet")
    check(r.take(ev(1, 17), now: 0.2).isEmpty && r.held.isEmpty, "X up: no longer held, the press waits for the glasses' word")
    check(r.take(ev(1, 1), now: 0.25) == [GlassesPress(.x, long: false)], "the glasses' click: one tap of X")
    check(r.settle(now: 2).isEmpty && !r.hasWaiting, "and the up does not count again")
    // Held a second: the glasses say long press.
    _ = r.take(ev(1, 16), now: 10)
    _ = r.take(ev(1, 17), now: 11.1)
    check(r.take(ev(1, 3), now: 11.15) == [GlassesPress(.x, long: true)], "the glasses' long press: X held")
    check(r.settle(now: 20).isEmpty, "once")
    // Held 1.8 s, and the glasses still say click (an XBX A01+, 11 Dec 2026): the hold counts, not their word.
    _ = r.take(ev(1, 16), now: 20)
    _ = r.take(ev(1, 17), now: 21.8)
    check(r.take(ev(1, 1), now: 21.82) == [GlassesPress(.x, long: true)], "X held 1.8 s then a click from the glasses: held")
    check(r.settle(now: 25).isEmpty, "once")
    // Firmware that sends only down and up: worked out after the wait.
    _ = r.take(ev(2, 16), now: 30)
    _ = r.take(ev(2, 17), now: 30.1)
    check(r.settle(now: 30.2).isEmpty && r.hasWaiting, "+ up: not yet, the glasses may still say")
    check(r.settle(now: 30.1 + GlassesButtonReader.settleS) == [GlassesPress(.up, long: false)], "then a tap of +")
    _ = r.take(ev(1, 16), now: 40)
    _ = r.take(ev(1, 17), now: 41)
    check(r.settle(now: 42) == [GlassesPress(.x, long: true)], "X held a second with only down and up: held")
    // A click with no down or up before it.
    check(r.take(ev(3, 1), now: 50) == [GlassesPress(.down, long: false)], "a click alone: a tap of −")
    check(r.take(ev(9, 1), now: 51).isEmpty, "an unknown button does nothing")
    _ = r.take(ev(1, 16), now: 60)
    r.reset()
    check(r.held.isEmpty && !r.hasWaiting, "reset forgets what was held")

    // Jobs.
    check(GlassesPress(.x, long: false).job == .recentre, "tap X: recentre")
    check(GlassesPress(.x, long: true).job == .level, "hold X: set level")
    check(GlassesPress(.up, long: false).job == .brighter && GlassesPress(.down, long: true).job == .dimmer, "+ brighter, − dimmer")
}
