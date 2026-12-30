import Foundation
import PocketXRCore

/// The Mac's side of the Pocket XR PC helper (a tray app on the Windows PC; PcHelperWire has its words): found by a
/// broadcast on the local network, allowed once on the PC (its user clicks Yes there), then it types Moonlight's
/// pairing PIN into Apollo for the user. Every call blocks: run them off the main thread.
final class PcHelper: @unchecked Sendable {
    struct Pc {
        let address: String
        let port: Int
        let name: String
    }

    private let defaults = UserDefaults.standard
    private static let lastAddressKey = "pcHelper.address"
    private static func tokenKey(_ pc: Pc) -> String { "pcHelper.token.\(pc.name)" }

    /// The Mac's name as its owner gave it ("Mike's MacBook Air"), as the PC's question and Apollo's client list show it.
    static var macName: String { Host.current().localizedName ?? "Mac" }

    /// The helper's answer to a broadcast (or to the PC it was found at last time); nil when none answers.
    /// This Mac's own IPv4 addresses (with 127.0.0.1): left out when looking for another computer.
    static func ownAddresses() -> Set<String> {
        var out: Set<String> = ["127.0.0.1"]
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return out }
        defer { freeifaddrs(list) }
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let i = p {
            if let a = i.pointee.ifa_addr, a.pointee.sa_family == sa_family_t(AF_INET) {
                var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { s in
                    var addr = s.pointee.sin_addr
                    inet_ntop(AF_INET, &addr, &text, socklen_t(INET_ADDRSTRLEN))
                }
                out.insert(String(cString: text))
            }
            p = i.pointee.ifa_next
        }
        return out
    }

    func find(excluding own: Set<String> = []) -> Pc? {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size))
        var wait = timeval(tv_sec: 0, tv_usec: 700_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        var targets = ["255.255.255.255"]
        if let last = defaults.string(forKey: Self.lastAddressKey) { targets.insert(last, at: 0) }
        let ask = Array(PcHelperWire.find.utf8)
        for _ in 0..<3 {
            for t in targets {
                var to = sockaddr_in()
                to.sin_family = sa_family_t(AF_INET)
                to.sin_port = PcHelperWire.port.bigEndian
                inet_pton(AF_INET, t, &to.sin_addr)
                _ = withUnsafePointer(to: &to) { p in
                    p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(fd, ask, ask.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
                }
            }
            var buf = [UInt8](repeating: 0, count: 256)
            var from = sockaddr_in()
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = withUnsafeMutablePointer(to: &from) { p in
                p.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, &buf, buf.count, 0, $0, &len) }
            }
            guard n > 0, let here = PcHelperWire.parseHere(String(decoding: buf[0..<n], as: UTF8.self)) else { continue }
            var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            inet_ntop(AF_INET, &from.sin_addr, &text, socklen_t(INET_ADDRSTRLEN))
            let address = String(cString: text)
            if own.contains(address) { continue } // this Mac's own helper words (Pocket XR answers them itself)
            defaults.set(address, forKey: Self.lastAddressKey)
            return Pc(address: address, port: here.port, name: here.name)
        }
        return nil
    }

    /// This Mac has been allowed on [pc] before.
    func knows(_ pc: Pc) -> Bool { defaults.string(forKey: Self.tokenKey(pc)) != nil }

    /// The PC's user is asked once whether this Mac may use the helper (a minute to answer). True when allowed.
    func pair(_ pc: Pc) -> Bool {
        guard let answer = ask(pc, [("op", "pair"), ("phone", Self.macName)], wait: 65),
              answer["ok"] as? Bool == true, let token = answer["token"] as? String, !token.isEmpty else { return false }
        defaults.set(token, forKey: Self.tokenKey(pc))
        return true
    }

    /// The helper types [pin] into the Apollo on HTTP port [port] for the user, and gives this Mac the permissions a
    /// PC screen needs, with Apollo's "always use virtual display" (Moonlight on macOS cannot ask for one, so without
    /// it every PC screen would show the PC's own monitor; the PC setup copies it to the extra Apollos). Nil when it
    /// worked, else why not.
    func apolloPin(_ pc: Pc, pin: String, port: Int) -> String? {
        guard let token = defaults.string(forKey: Self.tokenKey(pc)) else { return "not paired" }
        guard let answer = authed(pc, token, [("op", "apollo-pin"), ("pin", pin), ("name", Self.macName), ("port", port), ("virtual", true)], wait: 30) else {
            return "no answer"
        }
        if answer["why"] as? String == "not paired" { defaults.removeObject(forKey: Self.tokenKey(pc)) }
        return answer["ok"] as? Bool == true ? nil : (answer["why"] as? String ?? "refused")
    }

    /// Asks a helper that makes a virtual screen per stream (the Mac and Linux helpers: "virtual": true in their
    /// status) to ready the one behind HTTP port [port] at this size before Moonlight connects: their Sunshine checks
    /// its encoder on the screen before it runs its prep command. Nil when the screen is ready, else why not (the
    /// Windows helper, whose Apollo makes its own virtual display, refuses the request, and needs nothing).
    func prepareScreen(_ pc: Pc, port: Int, width: Int, height: Int, fps: Int) -> String? {
        guard let token = defaults.string(forKey: Self.tokenKey(pc)) else { return "not paired" }
        guard let answer = authed(pc, token, [("op", "screen-prepare"), ("port", port), ("width", width), ("height", height), ("fps", fps)], wait: 15) else {
            return "no answer"
        }
        return answer["ok"] as? Bool == true ? nil : (answer["why"] as? String ?? "refused")
    }

    private static func v2Key(_ pc: Pc) -> String { "pcHelper.v2.\(pc.name)" }

    /// A request that needs this Mac's token, by PC helper protocol v2 (HelperProtocolV2): hello, the helper's nonce,
    /// then the request signed with the token, which itself never crosses the network. A helper too old for v2 gets the
    /// old request with the token, unless that computer's helper has answered v2 before: then nothing is sent.
    private func authed(_ pc: Pc, _ token: String, _ fields: [(String, Any)], wait: Int) -> [String: Any]? {
        let body = PcHelperWire.request(fields)
        var spokeV2 = false
        let answer = exchange(pc, wait: wait) { line in
            guard let hello = line(PcHelperWire.request([("op", "hello"), ("v", 2)]), 4),
                  hello["v"] as? Int == 2, let nonce = hello["nonce"] as? String, nonce.count >= 16 else { return nil }
            spokeV2 = true
            return line(PcHelperWire.request(HelperProtocolV2.envelope(token: token, nonce: nonce, body: body)), wait)
        }
        if spokeV2 {
            defaults.set(true, forKey: Self.v2Key(pc))
            return answer
        }
        if defaults.bool(forKey: Self.v2Key(pc)) {
            plog("PC helper on \(pc.name): answered without v2, though it spoke v2 before: nothing sent")
            return nil
        }
        return ask(pc, fields + [("token", token)], wait: wait)
    }

    /// One connection: [talk] sends lines and reads each answer (a line out, its answer back within the given seconds).
    private func exchange(_ pc: Pc, wait: Int, _ talk: ((String, Int) -> [String: Any]?) -> [String: Any]?) -> [String: Any]? {
        let fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var to = sockaddr_in()
        to.sin_family = sa_family_t(AF_INET)
        to.sin_port = UInt16(pc.port).bigEndian
        inet_pton(AF_INET, pc.address, &to.sin_addr)
        var sendLimit = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &sendLimit, socklen_t(MemoryLayout<timeval>.size))
        let rc = withUnsafePointer(to: &to) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard rc == 0 else {
            plog("PC helper on \(pc.name): could not connect (\(String(cString: strerror(errno))))")
            return nil
        }
        return talk { text, seconds in
            var limit = timeval(tv_sec: seconds, tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
            let line = Array((text + "\n").utf8)
            guard send(fd, line, line.count, 0) == line.count else { return nil }
            var got = [UInt8]()
            var buf = [UInt8](repeating: 0, count: 1024)
            while !got.contains(10) {
                let n = recv(fd, &buf, buf.count, 0)
                if n <= 0 { break }
                got.append(contentsOf: buf[0..<n])
            }
            let answer = String(decoding: got, as: UTF8.self).split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            guard let data = answer.data(using: .utf8) else { return nil }
            return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        }
    }

    /// One request, one answer line, within [wait] seconds.
    private func ask(_ pc: Pc, _ fields: [(String, Any)], wait: Int) -> [String: Any]? {
        let fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var to = sockaddr_in()
        to.sin_family = sa_family_t(AF_INET)
        to.sin_port = UInt16(pc.port).bigEndian
        inet_pton(AF_INET, pc.address, &to.sin_addr)
        var limit = timeval(tv_sec: wait, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        var sendLimit = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &sendLimit, socklen_t(MemoryLayout<timeval>.size))
        let rc = withUnsafePointer(to: &to) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard rc == 0 else {
            plog("PC helper on \(pc.name): could not connect (\(String(cString: strerror(errno))))")
            return nil
        }
        let line = Array((PcHelperWire.request(fields) + "\n").utf8)
        guard send(fd, line, line.count, 0) == line.count else { return nil }
        var got = [UInt8]()
        var buf = [UInt8](repeating: 0, count: 1024)
        while !got.contains(10) {
            let n = recv(fd, &buf, buf.count, 0)
            if n <= 0 { break }
            got.append(contentsOf: buf[0..<n])
        }
        let text = String(decoding: got, as: UTF8.self).split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        guard let data = text.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            plog("PC helper on \(pc.name): no answer")
            return nil
        }
        return object
    }
}
