import Foundation
import CryptoKit

/// Bit-exact Swift counterpart of Windows UltraLinkProtocol.cs and Android UltraLinkProtocol.java.
public enum UltraLinkProtocol {
    public static let defaultUdpPort: UInt16 = 47996
    public static let defaultRelayPort: UInt16 = 47997
    public static let maxVideoPayload: Int = 1160
    public static let maxReliablePayload: Int = 1150

    // 4-byte ASCII Big-Endian Magic Headers
    public static let magicPunch: UInt32     = 0x4D37504E // "M7PN"
    public static let magicPunchAck: UInt32  = 0x4D375041 // "M7PA"
    public static let magicKeepalive: UInt32 = 0x4D374B41 // "M7KA"
    public static let magicKaAck: UInt32     = 0x4D374B52 // "M7KR"
    public static let magicRelay: UInt32     = 0x4D37524C // "M7RL"
    public static let magicRelCtrl: UInt32   = 0x4D375243 // "M7RC"
    public static let magicRelAck: UInt32    = 0x4D375241 // "M7RA"
    public static let magicInput: UInt32     = 0x4D37494E // "M7IN"
    public static let magicVideo: UInt32     = 0x4D375644 // "M7VD"
    public static let magicFec: UInt32       = 0x4D374643 // "M7FC"
    public static let magicNack: UInt32      = 0x4D374E4B // "M7NK"
    public static let magicIdr: UInt32       = 0x4D374944 // "M7ID"
    public static let magicAudio: UInt32     = 0x4D374155 // "M7AU"

    // Reliable control message types inside M7RC
    public static let msgHello: UInt8       = 0x01
    public static let msgWelcome: UInt8     = 0x02
    public static let msgInputRel: UInt8    = 0x05
    public static let msgReqIdr: UInt8      = 0x06
    public static let msgReconfig: UInt8    = 0x07
    public static let msgDisplayInfo: UInt8 = 0x08
    public static let msgRpcReq: UInt8      = 0x10
    public static let msgRpcResp: UInt8     = 0x11
    public static let msgClose: UInt8       = 0x1F

    // Input subtypes (iOS -> Windows PC NativeStreamHost)
    public static let inAbsMouse: UInt8        = 1
    public static let inRelMouse: UInt8        = 2
    public static let inMouseBtn: UInt8        = 3
    public static let inMouseScroll: UInt8     = 4
    public static let inKey: UInt8             = 5
    public static let inUnicode: UInt8         = 6
    public static let inReleaseAll: UInt8      = 7
    public static let inTouch: UInt8           = 8
    public static let inTrackpadGesture: UInt8 = 9
    public static let inTrackpadMove: UInt8    = 10

    // MARK: - Big-Endian Wire Helpers

    @inline(__always)
    public static func readUInt16BE(_ data: Data, at offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else { return 0 }
        let b0 = UInt16(data[data.startIndex + offset])
        let b1 = UInt16(data[data.startIndex + offset + 1])
        return (b0 << 8) | b1
    }

    @inline(__always)
    public static func readUInt32BE(_ data: Data, at offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        let s = data.startIndex + offset
        return (UInt32(data[s]) << 24)
            | (UInt32(data[s + 1]) << 16)
            | (UInt32(data[s + 2]) << 8)
            | UInt32(data[s + 3])
    }

    @inline(__always)
    public static func readInt64BE(_ data: Data, at offset: Int) -> Int64 {
        Int64(bitPattern: readUInt64BE(data, at: offset))
    }

    @inline(__always)
    public static func readUInt64BE(_ data: Data, at offset: Int) -> UInt64 {
        guard offset >= 0, offset + 8 <= data.count else { return 0 }
        let s = data.startIndex + offset
        var v: UInt64 = 0
        for i in 0..<8 {
            v = (v << 8) | UInt64(data[s + i])
        }
        return v
    }

    public static func appendUInt16BE(_ out: inout Data, _ v: UInt16) {
        out.append(UInt8((v >> 8) & 0xFF))
        out.append(UInt8(v & 0xFF))
    }

    public static func appendInt16BE(_ out: inout Data, _ v: Int16) {
        appendUInt16BE(&out, UInt16(bitPattern: v))
    }

