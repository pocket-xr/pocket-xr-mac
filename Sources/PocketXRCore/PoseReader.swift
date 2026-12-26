import Darwin
import Foundation

/// Listens for head poses from another program on this Mac (PosePacket) on its own thread and hands each one to
/// [onPose]. Only this Mac can send to it: it is bound to 127.0.0.1. Nothing is ever sent.
public final class PoseReader: @unchecked Sendable {
    /// This long without a pose and the sender counts as gone.
    static let quietS = 3.0

    private let port: UInt16
    private let onPose: @Sendable (Quat) -> Void
    private let lock = NSLock()
    private var stopped = false
    private var _receiving = false
    private var _status = "not started"

    public init(port: UInt16 = PosePacket.port, onPose: @escaping @Sendable (Quat) -> Void) {
        self.port = port
        self.onPose = onPose
    }

    /// "127.0.0.1:4242" while poses arrive, else nil.
    public var connectedVia: String? { lock.lock(); defer { lock.unlock() }; return _receiving ? "127.0.0.1:\(port)" : nil }

    /// What the link is doing, in words, for the glasses report.
    public var status: String { lock.lock(); defer { lock.unlock() }; return _status }

    private var isStopped: Bool { lock.lock(); defer { lock.unlock() }; return stopped }

    private func set(_ status: String, receiving: Bool = false) {
        lock.lock()
        let changed = _status != status
        _status = status
        _receiving = receiving
        lock.unlock()
        if changed { plog("pose link: \(status)") }
    }

    public func start() {
        let t = Thread { [self] in run() }
        t.name = "Pocket XR pose link"
        t.qualityOfService = .userInteractive
        t.start()
    }

    public func stop() {
        lock.lock(); stopped = true; lock.unlock()
    }

    private func run() {
        while !isStopped {
            if let fd = open() {
                listen(fd)
                close(fd)
            } else {
                // Another program has the port, or the reader before this one is still letting go of it.
                Thread.sleep(forTimeInterval: 1)
            }
        }
        set("stopped")
    }

    private func open() -> Int32? {
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else {
            set("could not open a socket (error \(errno))")
            return nil
        }
        // So a stop is seen soon.
        var wait = timeval(tv_sec: 0, tv_usec: 250_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        var a = sockaddr_in()
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = port.bigEndian
        a.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian
        let bound = withUnsafePointer(to: &a) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0 else {
            set("port \(port) could not be opened (error \(errno)); another program may be using it")
            close(fd)
            return nil
        }
        return fd
    }

    private func listen(_ fd: Int32) {
        let waiting = "listening on 127.0.0.1:\(port), no poses yet"
        set(waiting)
        var buf = [UInt8](repeating: 0, count: 512)
        var last: Double?
        var badLogged = false
        while !isStopped {
            let n = recv(fd, &buf, buf.count, 0)
            let now = ProcessInfo.processInfo.systemUptime
            if n > 0 {
                if let q = PosePacket.orientation(Array(buf[0..<n])) {
                    if last == nil { set("receiving poses", receiving: true) }
                    last = now
                    onPose(q)
                } else if !badLogged {
                    badLogged = true
                    plog("pose link: a packet of \(n) bytes is not a pose; ignored")
                }
            } else if n < 0 && errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR {
                set("the link failed (error \(errno))")
                Thread.sleep(forTimeInterval: 1)
                return
            }
            if let l = last, now - l > Self.quietS {
                last = nil
                set("the poses stopped")
            }
        }
    }
}
