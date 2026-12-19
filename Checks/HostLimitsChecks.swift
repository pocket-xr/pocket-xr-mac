import Foundation

// HostLimits: what the streaming host takes from the network is checked before it is used.

func hostLimitsChecks() {
    // Request bodies: a negative Content-Length stopped the whole app (an M4 Mac mini, 19 Dec 2026).
    check(HostLimits.bodyLength(nil) == 0, "no Content-Length is an empty body")
    check(HostLimits.bodyLength("0") == 0, "Content-Length 0")
    check(HostLimits.bodyLength("512") == 512, "an ordinary length")
    check(HostLimits.bodyLength(" 12 ") == 12, "spaces around the number")
    check(HostLimits.bodyLength("-1") == nil, "a negative length is turned away")
    check(HostLimits.bodyLength("abc") == nil, "a length that is no number is turned away")
    check(HostLimits.bodyLength("") == nil, "an empty length is turned away")
    check(HostLimits.bodyLength("\(HostLimits.maxBody)") == HostLimits.maxBody, "the largest body is taken")
    check(HostLimits.bodyLength("\(HostLimits.maxBody + 1)") == nil, "a body past the limit is turned away")
    check(HostLimits.bodyLength("99999999999999999999999") == nil, "a length past Int is turned away")

    // RTSP comes only from the phone that started the stream.
    check(HostLimits.sameClient("192.168.1.5", "192.168.1.5"), "the same phone")
    check(!HostLimits.sameClient("192.168.1.6", "192.168.1.5"), "another machine")
    check(HostLimits.sameClient("::ffff:192.168.1.5", "192.168.1.5"), "IPv4 seen as IPv6 is the same address")
    check(HostLimits.sameClient("FE80::1", "fe80::1"), "IPv6 in either case")
    check(!HostLimits.sameClient("", ""), "nothing matches an unknown address")
    check(!HostLimits.sameClient("192.168.1.5", ""), "nothing matches a stream with no phone")

    // The stream's settings stay within what the encoder and the packet code take.
    let moonlight = HostLimits.Stream(width: 1920, height: 1080, fps: 60, packetSize: 1392, kbps: 20000, minFec: 2)
    check(HostLimits.clamp(moonlight, maxFps: 120) == moonlight, "what Moonlight asks is kept as it is")
    check(HostLimits.clamp(moonlight, maxFps: 30).fps == 30, "the frame rate is held to the encoder's")
    let wild = HostLimits.Stream(width: Int.max, height: -5, fps: 0, packetSize: 8, kbps: Int.max, minFec: Int.max)
    let kept = HostLimits.clamp(wild, maxFps: 120)
    check(kept.width == HostLimits.sides.upperBound && kept.height == HostLimits.sides.lowerBound, "sides within range")
    check(kept.fps == 1, "at least one frame a second")
    check(kept.packetSize == HostLimits.packetSizes.lowerBound, "a packet size of 8 is raised")
    check(kept.packetSize + 16 - 32 > 0, "every video packet carries data (no division by zero)")
    check(kept.kbps == HostLimits.rates.upperBound, "the bit rate is held")
    let (rate, over) = kept.kbps.multipliedReportingOverflow(by: 1000 * 3)
    check(!over && rate / 4 <= Int(Int32.max) * 1000, "the encoder's rate does not overflow")
    check(kept.minFec == HostLimits.minFecs.upperBound, "the FEC minimum is held")
    check(Int32(exactly: kept.width) != nil && Int32(exactly: kept.height) != nil, "the sides fit the encoder's Int32")

    // The control stream: only the phone with this stream's connect data takes control.
    check(HostLimits.controlAccepted(data: 1234, expected: 1234, connected: false), "the phone connects")
    check(HostLimits.controlAccepted(data: 1234, expected: 1234, connected: true), "the phone connects again")
    check(!HostLimits.controlAccepted(data: 99, expected: 1234, connected: false), "wrong connect data is turned away")
    check(!HostLimits.controlAccepted(data: 99, expected: 1234, connected: true), "wrong connect data cannot take over")
    check(HostLimits.controlAccepted(data: 0, expected: 1234, connected: false), "a phone with no connect data, first")
    check(!HostLimits.controlAccepted(data: 0, expected: 1234, connected: true), "no connect data cannot take over")
    check(!HostLimits.controlAccepted(data: 0, expected: 0, connected: true), "no session's data matches anyone's 0")
}
