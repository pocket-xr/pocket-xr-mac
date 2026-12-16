import Foundation
import PocketXRCore

/// Feeds every fused head sample to HeadNods while "Nod to recentre" is on. Samples come on the motion reader's
/// thread; [onNod] is called on the main thread when a quick nod has been made and the head has settled.
final class NodReader: @unchecked Sendable {
    private let lock = NSLock()
    private var detector = HeadNods()
    private var on = true
    var onNod: (@MainActor () -> Void)?

    /// Switched from the main thread; turning it on starts with a fresh detector.
    var enabled: Bool {
        get { lock.lock(); defer { lock.unlock() }; return on }
        set {
            lock.lock()
            if newValue != on { detector.reset() }
            on = newValue
            lock.unlock()
        }
    }

    /// A new stream of samples (the glasses came, or tracking started again): forget the old one.
    func restart() {
        lock.lock()
        detector.reset()
        lock.unlock()
    }

    /// The least peak pitch speed a nod needs, degrees a second (HeadNods.speedRange). Set from the main thread.
    func setSpeed(_ degS: Double) {
        lock.lock()
        detector.setSpeed(degS)
        lock.unlock()
    }

    /// One fused head sample: its rate is already in head axes (x right, y up, z back), in rad/s, with the learnt gyro
    /// bias taken out.
    func feed(_ s: HeadSample) {
        lock.lock()
        guard on else { lock.unlock(); return }
        let fired = detector.feed(t: s.hostTime, gyro: s.rate)
        let lines = detector.takeLog()
        lock.unlock()
        for line in lines { plog(line) }
        guard fired, let call = onNod else { return }
        DispatchQueue.main.async { MainActor.assumeIsolated { call() } }
    }
}
