import Foundation

// The glasses' microphone on this Mac: the phone sends its voice over the PC screens' control stream (Pocket XR's own
// message, no part of Moonlight's protocol), and the host plays it into a virtual microphone (HostMic). This file is
// the part that needs no Mac sound: the message, the buffer between network and sound card, and which device to use.

public enum MicWire {
    /// The control message's type ("XP"). Sent only to a host whose serverinfo has [tag] with [ready].
    public static let type: UInt16 = 0x5058
    public static let tag = "PocketXrMic"
    public static let ready = "ready"
    /// This Mac could take the voice, but has no virtual microphone to play it into.
    public static let noDevice = "no-device"
    /// 48 kHz mono Opus, 20 ms a packet.
    public static let rate = 48000
    public static let frame = 960
    /// The most Opus the phone puts in one message.
    public static let maxOpus = 200

    /// A message's payload: the packet's number (two bytes, low first), then the Opus packet.
    public static func parse(_ p: [UInt8]) -> (seq: UInt16, opus: [UInt8])? {
        guard p.count > 2, p.count <= 2 + maxOpus else { return nil }
        return (UInt16(p[0]) | UInt16(p[1]) << 8, Array(p[2...]))
    }
}

/// The voice between the network and the sound card. Playing waits until [target] samples are in (Wi-Fi delivers
/// unevenly). When it runs dry it waits for that much again, and when more than [most] has piled up (a burst after a
/// stall, or the two devices' clocks drifting apart) it skips ahead to [target], so the delay never grows.
/// Not thread safe: the caller locks.
public struct MicBuffer {
    public static let target = MicWire.frame * 3 // 60 ms
    public static let most = MicWire.frame * 10 // 200 ms
    /// A gap up to this many packets is filled with silence, so the words keep their timing; a longer one is a pause.
    static let fill = 5

    private var ring = [Float](repeating: 0, count: MicBuffer.most * 2)
    private var written = 0, taken = 0
    private var primed = false
    private var last: UInt16?
    public private(set) var lost = 0, late = 0, ranDry = 0, skipped = 0

    public init() {}

    public var held: Int { written - taken }

    /// Whether packet [seq] is to be decoded and pushed: false for one that came twice or too late.
    public func wants(_ seq: UInt16) -> Bool {
        guard let last else { return true }
        let step = Int(Int16(bitPattern: seq &- last))
        return step > 0 || step < -50 // far behind: the phone started again
    }

    public mutating func push(_ seq: UInt16, _ samples: [Float]) {
        guard wants(seq) else { late += 1; return }
        if let last {
            let gap = Int(Int16(bitPattern: seq &- last)) - 1
            if gap > 0 {
                lost += gap
                if gap <= Self.fill { for _ in 0..<(gap * MicWire.frame) { put(0) } }
            }
        }
        last = seq
        for s in samples.prefix(Self.most) { put(s) }
        if held > Self.most {
            skipped += held - Self.target
            taken = written - Self.target
        }
    }

    private mutating func put(_ s: Float) {
        ring[written % ring.count] = s
        written += 1
    }

    /// Fills [out] with the next samples, silence where there are none. Allocates nothing (the sound card's thread).
    public mutating func pull(_ out: UnsafeMutablePointer<Float>, _ count: Int) {
        if !primed, held >= Self.target { primed = true }
        let have = primed ? min(count, held) : 0
        for i in 0..<have { out[i] = ring[(taken + i) % ring.count] }
        taken += have
        for i in have..<max(have, count) { out[i] = 0 }
        if primed, have < count { primed = false; ranDry += 1 }
    }
}

/// One phone screen at a time is the microphone: the first to send keeps it until it has been quiet for [release].
public struct MicOwner {
    public static let release = 1.0
    private var owner: Int?
    private var heard = 0.0

    public init() {}

    /// Whether a packet from [host] at [now] (seconds) is taken; [changed] when it is a new speaker.
    public mutating func takes(_ host: Int, now: Double) -> (yes: Bool, changed: Bool) {
        if owner == host { heard = now; return (true, false) }
        guard owner == nil || now - heard > Self.release else { return (false, false) }
        owner = host
        heard = now
        return (true, true)
    }

    public mutating func gone(_ host: Int) { if owner == host { owner = nil } }
}

public enum MicDevice {
    /// The virtual microphone to play into, from the sound devices' UIDs that take sound: BlackHole, its 2 channel one
    /// first (its UIDs: BlackHole2ch_UID, BlackHole16ch_UID, BlackHole64ch_UID).
    public static func pick(_ uids: [String]) -> Int? {
        uids.firstIndex(of: "BlackHole2ch_UID") ?? uids.firstIndex { $0.hasPrefix("BlackHole") }
    }
}