    public static func appendUInt32BE(_ out: inout Data, _ v: UInt32) {
        out.append(UInt8((v >> 24) & 0xFF))
        out.append(UInt8((v >> 16) & 0xFF))
        out.append(UInt8((v >> 8) & 0xFF))
        out.append(UInt8(v & 0xFF))
    }

    public static func appendUInt64BE(_ out: inout Data, _ v: UInt64) {
        for shift in stride(from: 56, through: 0, by: -8) {
            out.append(UInt8((v >> shift) & 0xFF))
        }
    }

    public static func appendInt64BE(_ out: inout Data, _ v: Int64) {
        appendUInt64BE(&out, UInt64(bitPattern: v))
    }

    // MARK: - Packet Builders

    public static func buildPunchPacket(isAck: Bool, sessionNonce: UInt64, timestampMs: Int64, candidateTag: UInt32) -> Data {
        var pkt = Data(capacity: 24)
        appendUInt32BE(&pkt, isAck ? magicPunchAck : magicPunch)
        appendUInt64BE(&pkt, sessionNonce)
        appendInt64BE(&pkt, timestampMs)
        appendUInt32BE(&pkt, candidateTag)
        return pkt
    }

    public static func buildKeepalivePacket(connId: UInt32, timestampMs: Int64, measuredRttMs: Int, need3dCursorProbe: Bool = false) -> Data {
        var pkt = Data(capacity: 21)
        appendUInt32BE(&pkt, magicKeepalive)
        appendUInt32BE(&pkt, connId)
        appendInt64BE(&pkt, timestampMs)
        let clampedRtt = UInt32(max(1, min(4999, measuredRttMs)))
        appendUInt32BE(&pkt, clampedRtt)
        pkt.append(need3dCursorProbe ? 1 : 0)
        return pkt
    }

    public static func wrapRelayPacket(roomHash16: Data, inner: Data) -> Data {
        var pkt = Data(capacity: 20 + inner.count)
        appendUInt32BE(&pkt, magicRelay)
        if roomHash16.count >= 16 {
            pkt.append(roomHash16.prefix(16))
        } else {
            pkt.append(roomHash16)
            pkt.append(Data(repeating: 0, count: 16 - roomHash16.count))
        }
        pkt.append(inner)
        return pkt
    }

    public static func computeRelayRoomHash(sessionNonce: UInt64, token: String = "") -> Data {
        let hex = String(format: "%016llx", sessionNonce)
        let raw = "ms7-relay:\(hex):\(token)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return Data(digest.prefix(16))
    }

    public static func nowEpochMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000.0)
    }
}

// MARK: - AES-256-GCM Signaling Crypto (Bit-Exact with C# & Java)

public enum SignalingCrypto {
    public static func deriveDeviceTopic(_ deviceId: String) -> String {
        let clean = deviceId.filter(\.isNumber)
        let hash = SHA256.hash(data: Data("ms7-dev-t:\(clean)".utf8))
        let hex = hash.map { String(format: "%02x", $0) }.joined()
        return "ms7/d/\(hex.prefix(16))"
    }

    public static func deriveDeviceKey(_ deviceId: String) -> SymmetricKey {
        let clean = deviceId.filter(\.isNumber)
        let hash = SHA256.hash(data: Data("ms7-dev-k:\(clean)".utf8))
        return SymmetricKey(data: Data(hash))
    }

    /// Wire format: Base64([12B nonce][ciphertext][16B GCM tag])
    public static func encryptBase64(key: SymmetricKey, plaintextJson: String) -> String? {
        guard let plain = plaintextJson.data(using: .utf8) else { return nil }
        do {
            let sealed = try AES.GCM.seal(plain, using: key)
            guard let combined = sealed.combined else { return nil }
            return combined.base64EncodedString()
        } catch {
            return nil
        }
    }

    public static func decryptBase64(key: SymmetricKey, base64Payload: String) -> String? {
        guard let combined = Data(base64Encoded: base64Payload.trimmingCharacters(in: .whitespacesAndNewlines)),
              combined.count >= 28 else { return nil }
        do {
            let box = try AES.GCM.SealedBox(combined: combined)
            let plain = try AES.GCM.open(box, using: key)
            return String(data: plain, encoding: .utf8)
        } catch {
            return nil
        }
    }
}

