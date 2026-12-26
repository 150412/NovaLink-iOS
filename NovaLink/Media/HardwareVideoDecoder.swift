import Foundation
import AVFoundation
import CoreMedia
import VideoToolbox

/// Hardware-accelerated 120Hz H.264 / HEVC Annex-B Video Renderer for iOS.
/// Parses Annex-B NAL units, builds CMVideoFormatDescription from SPS/PPS(/VPS),
/// converts to length-prefixed AVCC/HVCC CMSampleBuffer, and submits directly to
/// AVSampleBufferDisplayLayer for zero-copy Metal/VideoToolbox hardware decoding!
public final class HardwareVideoDecoder {
    public private(set) var isHevc: Bool = true
    public var onRequestKeyframe: (() -> Void)?
    private weak var displayLayer: AVSampleBufferDisplayLayer?
    private var formatDesc: CMVideoFormatDescription?

    private var cachedVps: Data?
    private var cachedSps: Data?
    private var cachedPps: Data?
    private var needsSyncFrame: Bool = true
    private let lock = NSLock()

    public init(displayLayer: AVSampleBufferDisplayLayer) {
        self.displayLayer = displayLayer
    }

    public func configure(codec: String) {
        lock.lock()
        isHevc = codec.lowercased().contains("hevc") || codec.lowercased().contains("265")
        formatDesc = nil
        cachedVps = nil
        cachedSps = nil
        cachedPps = nil
        needsSyncFrame = true
        lock.unlock()

        DispatchQueue.main.async { [weak self] in
            self?.displayLayer?.flush()
        }
    }

    private static func trimTrailingZeroPadding(_ nalu: Data) -> Data {
        var end = nalu.endIndex
        let minEnd = nalu.index(after: nalu.startIndex)
        while end > minEnd && nalu[nalu.index(before: end)] == 0 {
            end = nalu.index(before: end)
        }
        return end == nalu.endIndex ? nalu : Data(nalu[nalu.startIndex..<end])
    }

    public func decodeAnnexBFrame(_ annexB: Data, ptsUs: Int64, isKey: Bool) {
        let nalus = splitAnnexBNalus(annexB)
        guard !nalus.isEmpty else { return }

        lock.lock()
        let hevc = isHevc
        var paramsUpdated = false
        var sliceNalus: [Data] = []
        sliceNalus.reserveCapacity(nalus.count)

        for nalu in nalus where !nalu.isEmpty {
            let firstByte = nalu[nalu.startIndex]
            if hevc {
                let nalType = (firstByte >> 1) & 0x3F
                switch nalType {
                case 32: // VPS
                    let clean = Self.trimTrailingZeroPadding(nalu)
                    if cachedVps != clean { cachedVps = clean; paramsUpdated = true }
                case 33: // SPS
                    let clean = Self.trimTrailingZeroPadding(nalu)
                    if cachedSps != clean { cachedSps = clean; paramsUpdated = true }
                case 34: // PPS
                    let clean = Self.trimTrailingZeroPadding(nalu)
                    if cachedPps != clean { cachedPps = clean; paramsUpdated = true }
                case 35, 38, 39, 40: // AUD, Filler, Prefix/Suffix SEI
                    break
                default:
                    sliceNalus.append(nalu)
                }
            } else {
                let nalType = firstByte & 0x1F
                switch nalType {
                case 7: // SPS
                    let clean = Self.trimTrailingZeroPadding(nalu)
                    if cachedSps != clean { cachedSps = clean; paramsUpdated = true }
                case 8: // PPS
                    let clean = Self.trimTrailingZeroPadding(nalu)
                    if cachedPps != clean { cachedPps = clean; paramsUpdated = true }
                case 6, 9, 12: // SEI, AUD, Filler
                    break
                default:
                    sliceNalus.append(nalu)
                }
            }
        }

        if paramsUpdated || formatDesc == nil {
            rebuildFormatDescriptionLocked(hevc: hevc)
        }
        if needsSyncFrame && !isKey {
            lock.unlock()
            onRequestKeyframe?()
            return
        }
        guard let fmt = formatDesc, !sliceNalus.isEmpty else {
            lock.unlock()
            if !isKey { onRequestKeyframe?() }
            return
        }
        if isKey { needsSyncFrame = false }
        lock.unlock()

        // Convert slices to 4-byte Big-Endian length-prefixed AVCC / HVCC block
        var totalLen = 0
        for n in sliceNalus { totalLen += 4 + n.count }
        var avcc = Data(capacity: totalLen)
        for n in sliceNalus {
            UltraLinkProtocol.appendUInt32BE(&avcc, UInt32(n.count))
            avcc.append(n)
        }

        enqueueToDisplayLayer(avccData: avcc, formatDesc: fmt, ptsUs: ptsUs, isKey: isKey)
    }

    public func flush() {
        DispatchQueue.main.async { [weak self] in
            self?.displayLayer?.flushAndRemoveImage()
        }
    }

