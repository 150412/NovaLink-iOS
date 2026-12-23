import Foundation
import AVFoundation

/// Ultra-low-latency 48kHz stereo PCM audio engine for iOS.
/// Supports both NovaLink Hi-Fi lossless PCM (0x01 header) and 4:1 IMA-ADPCM blocks.
public final class AudioStreamPlayer {
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let format: AVAudioFormat
    private let lock = NSLock()
    private var running = false
    private var pendingBuffers = 0

    public init() {
        self.format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: false)!
    }

    public func start() {
        lock.lock()
        if running {
            lock.unlock()
            return
        }
        running = true
        lock.unlock()

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setPreferredSampleRate(48_000)
            try session.setPreferredIOBufferDuration(0.005)
            try session.setActive(true)

            engine.attach(playerNode)
            engine.connect(playerNode, to: engine.mainMixerNode, format: format)
            try engine.start()
            playerNode.play()
        } catch {
            lock.lock()
            running = false
            lock.unlock()
        }
    }

    public func enqueueAudioPayload(_ payload: Data) {
        guard payload.count >= 5 else { return }
        lock.lock()
        let isLive = running
        let queued = pendingBuffers
        lock.unlock()
        guard isLive, queued < 8 else { return }

        let pcmInt16: [Int16]
        if payload[payload.startIndex] == 0x01 {
            // Hi-Fi 48kHz 16-bit LE stereo lossless PCM
            let raw = payload.dropFirst()
            let sampleCount = raw.count / 2
            guard sampleCount >= 2 else { return }
            var arr = [Int16](repeating: 0, count: sampleCount)
            raw.withUnsafeBytes { ptr in
                guard let base = ptr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                for i in 0..<sampleCount {
                    let lo = UInt16(base[i * 2])
                    let hi = UInt16(base[i * 2 + 1])
                    arr[i] = Int16(bitPattern: lo | (hi << 8))
                }
            }
            pcmInt16 = arr
        } else {
            pcmInt16 = ImaAdpcmCodec.decodeStereoBlock(payload)
        }

        let frames = pcmInt16.count / 2
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        guard let chL = buffer.floatChannelData?[0], let chR = buffer.floatChannelData?[1] else { return }

        let scale: Float = 1.0 / 32768.0
        for i in 0..<frames {
            chL[i] = Float(pcmInt16[i * 2]) * scale
            chR[i] = Float(pcmInt16[i * 2 + 1]) * scale
        }

        lock.lock()
        pendingBuffers += 1
        lock.unlock()

        playerNode.scheduleBuffer(buffer) { [weak self] in
            guard let self = self else { return }
            self.lock.lock()
            self.pendingBuffers = max(0, self.pendingBuffers - 1)
            self.lock.unlock()
        }
    }

    public func stop() {
        lock.lock()
        let wasRunning = running
        running = false
        pendingBuffers = 0
        lock.unlock()
        guard wasRunning else { return }

        playerNode.stop()
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