// MARK: - RFC 5389 STUN Helper

public enum StunHelper {
    public static let domesticStunServers: [(host: String, port: UInt16)] = [
        ("stun.douyucdn.cn", 18000),
        ("stun.hitv.com", 3478),
        ("stun.chat.bilibili.com", 3478),
        ("stun.miwifi.com", 3478)
    ]

    public static func buildBindingRequest() -> (packet: Data, txId: Data) {
        var tx = Data(count: 12)
        for i in 0..<12 { tx[i] = UInt8.random(in: 0...255) }
        var req = Data(capacity: 20)
        req.append(contentsOf: [0x00, 0x01, 0x00, 0x00, 0x21, 0x12, 0xA4, 0x42])
        req.append(tx)
        return (req, tx)
    }

    public static func isStunResponse(_ data: Data) -> Bool {
        guard data.count >= 20 else { return false }
        let s = data.startIndex
        return data[s] == 0x01 && data[s + 1] == 0x01
            && data[s + 4] == 0x21 && data[s + 5] == 0x12
            && data[s + 6] == 0xA4 && data[s + 7] == 0x42
    }

    public static func parseMappedAddress(_ data: Data, expectedTxId: Data? = nil) -> (ip: String, port: UInt16)? {
        guard isStunResponse(data) else { return nil }
        if let expected = expectedTxId, expected.count == 12 {
            let rxTx = Data(data[(data.startIndex + 8)..<(data.startIndex + 20)])
            if rxTx != expected { return nil }
        }
        let msgLen = Int(UltraLinkProtocol.readUInt16BE(data, at: 2))
        let end = min(data.count, 20 + msgLen)
        var idx = 20
        var fallback: (String, UInt16)? = nil

        while idx + 4 <= end {
            let attrType = UltraLinkProtocol.readUInt16BE(data, at: idx)
            let attrLen = Int(UltraLinkProtocol.readUInt16BE(data, at: idx + 2))
            idx += 4
            if idx + attrLen > end { break }

            let s = data.startIndex + idx
            if attrType == 0x0020 && attrLen >= 8 { // XOR-MAPPED-ADDRESS
                let family = data[s + 1]
                let port = UltraLinkProtocol.readUInt16BE(data, at: idx + 2) ^ 0x2112
                if family == 1 {
                    let b0 = data[s + 4] ^ 0x21
                    let b1 = data[s + 5] ^ 0x12
                    let b2 = data[s + 6] ^ 0xA4
                    let b3 = data[s + 7] ^ 0x42
                    return ("\(b0).\(b1).\(b2).\(b3)", port)
                }
            } else if attrType == 0x0001 && attrLen >= 8 { // MAPPED-ADDRESS
                let family = data[s + 1]
                let port = UltraLinkProtocol.readUInt16BE(data, at: idx + 2)
                if family == 1 {
                    let ip = "\(data[s + 4]).\(data[s + 5]).\(data[s + 6]).\(data[s + 7])"
                    fallback = (ip, port)
                }
            }
            idx += (attrLen + 3) & ~3
        }
        return fallback
    }
}

// MARK: - 0-RTT XOR-FEC Single-Packet Recovery

public enum XorFecCodec {
    public static func recoverMissing(groupPackets: [Data?], parity: Data) -> Data? {
        guard parity.count >= 2 else { return nil }
        var missingIdx = -1
        for i in 0..<groupPackets.count {
            if groupPackets[i] == nil {
                if missingIdx >= 0 { return nil } // >1 missing
                missingIdx = i
            }
        }
        guard missingIdx >= 0 else { return nil }

        var acc = [UInt8](parity)
        for i in 0..<groupPackets.count where i != missingIdx {
            guard let pkt = groupPackets[i] else { continue }
            let len = pkt.count
            acc[0] ^= UInt8((len >> 8) & 0xFF)
            acc[1] ^= UInt8(len & 0xFF)
            let lim = min(len, acc.count - 2)
            pkt.withUnsafeBytes { raw in
                guard let ptr = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                for j in 0..<lim {
                    acc[2 + j] ^= ptr[j]
                }
            }
        }

        let recLen = (Int(acc[0]) << 8) | Int(acc[1])
        guard recLen >= 0 && recLen <= acc.count - 2 else { return nil }
        return Data(acc[2..<(2 + recLen)])
    }
}