    private func rebuildFormatDescriptionLocked(hevc: Bool) {
        if hevc {
            guard let vps = cachedVps, let sps = cachedSps, let pps = cachedPps else { return }
            let paramSets = [vps, sps, pps]
            var desc: CMVideoFormatDescription?
            let status: OSStatus = vps.withUnsafeBytes { vPtr in
                sps.withUnsafeBytes { sPtr in
                    pps.withUnsafeBytes { pPtr in
                        guard let vb = vPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                              let sb = sPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                              let pb = pPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                            return OSStatus(-1)
                        }
                        let pointers: [UnsafePointer<UInt8>] = [vb, sb, pb]
                        let sizes: [Int] = [paramSets[0].count, paramSets[1].count, paramSets[2].count]
                        return CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                            allocator: kCFAllocatorDefault,
                            parameterSetCount: 3,
                            parameterSetPointers: pointers,
                            parameterSetSizes: sizes,
                            nalUnitHeaderLength: 4,
                            extensions: nil,
                            formatDescriptionOut: &desc
                        )
                    }
                }
            }
            if status == noErr, let created = desc {
                formatDesc = created
            }
        } else {
            guard let sps = cachedSps, let pps = cachedPps else { return }
            var desc: CMVideoFormatDescription?
            let status: OSStatus = sps.withUnsafeBytes { sPtr in
                pps.withUnsafeBytes { pPtr in
                    guard let sb = sPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                          let pb = pPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                        return OSStatus(-1)
                    }
                    let pointers: [UnsafePointer<UInt8>] = [sb, pb]
                    let sizes: [Int] = [sps.count, pps.count]
                    return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                        allocator: kCFAllocatorDefault,
                        parameterSetCount: 2,
                        parameterSetPointers: pointers,
                        parameterSetSizes: sizes,
                        nalUnitHeaderLength: 4,
                        formatDescriptionOut: &desc
                    )
                }
            }
            if status == noErr, let created = desc {
                formatDesc = created
            }
        }
    }

    private func enqueueToDisplayLayer(avccData: Data, formatDesc: CMVideoFormatDescription, ptsUs: Int64, isKey: Bool) {
        var blockBuffer: CMBlockBuffer?
        let len = avccData.count
        var status = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: len,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: len,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard status == kCMBlockBufferNoErr, let bb = blockBuffer else { return }

        status = avccData.withUnsafeBytes { raw in
            guard let ptr = raw.baseAddress else { return OSStatus(-1) }
            return CMBlockBufferReplaceDataBytes(with: ptr, blockBuffer: bb, offsetIntoDestination: 0, dataLength: len)
        }
        guard status == kCMBlockBufferNoErr else { return }

        var sampleBuffer: CMSampleBuffer?
        var sampleSize = len
        var timing = CMSampleTimingInfo(
            duration: CMTime.invalid,
            presentationTimeStamp: CMTime(value: ptsUs, timescale: 1_000_000),
            decodeTimeStamp: CMTime.invalid
        )
        status = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: bb,
            formatDescription: formatDesc,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &sampleSize,
            sampleBufferOut: &sampleBuffer
        )
        guard status == noErr, let sb = sampleBuffer else { return }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true) {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            // Render immediately with ZERO artificial CoreMedia buffering for ultra-low-latency 120Hz gaming!
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
            if !isKey {
                CFDictionarySetValue(
                    dict,
                    Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque(),
                    Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
                )
            }
        }

        DispatchQueue.main.async { [weak self] in
            guard let self = self, let layer = self.displayLayer else { return }
            if layer.status == .failed {
                layer.flush()
                if !isKey {
                    self.lock.lock()
                    self.needsSyncFrame = true
                    self.lock.unlock()
                    self.onRequestKeyframe?()
                    return
                }
            }
            if layer.isReadyForMoreMediaData {
                layer.enqueue(sb)
            } else if isKey {
                layer.flush()
                layer.enqueue(sb)
            } else {
                // Dropping a P-frame breaks reference chain on 5-min GOP; gate until next fast IDR!
                self.lock.lock()
                self.needsSyncFrame = true
                self.lock.unlock()
                self.onRequestKeyframe?()
            }
        }
    }

    private func splitAnnexBNalus(_ data: Data) -> [Data] {
        let count = data.count
        guard count >= 4 else { return [] }
        var nalus: [Data] = []
        data.withUnsafeBytes { raw in
            guard let bytes = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            var i = 0
            var naluStart = -1

            while i < count {
                var scLen = 0
                if i + 3 < count && bytes[i] == 0 && bytes[i + 1] == 0 && bytes[i + 2] == 0 && bytes[i + 3] == 1 {
                    scLen = 4
                } else if i + 2 < count && bytes[i] == 0 && bytes[i + 1] == 0 && bytes[i + 2] == 1 {
                    scLen = 3
                }

                if scLen > 0 {
                    if naluStart >= 0 && i > naluStart {
                        nalus.append(Data(bytes: bytes.advanced(by: naluStart), count: i - naluStart))
                    }
                    i += scLen
                    naluStart = i
                } else {
                    i += 1
                }
            }
            if naluStart >= 0 && naluStart < count {
                nalus.append(Data(bytes: bytes.advanced(by: naluStart), count: count - naluStart))
            }
        }
        return nalus
    }
}
