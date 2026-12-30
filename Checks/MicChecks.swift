import Foundation

func micChecks() {
    // The message.
    check(MicWire.parse([0x34, 0x12, 9, 8])! == (0x1234, [9, 8]), "the packet's number, low byte first, then the Opus")
    check(MicWire.parse([1, 0]) == nil && MicWire.parse([]) == nil, "no Opus in it")
    check(MicWire.parse([UInt8](repeating: 0, count: 3 + MicWire.maxOpus)) == nil, "longer than a phone sends")

    func one(_ v: Float) -> [Float] { [Float](repeating: v, count: MicWire.frame) }
    func pull(_ b: inout MicBuffer, _ n: Int = MicWire.frame) -> [Float] {
        var out = [Float](repeating: 9, count: n)
        out.withUnsafeMutableBufferPointer { b.pull($0.baseAddress!, n) }
        return out
    }
    // Waits for 60 ms, then plays in order.
    var b = MicBuffer()
    b.push(1, one(0.1)); b.push(2, one(0.2))
    check(pull(&b) == one(0), "silence until 60 ms are in")
    b.push(3, one(0.3))
    check(pull(&b) == one(0.1) && pull(&b) == one(0.2) && pull(&b) == one(0.3), "then in order")
    check(pull(&b) == one(0) && b.ranDry == 1, "dry: silence")
    b.push(4, one(0.4))
    check(pull(&b) == one(0), "and it waits for 60 ms again")
    // A read that is not a packet's length, across the ring's end.
    var r = MicBuffer()
    var next = Float(0), want = Float(0), wrong = 0
    for i in 0..<200 {
        r.push(UInt16(i), (0..<MicWire.frame).map { _ in next += 1; return next })
        if i < 3 { continue }
        for n in [512, 448] { for s in pull(&r, n) { want += 1; if s != want { wrong += 1 } } }
    }
    check(wrong == 0 && r.ranDry == 0 && r.skipped == 0, "every sample once, in order (\(wrong) wrong)")
    // Lost, late and doubled packets.
    var l = MicBuffer()
    l.push(65535, one(1)); l.push(1, one(3))
    check(l.held == 3 * MicWire.frame && l.lost == 1, "a lost packet (0, past the wrap) leaves its silence")
    l.push(1, one(4)); l.push(0, one(4))
    check(l.held == 3 * MicWire.frame && l.late == 2, "doubled or late: left out")
    l.push(60, one(5))
    check(l.held == 4 * MicWire.frame, "a long pause is not filled")
    check(l.wants(3), "far behind: the phone started again")
    // The delay never grows.
    var g = MicBuffer()
    for i in 0..<11 { g.push(UInt16(i), one(Float(i))) }
    check(g.held == MicBuffer.target && pull(&g) == one(8), "over 200 ms: skips to the newest 60 ms")

    // One microphone at a time.
    var o = MicOwner()
    check(o.takes(1, now: 0) == (true, true) && o.takes(2, now: 0.5) == (false, false), "the first screen to send has it")
    check(o.takes(1, now: 0.9) == (true, false) && o.takes(2, now: 1.5) == (false, false), "and keeps it while it sends")
    check(o.takes(2, now: 2.0) == (true, true), "quiet for a second: another takes it")
    o.gone(2)
    check(o.takes(1, now: 2.1) == (true, true), "its stream ended: free at once")

    // The device.
    check(MicDevice.pick(["BuiltInSpeakerDevice", "BlackHole16ch_UID", "BlackHole2ch_UID"]) == 2, "BlackHole 2ch first")
    check(MicDevice.pick(["BuiltInSpeakerDevice", "BlackHole16ch_UID"]) == 1, "any BlackHole")
    check(MicDevice.pick(["BuiltInSpeakerDevice"]) == nil, "none")
}