// MARK: - Lightweight Reliable Ordered UDP Control/Input/RPC Channel (M7RC / M7RA)

public final class ReliableUdpChannel {
    private struct OutPacket {
        let seq: UInt32
        let rawBytes: Data
        var lastSentMs: Int64
        var retries: Int
    }

    private struct InFragment {
        let msgType: UInt8
        let fragIdx: UInt16
        let fragTotal: UInt16
        let payload: Data
    }

    private let connId: UInt32
    private let sendRaw: (Data) -> Void
    private let onMessage: (UInt8, Data) -> Void

    private let txLock = NSLock()
    private var unacked: [UInt32: OutPacket] = [:]
    private var nextTxSeq: UInt32 = 1

    private let rxLock = NSLock()
    private var rxBuf: [UInt32: InFragment] = [:]
    private var nextRxSeq: UInt32 = 1
    private var rxGapStartMs: Int64 = 0
    private var reassembly: [Data] = []
    private var reassemblyType: UInt8 = 0
    private var reassemblyTotal: Int = 0

    private var srttMs: Int = 30

    public init(connId: UInt32, sendRaw: @escaping (Data) -> Void, onMessage: @escaping (UInt8, Data) -> Void) {
        self.connId = connId
        self.sendRaw = sendRaw
        self.onMessage = onMessage
    }

    public func updateRtt(_ rttMs: Int) {
        guard rttMs > 0 else { return }
        txLock.lock()
        srttMs = max(4, min(400, (srttMs * 3 + rttMs) / 4))
        txLock.unlock()
    }

    public func sendMessage(type: UInt8, payload: Data) {
        let maxP = UltraLinkProtocol.maxReliablePayload
        let totalFrags = max(1, (payload.count + maxP - 1) / maxP)
        let now = UltraLinkProtocol.nowEpochMs()
        var toSend: [Data] = []
        toSend.reserveCapacity(totalFrags)

        txLock.lock()
        for f in 0..<totalFrags {
            let off = f * maxP
            let len = min(maxP, max(0, payload.count - off))
            let seq = nextTxSeq
            nextTxSeq &+= 1

            var pkt = Data(capacity: 19 + len)
            UltraLinkProtocol.appendUInt32BE(&pkt, UltraLinkProtocol.magicRelCtrl)
            UltraLinkProtocol.appendUInt32BE(&pkt, connId)
            UltraLinkProtocol.appendUInt32BE(&pkt, seq)
            pkt.append(type)
            UltraLinkProtocol.appendUInt16BE(&pkt, UInt16(f))
            UltraLinkProtocol.appendUInt16BE(&pkt, UInt16(totalFrags))
            UltraLinkProtocol.appendUInt16BE(&pkt, UInt16(len))
            if len > 0 {
                let start = payload.startIndex + off
                pkt.append(payload[start..<(start + len)])
            }
            unacked[seq] = OutPacket(seq: seq, rawBytes: pkt, lastSentMs: now, retries: 0)
            toSend.append(pkt)
        }
        txLock.unlock()

        for p in toSend {
            sendRaw(p)
        }
    }

