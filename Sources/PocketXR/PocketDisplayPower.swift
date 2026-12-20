import CoreGraphics
import CVirtualDisplay
import Darwin
import Foundation
import PocketXRCore

/// Turns the Mac's own displays off while Pocket mode mirrors them, and back on.
///
/// macOS has no public call to switch one display off: `CGSConfigureDisplayEnabled` (private, exported in
/// CoreGraphics) does. A display turned off this way vanishes from the online list and is not brought back by macOS
/// when Pocket XR quits or crashes: only its saved display ID can turn it on again. So the IDs are written durably to
/// `stateURL` before a display is touched, a small `--pocket-display-watchdog` process waits for this process to end
/// and turns them back on if they are still listed, and the next start also recovers anything left behind.
enum PocketDisplayPower {
    /// The IDs Pocket XR has turned off. Read by the watchdog after this process ends.
    static let stateURL: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Pocket XR/pocket-xr-disabled-displays.txt")

    /// Turns [ids] off in one display configuration change. False if macOS refused; nothing is changed then.
    static func disable(_ ids: [CGDirectDisplayID]) -> Bool {
        guard !ids.isEmpty else { return true }
        var configRef: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configRef) == .success, let config = configRef else {
            plog("displays: could not start turning the Mac's screens off")
            return false
        }
        for id in ids {
            let err = CGSConfigureDisplayEnabled(config, id, false)
            if err != .success {
                plog("displays: turning off display \(id) failed (CGError \(err.rawValue))")
                CGCancelDisplayConfiguration(config)
                return false
            }
        }
        let rc = CGCompleteDisplayConfiguration(config, .forAppOnly)
        if rc != .success {
            plog("displays: turning off displays \(ids) failed (CGError \(rc.rawValue))")
            return false
        }
        return true
    }

    /// Turns [ids] back on in one display configuration change. Returns the IDs macOS accepted. Plain enabling uses
    /// `.forSession` so the screen stays on after this process exits; topology changes stay `.forAppOnly` elsewhere.
    static func enable(_ ids: [CGDirectDisplayID], option: CGConfigureOption = .forSession) -> [CGDirectDisplayID] {
        guard !ids.isEmpty else { return [] }
        var configRef: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configRef) == .success, let config = configRef else {
            plog("displays: could not start turning the Mac's screens back on")
            return []
        }
        var done = [CGDirectDisplayID]()
        for id in ids {
            let err = CGSConfigureDisplayEnabled(config, id, true)
            if err == .success {
                done.append(id)
            } else {
                plog("displays: turning display \(id) back on failed (CGError \(err.rawValue))")
            }
        }
        if done.isEmpty {
            CGCancelDisplayConfiguration(config)
            return []
        }
        let rc = CGCompleteDisplayConfiguration(config, option)
        if rc != .success {
            plog("displays: turning displays \(done) back on failed (CGError \(rc.rawValue))")
            return []
        }
        return done
    }

    // MARK: the saved IDs

    static func writeState(_ ids: [CGDirectDisplayID]) -> Bool {
        writeState(ids, to: stateURL)
    }

    static func writeState(_ ids: [CGDirectDisplayID], to url: URL) -> Bool {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let text = ids.sorted().map(String.init).joined(separator: "\n") + (ids.isEmpty ? "" : "\n")
        let tmp = url.appendingPathExtension("tmp")
        let fd = open(tmp.path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        guard fd >= 0 else { return false }
        let data = Data(text.utf8)
        let wrote = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) == $0.count }
        let synced = fsync(fd) == 0
        close(fd)
        guard wrote, synced else {
            unlink(tmp.path)
            return false
        }
        guard rename(tmp.path, url.path) == 0 else {
            unlink(tmp.path)
            return false
        }
        let dfd = open(url.deletingLastPathComponent().path, O_RDONLY)
        if dfd >= 0 {
            _ = fsync(dfd)
            close(dfd)
        }
        return true
    }

    static func readState(atPath path: String) -> [CGDirectDisplayID] {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).compactMap { UInt32($0.trimmingCharacters(in: .whitespaces)) }
    }

    static func readState() -> [CGDirectDisplayID] {
        readState(atPath: stateURL.path)
    }

    static func removeState(atPath path: String) {
        if unlink(path) != 0 && errno != ENOENT {
            // An empty file is just as good as none: the watchdog reads no IDs from it.
            _ = writeState([], to: URL(fileURLWithPath: path))
        }
    }

    static func removeState() {
        removeState(atPath: stateURL.path)
    }

    // MARK: recovery

    /// A previous run that died before its watchdog could help: turn back on anything its state file still lists.
    static func recoverLeftovers() {
        let ids = readState()
        guard !ids.isEmpty else { return }
        let missing = ids.filter { !onlineDisplays().contains($0) }
        if missing.isEmpty {
            removeState()
            return
        }
        let done = enable(missing, option: .forSession)
        let remaining = missing.filter { !done.contains($0) }
        if remaining.isEmpty {
            removeState()
            plog("displays: recovered \(missing) left off by an earlier run")
        } else {
            _ = writeState(remaining)
            plog("displays: could not recover \(remaining) left off by an earlier run")
        }
    }

    /// The `--pocket-display-watchdog <parentPID> <state path>` process: waits for Pocket XR to end, then turns any
    /// displays still listed in its state file back on.
    static func runWatchdog(parentPID: Int32, statePath: String) -> Int32 {
        while kill(parentPID, 0) == 0 { usleep(250_000) }
        let ids = readState(atPath: statePath)
        guard !ids.isEmpty else { return 0 }
        var remaining = Set(ids)
        for _ in 0..<5 {
            let done = enable(Array(remaining).sorted(), option: .forSession)
            remaining.subtract(done)
            if remaining.isEmpty { break }
            usleep(500_000)
        }
        if remaining.isEmpty {
            removeState(atPath: statePath)
            plog("display watchdog: Pocket XR ended while its screens were off; turned \(ids) back on")
            return 0
        }
        _ = writeState(Array(remaining).sorted(), to: URL(fileURLWithPath: statePath))
        plog("display watchdog: Pocket XR ended while its screens were off; could not turn \(remaining.sorted()) back on")
        return 1
    }

    static func onlineDisplays() -> [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var n: UInt32 = 0
        CGGetOnlineDisplayList(32, &ids, &n)
        return Array(ids.prefix(Int(n)))
    }
}
