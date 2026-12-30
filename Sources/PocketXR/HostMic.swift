import Foundation
import AudioToolbox
import CoreAudio
import AVFoundation
import os
import PocketXRCore

/// The voice from the phone's (or the glasses') microphone, for this Mac's apps: Opus packets from the control stream
/// (MicWire), decoded by macOS and played into a virtual microphone, which an app then picks as its microphone.
/// A test: the virtual microphone is BlackHole (existential.audio), which the user installs; Pocket XR has none yet.
/// The sound device is open only while voice arrives. One for all hosts, as this Mac has one microphone.
final class HostMic: @unchecked Sendable {
    static let shared = HostMic()

    private let queue = DispatchQueue(label: "host-mic", qos: .userInteractive)
    private var owner = MicOwner()
    private var decoder: AudioConverterRef?
    private var unit: AudioUnit?
    private var device: AudioDeviceID = 0
    private var nextTry = 0.0
    private var lastPacket = 0.0
    private var timer: DispatchSourceTimer?
    private var lastStats = 0.0
    private(set) var packets = 0, undecoded = 0
    private var peak: Float = 0
    /// Shared with the sound card's thread.
    private var lock = os_unfair_lock()
    private var buffer = MicBuffer()

    private static func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }

    // MARK: From the hosts

    /// A microphone message's payload, from host [host]'s control stream.
    func received(_ payload: [UInt8], host: Int) {
        guard let p = MicWire.parse(payload) else { return }
        queue.async { [self] in
            let t = Self.now()
            let turn = owner.takes(host, now: t)
            guard turn.yes else { return }
            if turn.changed {
                plog("host \(host): the phone's microphone is on")
                reset()
            }
            lastPacket = t
            if unit == nil, t >= nextTry {
                nextTry = t + 5
                open()
            }
            take(p.seq, p.opus)
        }
    }

    /// Host [host]'s stream ended.
    func ended(host: Int) {
        queue.async { [self] in owner.gone(host) }
    }

    private func reset() {
        os_unfair_lock_lock(&lock)
        buffer = MicBuffer()
        os_unfair_lock_unlock(&lock)
        if let d = decoder { AudioConverterReset(d) }
    }

    private func take(_ seq: UInt16, _ opus: [UInt8]) {
        os_unfair_lock_lock(&lock)
        let wanted = buffer.wants(seq)
        os_unfair_lock_unlock(&lock)
        guard wanted, let pcm = decode(opus) else { return }
        packets += 1
        for s in pcm where abs(s) > peak { peak = abs(s) }
        os_unfair_lock_lock(&lock)
        buffer.push(seq, pcm)
        os_unfair_lock_unlock(&lock)
    }

    // MARK: Opus

    private var packet = [UInt8]()
    private let packetBytes = UnsafeMutablePointer<UInt8>.allocate(capacity: MicWire.maxOpus)
    private let packetDesc = UnsafeMutablePointer<AudioStreamPacketDescription>.allocate(capacity: 1)
    private var packetLen = 0
    private var given = true

    private func decode(_ opus: [UInt8]) -> [Float]? {
        if decoder == nil {
            var from = AudioStreamBasicDescription(mSampleRate: Double(MicWire.rate), mFormatID: kAudioFormatOpus, mFormatFlags: 0, mBytesPerPacket: 0,
                                                   mFramesPerPacket: UInt32(MicWire.frame), mBytesPerFrame: 0, mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0)
            var to = Self.pcm(channels: 1)
            let r = AudioConverterNew(&from, &to, &decoder)
            if r != noErr || decoder == nil {
                if undecoded == 0 { plog("host: microphone: no Opus decoder (\(r))") }
                undecoded += 1
                decoder = nil
                return nil
            }
        }
        guard let decoder, opus.count <= MicWire.maxOpus else { return nil }
        packetBytes.update(from: opus, count: opus.count)
        packetLen = opus.count
        given = false
        var out = [Float](repeating: 0, count: MicWire.frame)
        var frames = UInt32(MicWire.frame)
        let r = out.withUnsafeMutableBytes { raw -> OSStatus in
            var abl = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(raw.count), mData: raw.baseAddress))
            return AudioConverterFillComplexBuffer(decoder, { _, ioN, ioData, desc, user in
                let me = Unmanaged<HostMic>.fromOpaque(user!).takeUnretainedValue()
                if me.given { ioN.pointee = 0; return 1 } // no more for now
                me.given = true
                ioN.pointee = 1
                ioData.pointee.mNumberBuffers = 1
                ioData.pointee.mBuffers = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(me.packetLen), mData: UnsafeMutableRawPointer(me.packetBytes))
                me.packetDesc.pointee = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(me.packetLen))
                desc?.pointee = me.packetDesc
                return noErr
            }, Unmanaged.passUnretained(self).toOpaque(), &frames, &abl, nil)
        }
        guard r == noErr || r == 1, frames > 0 else {
            if undecoded == 0 { plog("host: microphone: a packet did not decode (\(r), \(frames) samples)") }
            undecoded += 1
            return nil
        }
        return Array(out[0..<Int(frames)])
    }

    private static func pcm(channels: UInt32) -> AudioStreamBasicDescription {
        AudioStreamBasicDescription(mSampleRate: Double(MicWire.rate), mFormatID: kAudioFormatLinearPCM,
                                    mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved,
                                    mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: channels, mBitsPerChannel: 32, mReserved: 0)
    }

    // MARK: The virtual microphone

    /// The virtual microphone's device, nil when none is installed.
    static func find() -> (id: AudioDeviceID, uid: String)? {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr, size > 0 else { return nil }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else { return nil }
        let outs: [(AudioDeviceID, String)] = ids.prefix(Int(size) / MemoryLayout<AudioDeviceID>.size).compactMap { id in
            var s = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
            var n: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &s, 0, nil, &n) == noErr, n > 0 else { return nil }
            var u = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var uid: Unmanaged<CFString>?
            var len = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &u, 0, nil, &len, &uid) == noErr, let uid else { return nil }
            return (id, uid.takeRetainedValue() as String)
        }
        guard let i = MicDevice.pick(outs.map(\.1)) else { return nil }
        return outs[i]
    }

    /// What serverinfo tells a paired phone (MicWire.tag).
    static var offer: String { find() == nil ? MicWire.noDevice : MicWire.ready }

    private func open() {
        guard let d = Self.find() else {
            plog("host: microphone: no BlackHole on this Mac, so the phone's voice goes nowhere")
            return
        }
        var desc = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_HALOutput,
                                             componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard let c = AudioComponentFindNext(nil, &desc) else { return }
        var made: AudioUnit?
        guard AudioComponentInstanceNew(c, &made) == noErr, let u = made else { return }
        var id = d.id
        var format = Self.pcm(channels: 2)
        var cb = AURenderCallbackStruct(inputProc: { user, _, _, _, frames, data in
            guard let data else { return noErr }
            let me = Unmanaged<HostMic>.fromOpaque(user).takeUnretainedValue()
            let list = UnsafeMutableAudioBufferListPointer(data)
            guard let first = list.first?.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            os_unfair_lock_lock(&me.lock)
            me.buffer.pull(first, Int(frames))
            os_unfair_lock_unlock(&me.lock)
            for b in list.dropFirst() { b.mData?.copyMemory(from: first, byteCount: Int(frames) * 4) }
            return noErr
        }, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
        let steps: [(String, OSStatus)] = [
            ("device", AudioUnitSetProperty(u, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))),
            ("format", AudioUnitSetProperty(u, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &format, UInt32(MemoryLayout<AudioStreamBasicDescription>.size))),
            ("callback", AudioUnitSetProperty(u, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &cb, UInt32(MemoryLayout<AURenderCallbackStruct>.size))),
            ("initialise", AudioUnitInitialize(u)),
            ("start", AudioOutputUnitStart(u)),
        ]
        if let bad = steps.first(where: { $0.1 != noErr }) {
            plog("host: microphone: \(d.uid) did not open (\(bad.0) \(bad.1))")
            AudioOutputUnitStop(u)
            AudioUnitUninitialize(u)
            AudioComponentInstanceDispose(u)
            return
        }
        unit = u
        device = d.id
        lastStats = Self.now()
        plog("host: microphone: playing the phone's voice into \(d.uid)")
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 1, repeating: 1)
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    /// Once a second: the numbers every 10 s, and the device closed when no voice has come for 3 s.
    private func tick() {
        let t = Self.now()
        if t - lastPacket > 3 {
            stats()
            plog("host: microphone: no voice for 3 s, closing the device")
            close()
        } else if t - lastStats >= 10 {
            lastStats = t
            stats()
        }
    }

    private func stats() {
        os_unfair_lock_lock(&lock)
        let b = (lost: buffer.lost, late: buffer.late, dry: buffer.ranDry, skipped: buffer.skipped, held: buffer.held)
        os_unfair_lock_unlock(&lock)
        plog(String(format: "host: microphone: %ld packets, loudest %.3f, %ld lost, %ld late, ran dry %ld times, %ld ms skipped, %ld ms waiting, %ld not decoded",
                    packets, peak, b.lost, b.late, b.dry, b.skipped / 48, b.held / 48, undecoded))
        peak = 0
    }

    private func close() {
        timer?.cancel()
        timer = nil
        if let u = unit {
            AudioOutputUnitStop(u)
            AudioUnitUninitialize(u)
            AudioComponentInstanceDispose(u)
        }
        unit = nil
        nextTry = 0
    }

    // MARK: Test

    /// PocketXR --host-mic-test FILE [--loop]: the Opus packets in FILE (each a two byte length, low first, then the
    /// packet; a 440 Hz tone from libopus, as the phone encodes) decoded and measured, no device needed. With --loop
    /// they are also played into BlackHole as a phone's would be, and what an app hears from it is measured.
    static func test(file: String, loop: Bool) -> Int32 {
        guard let d = FileManager.default.contents(atPath: file) else { print("no file \(file)"); return 2 }
        let bytes = [UInt8](d)
        var packets = [[UInt8]](), i = 0
        while i + 2 <= bytes.count {
            let n = Int(bytes[i]) | Int(bytes[i + 1]) << 8
            guard n > 0, i + 2 + n <= bytes.count else { break }
            packets.append(Array(bytes[(i + 2)..<(i + 2 + n)]))
            i += 2 + n
        }
        let mic = HostMic()
        let pcm = packets.flatMap { mic.decode($0) ?? [] }
        // The first packet comes out short: macOS leaves out the codec's own delay (120 samples, seen on GitHub's Macs).
        let decoded = pcm.count > (packets.count - 1) * MicWire.frame && isTone(Array(pcm.dropFirst(pcm.count / 4)), "decoded")
        print("\(packets.count) packets, \(pcm.count) samples: \(decoded ? "ok" : "FAILED")")
        guard loop else { return decoded ? 0 : 1 }
        guard let found = find() else { print("no BlackHole: FAILED"); return 1 }
        let engine = AVAudioEngine()
        var id = found.id
        guard let inUnit = engine.inputNode.audioUnit,
              AudioUnitSetProperty(inUnit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, 4) == noErr else {
            print("could not listen to \(found.uid): FAILED"); return 1
        }
        let gather = NSLock()
        var heard = [Float]()
        let format = engine.inputNode.inputFormat(forBus: 0)
        print("listening to \(found.uid): \(format)")
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: format) { b, _ in
            guard let c = b.floatChannelData else { return }
            gather.lock(); heard += UnsafeBufferPointer(start: c[0], count: Int(b.frameLength)); gather.unlock()
        }
        do { try engine.start() } catch { print("listening: \(error): FAILED"); return 1 }
        // By the clock, as a phone sends: GitHub's Macs can sleep five times longer than asked, and packets sent late
        // only show that the buffer runs dry.
        let start = now()
        var n = 0
        while n < 400 {
            while n < 400, now() - start >= Double(n) * 0.02 {
                shared.received([UInt8(n & 0xFF), UInt8(n >> 8)] + packets[n % packets.count], host: 1)
                n += 1
            }
            Thread.sleep(forTimeInterval: 0.005)
        }
        engine.stop()
        gather.lock(); let all = heard; gather.unlock()
        shared.queue.sync { shared.stats() }
        // Half a second of whole tone somewhere: that is the voice coming through. A slow machine leaves gaps elsewhere.
        let half = Int(format.sampleRate / 2)
        print("heard \(all.count) samples from \(found.uid)")
        let ok = stride(from: 0, to: max(all.count - half, 0), by: half / 2).contains {
            isTone(Array(all[$0..<($0 + half)]), "at \(Double($0) / format.sampleRate) s", rate: format.sampleRate)
        }
        print("loop: \(ok ? "ok" : "FAILED")")
        return decoded && ok ? 0 : 1
    }

    /// Whether [s] is about a 440 Hz tone: loud enough, and crossing zero about 880 times a second.
    private static func isTone(_ s: [Float], _ what: String, rate: Double = Double(MicWire.rate)) -> Bool {
        guard s.count > 1000 else { print("\(what): only \(s.count) samples"); return false }
        let loud = s.map { abs($0) }.max() ?? 0
        var crossings = 0
        for i in 1..<s.count where (s[i - 1] < 0) != (s[i] < 0) { crossings += 1 }
        let hz = Double(crossings) / 2 / (Double(s.count) / rate)
        print(String(format: "%@: %ld samples, loudest %.3f, about %.0f Hz", what, s.count, loud, hz))
        return loud > 0.1 && abs(hz - 440) < 25
    }
}