    public func handleIncomingCtrl(_ pkt: Data) {
        guard pkt.count >= 19 else { return }
        let seq = UltraLinkProtocol.readUInt32BE(pkt, at: 8)
        let msgType = pkt[pkt.startIndex + 12]
        let fragIdx = UltraLinkProtocol.readUInt16BE(pkt, at: 13)
        let fragTotal = UltraLinkProtocol.readUInt16BE(pkt, at: 15)
        let len = Int(UltraLinkProtocol.readUInt16BE(pkt, at: 17))
        guard 19 + len <= pkt.count, fragTotal > 0, fragIdx < fragTotal else { return }

        var ready: [(UInt8, Data)] = []
        var ackSeq: UInt32 = 0
        var sackMask: UInt32 = 0

        rxLock.lock()
        if seq >= nextRxSeq && (seq &- nextRxSeq) < 512 && rxBuf.count < 512 && rxBuf[seq] == nil {
            let start = pkt.startIndex + 19
            let body = len > 0 ? Data(pkt[start..<(start + len)]) : Data()
            rxBuf[seq] = InFragment(msgType: msgType, fragIdx: fragIdx, fragTotal: fragTotal, payload: body)
        }

        func drainConsecutive() {
            while let frag = rxBuf.removeValue(forKey: nextRxSeq) {
                nextRxSeq &+= 1
                if frag.fragTotal == 1 {
                    ready.append((frag.msgType, frag.payload))
                } else {
                    if frag.fragIdx == 0 {
                        reassembly.removeAll(keepingCapacity: true)
                        reassemblyType = frag.msgType
                        reassemblyTotal = Int(frag.fragTotal)
                    }
                    if Int(frag.fragIdx) == reassembly.count && Int(frag.fragTotal) == reassemblyTotal {
                        reassembly.append(frag.payload)
                        if reassembly.count == reassemblyTotal {
                            var full = Data()
                            for part in reassembly { full.append(part) }
                            ready.append((reassemblyType, full))
                            reassembly.removeAll(keepingCapacity: true)
                            reassemblyTotal = 0
                        }
                    }
                }
            }
        }

        drainConsecutive()
        if rxBuf.isEmpty {
            rxGapStartMs = 0
        } else {
            let nowMs = UltraLinkProtocol.nowEpochMs()
            if rxGapStartMs == 0 {
                rxGapStartMs = nowMs
            } else if nowMs - rxGapStartMs >= 650 {
                if let minKey = rxBuf.keys.min() {
                    nextRxSeq = minKey
                }
                reassembly.removeAll(keepingCapacity: true)
                reassemblyTotal = 0
                rxGapStartMs = 0
                drainConsecutive()
                if !rxBuf.isEmpty { rxGapStartMs = nowMs }
            }
        }

        ackSeq = nextRxSeq &- 1
        for bit in 0..<32 {
            if rxBuf[nextRxSeq &+ 1 &+ UInt32(bit)] != nil {
                sackMask |= (1 << UInt32(bit))
            }
        }
        rxLock.unlock()

        var ack = Data(capacity: 16)
        UltraLinkProtocol.appendUInt32BE(&ack, UltraLinkProtocol.magicRelAck)
        UltraLinkProtocol.appendUInt32BE(&ack, connId)
        UltraLinkProtocol.appendUInt32BE(&ack, ackSeq)
        UltraLinkProtocol.appendUInt32BE(&ack, sackMask)
        sendRaw(ack)

        for (t, d) in ready {
            onMessage(t, d)
        }
    }

    public func handleIncomingAck(_ pkt: Data) {
        guard pkt.count >= 16 else { return }
        let ackSeq = UltraLinkProtocol.readUInt32BE(pkt, at: 8)
        let sackMask = UltraLinkProtocol.readUInt32BE(pkt, at: 12)

        txLock.lock()
        for k in Array(unacked.keys) where k <= ackSeq {
            unacked.removeValue(forKey: k)
        }
        if sackMask != 0 {
            for bit in 0..<32 where (sackMask & (1 << UInt32(bit))) != 0 {
                unacked.removeValue(forKey: ackSeq &+ 2 &+ UInt32(bit))
            }
        }
        txLock.unlock()
    }

    public func pumpRetransmits() {
        let now = UltraLinkProtocol.nowEpochMs()
        var resend: [Data] = []

        txLock.lock()
        let rto = Int64(max(12, min(120, Int(Double(srttMs) * 1.4))))
        let sortedKeys = unacked.keys.sorted()
        var expired: [UInt32] = []
        for k in sortedKeys {
            guard var p = unacked[k] else { continue }
            if now - p.lastSentMs >= rto {
                p.retries += 1
                if p.retries > 60 {
                    expired.append(k)
                    continue
                }
                p.lastSentMs = now
                unacked[k] = p
                resend.append(p.rawBytes)
                if resend.count >= 16 { break }
            }
        }
        for k in expired { unacked.removeValue(forKey: k) }
        txLock.unlock()

        for raw in resend {
            sendRaw(raw)
        }
    }
}
