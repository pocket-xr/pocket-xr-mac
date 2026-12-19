import Foundation

/// What the streaming host takes from the network, checked before it is used. Anyone on the same network can reach the
/// host's ports, paired or not, so a request's sizes, the stream's settings and who may steer a stream are all checked
/// here rather than trusted.
public enum HostLimits {
    /// The most a request's body may be. The reader gives up on a connection past 1 MiB in all, so a longer body could
    /// never arrive anyway.
    public static let maxBody = 1 << 20

    /// A request's body length from its Content-Length header: 0 with no header, nil when the header is not a whole
    /// number from 0 to maxBody (a negative one once stopped the whole app).
    public static func bodyLength(_ header: String?) -> Int? {
        guard let header else { return 0 }
        guard let n = Int(header.trimmingCharacters(in: .whitespaces)), n >= 0, n <= maxBody else { return nil }
        return n
    }

    /// Whether a request from [remote] belongs to the stream started from [client] (both as HostListener.ip gives
    /// them). An IPv4 address seen as IPv6 ("::ffff:192.168.1.5") is the same address. Nothing matches an empty one.
    public static func sameClient(_ remote: String, _ client: String) -> Bool {
        func plain(_ s: String) -> String {
            let lower = s.lowercased()
            return lower.hasPrefix("::ffff:") ? String(lower.dropFirst(7)) : lower
        }
        let a = plain(remote), b = plain(client)
        return !a.isEmpty && a == b
    }

    /// The stream's settings from the phone's ANNOUNCE, kept within what the encoder and the packet code can take.
    /// Each is nil when the phone did not say.
    public struct Stream: Equatable, Sendable {
        public var width: Int
        public var height: Int
        public var fps: Int
        public var packetSize: Int
        public var kbps: Int
        public var minFec: Int

        public init(width: Int, height: Int, fps: Int, packetSize: Int, kbps: Int, minFec: Int) {
            self.width = width
            self.height = height
            self.fps = fps
            self.packetSize = packetSize
            self.kbps = kbps
            self.minFec = minFec
        }
    }

    /// Sides of the picture: the encoder takes them as Int32, and nothing streams past 8K.
    public static let sides = 16...8192
    /// Video packet sizes: the packet code needs more than its 32 bytes of headers in each, and a UDP datagram stays
    /// well under 64 KiB. Moonlight asks 1024 or 1392.
    public static let packetSizes = 256...4096
    /// Bit rates in kbps: the encoder's rate is kbps * 1000 * 3 / 4, which must not overflow.
    public static let rates = 500...500_000
    /// The fewest parity packets per FEC block: a block holds 255 packets in all.
    public static let minFecs = 0...16

    /// [asked] kept within the limits above, and the frame rate within 1 to [maxFps] (this Mac's encoder).
    public static func clamp(_ asked: Stream, maxFps: Int) -> Stream {
        func within(_ v: Int, _ r: ClosedRange<Int>) -> Int { min(max(v, r.lowerBound), r.upperBound) }
        return Stream(width: within(asked.width, sides), height: within(asked.height, sides),
                      fps: within(asked.fps, 1...max(1, maxFps)), packetSize: within(asked.packetSize, packetSizes),
                      kbps: within(asked.kbps, rates), minFec: within(asked.minFec, minFecs))
    }

    /// Whether a new control-stream connection may take over the stream's control. [data] is what it connected with;
    /// [expected] is what this session gave the phone in RTSP SETUP (X-SS-Connect-Data). A phone that sends no connect
    /// data (0, older Moonlight) is let in only while no control connection is open, so it cannot be pushed out.
    public static func controlAccepted(data: UInt32, expected: UInt32, connected: Bool) -> Bool {
        if data == expected && expected != 0 { return true }
        return data == 0 && !connected
    }
}
