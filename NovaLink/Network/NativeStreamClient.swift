import Foundation
import AVFoundation

/// Full UltraLink v7 Direct UDP Streaming Client for iOS (1:1 parity with Android NativeStreamClient.java):
///   - M7VD video reassembly + 0-RTT XOR-FEC (M7FC) + 1-RTT Selective NACK (M7NK) + Fast IDR (M7ID)
///   - Zero-copy VideoToolbox hardware decoding into AVSampleBufferDisplayLayer at up to 120Hz ProMotion
///   - Independent 48kHz stereo audio (M7AU)
///   - Split input: zero-HOL unreliable moves/scroll/touch-move (M7IN) + reliable clicks/keys/gestures/RPC (M7RC)
///   - Dynamic M7KA 3D cursor visibility probing (byte 20) + M7KR host cursor unlock notification (byte 16)
///   - Full native aspect-ratio `/api/v1/prepare-display` & `/api/v1/release-display` virtual display lifecycle
public final class NativeStreamClient {
    public struct Stats {
        public var width: Int = 0
        public var height: Int = 0
        public var fps: Int = 0
        public var rttMs: Int = 0
        public var bitrateKbps: Int = 0
        public var codec: String = "HEVC"
        public var routeTag: String = ""
        public var routeDetail: String = ""
        public var fecRecovered: Int = 0
    }

    public struct StreamLaunchOptions {
        public var width: Int
        public var height: Int
        public var fps: Int
        public var bitrateKbps: Int
        public var phoneNativeW: Int
        public var phoneNativeH: Int
        public var preferHevc: Bool
        public var enableAudio: Bool
        public var p2pSmartOpt: Bool
        public var qualityLevel: Int
        public var customBitrateMode: Bool
        public var customRelay: String
        public var skipPrepareDisplay: Bool

        public init(
            width: Int, height: Int, fps: Int, bitrateKbps: Int,
            phoneNativeW: Int, phoneNativeH: Int,
            preferHevc: Bool, enableAudio: Bool, p2pSmartOpt: Bool,
            qualityLevel: Int, customBitrateMode: Bool,
            customRelay: String, skipPrepareDisplay: Bool = false
        ) {
            self.width = width
            self.height = height
            self.fps = fps
            self.bitrateKbps = bitrateKbps
            self.phoneNativeW = phoneNativeW
            self.phoneNativeH = phoneNativeH
            self.preferHevc = preferHevc
            self.enableAudio = enableAudio
            self.p2pSmartOpt = p2pSmartOpt
            self.qualityLevel = qualityLevel
            self.customBitrateMode = customBitrateMode
            self.customRelay = customRelay
            self.skipPrepareDisplay = skipPrepareDisplay
        }
    }

    public var onStatus: ((String) -> Void)?
    public var onConnected: ((Int, Int, Int, String, String, String, Bool) -> Void)?
    public var onStatsUpdated: ((Stats) -> Void)?
    public var onHostCursorVisibility: ((Bool) -> Void)?
    public var onAuthTokenRefreshed: ((String) -> Void)?
    public var onDisconnected: ((String, Bool) -> Void)? // (reason, isUnexpectedError)

    private final class FrameAssembly {
        let frameId: UInt32
        let ptsUs: Int64
        let isKey: Bool
        let pktTotal: Int
        let fecGroup: Int
        var chunks: [Data?]
        var gotCount: Int = 0
        var maxPktIdx: Int = -1
        var fecMap: [Int: (groupCount: Int, parity: Data)] = [:]
        let firstSeenMs: Int64
        var lastNackMs: Int64 = 0

        init(frameId: UInt32, ptsUs: Int64, isKey: Bool, pktTotal: Int, fecGroup: Int, nowMs: Int64) {
            self.frameId = frameId
            self.ptsUs = ptsUs
            self.isKey = isKey
            self.pktTotal = pktTotal
            self.fecGroup = fecGroup
            self.chunks = Array(repeating: nil, count: pktTotal)
            self.firstSeenMs = nowMs
        }
    }

    private let connId: UInt32 = UInt32.random(in: 100_000...2_000_000_000)
    private let inputQueue = DispatchQueue(label: "com.novalink.inputtx", qos: .userInteractive)
    private let stateLock = NSLock()

    private var endpoint: HostEndpoint?
    private var session: UltraLinkSession?
    private var relChannel: ReliableUdpChannel?
    private var videoDecoder: HardwareVideoDecoder?
    private var audioPlayer: AudioStreamPlayer?

    private var closed = false
    private var connected = false
    private var audioEnabled = true
    private var need3dCursorProbe = false
    private var authToken = ""
    private var inputSeq: UInt32 = 1
    private var lastFedFrameId: Int64 = -1
    private var lastIdrReqMs: Int64 = 0
    private var lastRttMs: Int = 15
    private var lastRxMs: Int64 = UltraLinkProtocol.nowEpochMs()
    private var decodedFramesThisSec: Int = 0
    private var rxVideoBytesThisSec: Int64 = 0
    private var fecRecoveredCount: Int = 0
    private var liveStats = Stats()

    private let welcomeSem = DispatchSemaphore(value: 0)
    private var welcomeObj: [String: Any]?

    private var nextRpcId: Int32 = 1
    private var rpcSemaphores: [Int32: DispatchSemaphore] = [:]
    private var rpcResults: [Int32: (status: Int, body: Data)] = [:]

    public init() {}

    deinit {
        stop()
    }

    public var currentAuthToken: String {
        stateLock.lock()
        let t = authToken
        stateLock.unlock()
        return t
    }

    public var isConnected: Bool {
        stateLock.lock()
        let v = connected && !closed
        stateLock.unlock()
        return v
    }

    public var isWanSession: Bool {
        stateLock.lock()
        let v = session?.isWan ?? false
        stateLock.unlock()
        return v
    }

    public var activeRouteDetail: String {
        stateLock.lock()
        let v = liveStats.routeDetail.isEmpty ? liveStats.routeTag : liveStats.routeDetail
        stateLock.unlock()
        return v
    }

    public func setAudioEnabled(_ enabled: Bool) {
        stateLock.lock()
        audioEnabled = enabled
        let aud = audioPlayer
        stateLock.unlock()
        if enabled { aud?.start() } else { aud?.stop() }
    }

    public func setNeed3dCursorProbe(_ need: Bool) {
        stateLock.lock()
        let changed = (need3dCursorProbe != need)
        need3dCursorProbe = need
        let sess = session
        let rtt = lastRttMs
        let isCl = closed
        stateLock.unlock()

        if changed && !isCl, let sess = sess {
            sess.send(UltraLinkProtocol.buildKeepalivePacket(
                connId: connId,
                timestampMs: UltraLinkProtocol.nowEpochMs(),
                measuredRttMs: rtt,
                need3dCursorProbe: need
            ))
        }
    }

    public func start(
        endpoint: HostEndpoint,
        auth: String,
        options: StreamLaunchOptions,
        displayLayer: AVSampleBufferDisplayLayer
    ) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.runConnectAndStream(endpoint: endpoint, auth: auth, options: options, displayLayer: displayLayer)
        }
    }

    private func isClosed() -> Bool {
        stateLock.lock()
        let c = closed
        stateLock.unlock()
        return c
    }

    private func runConnectAndStream(
        endpoint: HostEndpoint,
        auth: String,
        options: StreamLaunchOptions,
        displayLayer: AVSampleBufferDisplayLayer
    ) {
        do {
            let sess = try WanDirectClient.connectToHostSync(endpoint: endpoint, customRelayOverride: options.customRelay) { [weak self] status in
                self?.notifyStatus(status)
            }
            if isClosed() {
                sess.close()
                return
            }

            let decoder = HardwareVideoDecoder(displayLayer: displayLayer)
            decoder.onRequestKeyframe = { [weak self] in
                self?.requestFastIdrThrottled()
            }
            let audio = AudioStreamPlayer()

            stateLock.lock()
            self.endpoint = endpoint
            self.session = sess
            self.authToken = auth.isEmpty ? endpoint.auth : auth
            self.audioEnabled = options.enableAudio
            self.videoDecoder = decoder
            self.audioPlayer = audio
            self.lastRttMs = sess.initialRttMs
            self.lastRxMs = UltraLinkProtocol.nowEpochMs()
            self.liveStats.routeTag = sess.routeTag
            self.liveStats.routeDetail = sess.routeDetail
            self.liveStats.rttMs = sess.initialRttMs
            stateLock.unlock()

            let rel = ReliableUdpChannel(connId: connId, sendRaw: { [weak sess] data in
                sess?.send(data)
            }, onMessage: { [weak self] msgType, payload in
                self?.handleReliableMessage(msgType: msgType, payload: payload)
            })
            rel.updateRtt(sess.initialRttMs)

            stateLock.lock()
            self.relChannel = rel
            stateLock.unlock()

            let rxThread = Thread { [weak self] in self?.udpReceiveLoop() }
            rxThread.name = "MS7-iOS-UdpRx"
            rxThread.qualityOfService = .userInteractive
            rxThread.start()

            let pumpThread = Thread { [weak self] in self?.pumpAndKeepaliveLoop() }
            pumpThread.name = "MS7-iOS-Pump"
            pumpThread.start()

            // Adaptive WAN start bitrate cap matching Android applyAdaptiveWanParameters()
            var effBitrate = options.bitrateKbps
            if sess.isWan && options.p2pSmartOpt && !options.customBitrateMode {
                let wanCaps = [16_000, 11_000, 7_500, 4_500]
                let cap = wanCaps[max(0, min(wanCaps.count - 1, options.qualityLevel))]
                effBitrate = min(effBitrate, cap)
            }
            let effHevc = options.preferHevc || sess.isWan

            // Prepare exact phone native fullscreen virtual display on PC (up to 2 attempts, matching Android)
            if !options.skipPrepareDisplay {
                notifyStatus("正在适配手机原生满屏虚拟显示器 (\(options.phoneNativeW)×\(options.phoneNativeH) @\(options.fps)Hz)...")
                let prepBody: [String: Any] = [
                    "width": options.width,
                    "height": options.height,
                    "fps": options.fps,
                    "phoneW": options.phoneNativeW,
                    "phoneH": options.phoneNativeH,
                    "clientId": HostApiClient.clientDeviceId(),
                    "clientName": HostApiClient.clientDeviceName(),
                    "os": AppConstants.osName,
                    "version": AppConstants.appVersion,
                    "auth": self.authToken
                ]
                var prepResp: (status: Int, body: Data)? = nil
                for attempt in 0..<2 {
                    if isClosed() { return }
                    prepResp = callRpc(path: "/api/v1/prepare-display", body: prepBody, timeoutMs: 8500)
                    if prepResp != nil { break }
                    if attempt == 0 { usleep(350_000) }
                }
                if let resp = prepResp,
                   let obj = try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any],
                   (obj["reloadedSunshine"] as? Bool) == true {
                    usleep(450_000)
                }
            }

            if isClosed() { return }
            notifyStatus("正在建立 UltraLink v7 极速画面通道 (\(sess.routeTag))...")

            let helloObj: [String: Any] = [
                "auth": self.authToken,
                "clientName": HostApiClient.clientDeviceName(),
                "clientId": HostApiClient.clientDeviceId(),
                "os": AppConstants.osName,
                "version": AppConstants.appVersion,
                "width": options.width,
                "height": options.height,
                "fps": options.fps,
                "bitrateKbps": effBitrate,
                "codec": effHevc ? "hevc" : "h264",
                "isWan": sess.isWan,
                "audio": options.enableAudio
            ]
            guard let helloData = try? JSONSerialization.data(withJSONObject: helloObj) else {
                throw NSError(domain: "NovaLink", code: -1, userInfo: [NSLocalizedDescriptionKey: "编码 HELLO 失败"])
            }
            rel.sendMessage(type: UltraLinkProtocol.msgHello, payload: helloData)

            if welcomeSem.wait(timeout: .now() + .seconds(7)) != .success {
                throw NSError(domain: "NovaLink", code: -2, userInfo: [NSLocalizedDescriptionKey: "握手超时，请检查电脑防火墙是否放行 UDP 47996"])
            }

            stateLock.lock()
            let wObj = welcomeObj
            stateLock.unlock()

            guard let welcome = wObj else {
                throw NSError(domain: "NovaLink", code: -3, userInfo: [NSLocalizedDescriptionKey: "未收到主机握手响应"])
            }
            if (welcome["ok"] as? Bool) != true {
                let err = (welcome["error"] as? String) ?? "身份认证失败，请核对 6 位连接密码"
                throw NSError(domain: "NovaLink", code: 401, userInfo: [NSLocalizedDescriptionKey: err])
            }

            if let newToken = welcome["authToken"] as? String, !newToken.isEmpty {
                stateLock.lock()
                authToken = newToken
                stateLock.unlock()
                DispatchQueue.main.async { [weak self] in
                    self?.onAuthTokenRefreshed?(newToken)
                }
            }

            let negW = (welcome["width"] as? Int) ?? options.width
            let negH = (welcome["height"] as? Int) ?? options.height
            let negFps = (welcome["fps"] as? Int) ?? options.fps
            let negCodec = (welcome["codec"] as? String) ?? (effHevc ? "hevc" : "h264")
            let encoder = (welcome["encoder"] as? String) ?? "硬件编码"
            let dispName = (welcome["displayName"] as? String) ?? ""

            decoder.configure(codec: negCodec)
            if options.enableAudio { audio.start() }

            stateLock.lock()
            connected = true
            liveStats.width = negW
            liveStats.height = negH
            liveStats.codec = negCodec.lowercased().contains("hevc") || negCodec.lowercased().contains("265") ? "HEVC" : "H.264"
            stateLock.unlock()

            DispatchQueue.main.async { [weak self] in
                self?.onConnected?(negW, negH, negFps, negCodec, encoder, dispName, sess.isWan)
            }
        } catch {
            stop()
            DispatchQueue.main.async { [weak self] in
                self?.onDisconnected?(error.localizedDescription, true)
            }
        }
    }

    private func notifyStatus(_ msg: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onStatus?(msg)
        }
    }

    private func handleReliableMessage(msgType: UInt8, payload: Data) {
        if msgType == UltraLinkProtocol.msgWelcome {
            if let obj = try? JSONSerialization.jsonObject(with: payload) as? [String: Any] {
                stateLock.lock()
                welcomeObj = obj
                stateLock.unlock()
                welcomeSem.signal()
            }
        } else if msgType == UltraLinkProtocol.msgRpcResp && payload.count >= 7 {
            let reqId = Int32(bitPattern: UltraLinkProtocol.readUInt32BE(payload, at: 0))
            let status = Int(UltraLinkProtocol.readUInt16BE(payload, at: 4))
            let body = Data(payload[(payload.startIndex + 7)...])
            stateLock.lock()
            rpcResults[reqId] = (status, body)
            let sem = rpcSemaphores[reqId]
            stateLock.unlock()
            sem?.signal()
        }
    }

    @discardableResult
    public func callRpc(path: String, body: [String: Any]?, timeoutMs: Int = 3000) -> (status: Int, body: Data)? {
        stateLock.lock()
        guard let rel = relChannel, !closed else {
            stateLock.unlock()
            return nil
        }
        let id = nextRpcId
        nextRpcId &+= 1
        let sem = DispatchSemaphore(value: 0)
        rpcSemaphores[id] = sem
        let token = authToken
        stateLock.unlock()

        defer {
            stateLock.lock()
            rpcSemaphores.removeValue(forKey: id)
            rpcResults.removeValue(forKey: id)
            stateLock.unlock()
        }

        var bodyStr = ""
        if let b = body, let bData = try? JSONSerialization.data(withJSONObject: b) {
            bodyStr = String(data: bData, encoding: .utf8) ?? ""
        }
        let reqObj: [String: Any] = ["path": path, "auth": token, "body": bodyStr]
        guard let reqData = try? JSONSerialization.data(withJSONObject: reqObj) else { return nil }

        var wire = Data(capacity: 4 + reqData.count)
        UltraLinkProtocol.appendUInt32BE(&wire, UInt32(bitPattern: id))
        wire.append(reqData)
        rel.sendMessage(type: UltraLinkProtocol.msgRpcReq, payload: wire)

        if sem.wait(timeout: .now() + .milliseconds(timeoutMs)) == .success {
            stateLock.lock()
            let res = rpcResults[id]
            stateLock.unlock()
            return res
        }
        return nil
    }

    /// Async RPC over UltraLink M7RC first (works across 5G/WAN/NAT!), with LAN HTTP fallback when on LAN.
    public func callRpcAsync(path: String, body: [String: Any]?, timeoutMs: Int = 3500) async -> (status: Int, body: Data)? {
        let epSnapshot: HostEndpoint?
        let isWan: Bool
        let token: String
        stateLock.lock()
        epSnapshot = endpoint
        isWan = session?.isWan ?? false
        token = authToken
        stateLock.unlock()

        let rpcResult: (status: Int, body: Data)? = await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                cont.resume(returning: self?.callRpc(path: path, body: body, timeoutMs: timeoutMs))
            }
        }
        if let r = rpcResult { return r }
        if !isWan, let ep = epSnapshot {
            var enriched = body ?? [:]
            if enriched["auth"] == nil { enriched["auth"] = token }
            if let httpRes = await HostApiClient.postJson(to: ep, path: path, body: enriched, timeoutSec: Double(timeoutMs) / 1000.0) {
                return (httpRes.status, httpRes.data)
            }
        }
        return nil
    }

    // MARK: - UDP Receive, XOR-FEC, Selective NACK & Video Assembly

    private func udpReceiveLoop() {
        var pending: [UInt32: FrameAssembly] = [:]
        var awaitingKey = false

        func tryFecRecover(_ fa: FrameAssembly) {
            for (gStart, entry) in fa.fecMap {
                guard gStart + entry.groupCount <= fa.pktTotal else { continue }
                var missing = -1
                var missCount = 0
                for k in 0..<entry.groupCount {
                    if fa.chunks[gStart + k] == nil {
                        missing = gStart + k
                        missCount += 1
                    }
                }
                if missCount == 1 && missing >= 0 {
                    let slice = (0..<entry.groupCount).map { fa.chunks[gStart + $0] }
                    if let recovered = XorFecCodec.recoverMissing(groupPackets: slice, parity: entry.parity) {
                        fa.chunks[missing] = recovered
                        fa.gotCount += 1
                        stateLock.lock()
                        fecRecoveredCount += 1
                        stateLock.unlock()
                    }
                }
            }
        }

        func deliver(_ fa: FrameAssembly) {
            stateLock.lock()
            if fa.isKey || Int64(fa.frameId) > lastFedFrameId {
                lastFedFrameId = Int64(fa.frameId)
            }
            let dec = videoDecoder
            decodedFramesThisSec += 1
            stateLock.unlock()

            var total = 0
            for c in fa.chunks { total += c?.count ?? 0 }
            guard total > 0 else { return }
            var annexB = Data(capacity: total)
            for c in fa.chunks {
                if let part = c { annexB.append(part) }
            }
            dec?.decodeAnnexBFrame(annexB, ptsUs: fa.ptsUs, isKey: fa.isKey)
        }

        func drainPending(nowMs: Int64) {
            guard !pending.isEmpty else { return }

            var bestKeyFid: UInt32? = nil
            for (fid, fa) in pending where fa.isKey && fa.gotCount == fa.pktTotal {
                if bestKeyFid == nil || fid > bestKeyFid! { bestKeyFid = fid }
            }
            if let kFid = bestKeyFid, let kFa = pending[kFid] {
                for k in Array(pending.keys) where k <= kFid {
                    pending.removeValue(forKey: k)
                }
                awaitingKey = false
                deliver(kFa)
            }

            if !awaitingKey {
                while !pending.isEmpty {
                    guard let minFid = pending.keys.min(), let fa = pending[minFid] else { break }
                    stateLock.lock()
                    let lastFid = lastFedFrameId
                    stateLock.unlock()
                    if lastFid >= 0 && Int64(minFid) != lastFid + 1 { break }
                    if fa.gotCount != fa.pktTotal { break }
                    pending.removeValue(forKey: minFid)
                    deliver(fa)
                }
            }

            if let oldestFid = pending.keys.min(), let oldest = pending[oldestFid] {
                stateLock.lock()
                let rtt = lastRttMs
                stateLock.unlock()
                let maxWait = Int64(min(140, max(60, rtt * 2 + 45)))
                if (nowMs - oldest.firstSeenMs) > maxWait || pending.count > 28 {
                    pending.removeAll()
                    awaitingKey = true
                    requestFastIdrThrottled()
                }
            }
        }

        while !isClosed() {
            stateLock.lock()
            let sess = session
            stateLock.unlock()
            guard let sess = sess, !sess.socket.isClosed else { break }

            guard let rx = sess.socket.receive(maxBytes: 4096, timeoutMs: 16) else {
                let nowMs = UltraLinkProtocol.nowEpochMs()
                if !pending.isEmpty { drainPending(nowMs: nowMs) }
                stateLock.lock()
                let isConn = connected
                let idleMs = nowMs - lastRxMs
                stateLock.unlock()
                if isConn && idleMs > 6500 {
                    stop()
                    DispatchQueue.main.async { [weak self] in
                        self?.onDisconnected?("网络中断或切换，心跳超时", true)
                    }
                    break
                }
                continue
            }

            var pkt = rx.data
            if pkt.count >= 24 && UltraLinkProtocol.readUInt32BE(pkt, at: 0) == UltraLinkProtocol.magicRelay {
                pkt = Data(pkt[(pkt.startIndex + 20)...])
            }
            guard pkt.count >= 8 else { continue }

            let nowMs = UltraLinkProtocol.nowEpochMs()
            let magic = UltraLinkProtocol.readUInt32BE(pkt, at: 0)
            let cid = UltraLinkProtocol.readUInt32BE(pkt, at: 4)
            guard cid == connId else { continue }

            stateLock.lock()
            lastRxMs = nowMs
            let rel = relChannel
            let audOn = audioEnabled
            let audPlayer = audioPlayer
            let rttCur = lastRttMs
            let lastFid = lastFedFrameId
            stateLock.unlock()

            switch magic {
            case UltraLinkProtocol.magicRelCtrl:
                rel?.handleIncomingCtrl(pkt)

            case UltraLinkProtocol.magicRelAck:
                rel?.handleIncomingAck(pkt)

            case UltraLinkProtocol.magicKaAck:
                if pkt.count >= 16 {
                    let sent = UltraLinkProtocol.readInt64BE(pkt, at: 8)
                    if sent > 0 {
                        let rtt = max(1, min(999, Int(nowMs - sent)))
                        stateLock.lock()
                        lastRttMs = rtt
                        liveStats.rttMs = rtt
                        stateLock.unlock()
                        rel?.updateRtt(rtt)
                    }
                    if pkt.count >= 17 {
                        let visible = pkt[pkt.startIndex + 16] != 0
                        DispatchQueue.main.async { [weak self] in
                            self?.onHostCursorVisibility?(visible)
                        }
                    }
                }

            case UltraLinkProtocol.magicAudio:
                if audOn, pkt.count > 21 {
                    let aSeq = UltraLinkProtocol.readUInt32BE(pkt, at: 8)
                    let payload = Data(pkt[(pkt.startIndex + 20)...])
                    audPlayer?.enqueueAudioPayload(payload, seq: aSeq)
                }

            case UltraLinkProtocol.magicVideo:
                guard pkt.count >= 29 else { break }
                stateLock.lock()
                rxVideoBytesThisSec += Int64(pkt.count)
                stateLock.unlock()

                let fid = UltraLinkProtocol.readUInt32BE(pkt, at: 8)
                let ptsUs = UltraLinkProtocol.readInt64BE(pkt, at: 12)
                let flags = pkt[pkt.startIndex + 20]
                let pktIdx = Int(UltraLinkProtocol.readUInt16BE(pkt, at: 21))
                let pktTotal = Int(UltraLinkProtocol.readUInt16BE(pkt, at: 23))
                let fecGroup = Int(UltraLinkProtocol.readUInt16BE(pkt, at: 25))
                let pLen = Int(UltraLinkProtocol.readUInt16BE(pkt, at: 27))
                guard pktTotal > 0, pktIdx < pktTotal, pktTotal <= 1200, 29 + pLen <= pkt.count else { break }
                if lastFid >= 0 && Int64(fid) <= lastFid { break }

                let fa: FrameAssembly
                if let existing = pending[fid] {
                    fa = existing
                } else {
                    let nackInterval: Int64 = (rttCur <= 12) ? Int64(max(4, rttCur + 2)) : Int64(max(12, rttCur / 2))
                    for older in pending.values where older.frameId < fid && older.gotCount < older.pktTotal {
                        let grace: Int64 = older.fecGroup > 0 ? 5 : 0
                        if (nowMs - older.firstSeenMs) >= grace && (nowMs - older.lastNackMs) >= nackInterval {
                            older.lastNackMs = nowMs
                            sendSelectiveNack(older)
                        }
                    }
                    fa = FrameAssembly(frameId: fid, ptsUs: ptsUs, isKey: (flags & 1) != 0, pktTotal: pktTotal, fecGroup: fecGroup, nowMs: nowMs)
                    pending[fid] = fa
                }

                if fa.chunks[pktIdx] == nil {
                    let start = pkt.startIndex + 29
                    fa.chunks[pktIdx] = Data(pkt[start..<(start + pLen)])
                    fa.gotCount += 1
                    if pktIdx > fa.maxPktIdx { fa.maxPktIdx = pktIdx }
                    if !fa.fecMap.isEmpty { tryFecRecover(fa) }

                    let grace: Int64 = fa.fecGroup > 0 ? 4 : 0
                    if fa.gotCount < fa.pktTotal && (nowMs - fa.firstSeenMs) >= grace {
                        let nackInterval: Int64 = (rttCur <= 12) ? Int64(max(5, rttCur + 2)) : Int64(max(12, rttCur / 2))
                        let missGap = fa.maxPktIdx + 1 - fa.gotCount
                        let gap = fa.fecGroup == 0 ? (missGap >= 1) : (missGap >= 2)
                        let atEnd = pktIdx == fa.pktTotal - 1
                        if (atEnd || gap) && (nowMs - fa.lastNackMs) >= nackInterval {
                            fa.lastNackMs = nowMs
                            sendSelectiveNack(fa)
                        }
                    }
                }
                drainPending(nowMs: nowMs)

            case UltraLinkProtocol.magicFec:
                guard pkt.count >= 22 else { break }
                let fid = UltraLinkProtocol.readUInt32BE(pkt, at: 8)
                let gStart = Int(UltraLinkProtocol.readUInt16BE(pkt, at: 12))
                let gCount = Int(UltraLinkProtocol.readUInt16BE(pkt, at: 14))
                let pLen = Int(UltraLinkProtocol.readUInt16BE(pkt, at: 20))
                if let fa = pending[fid], 22 + pLen <= pkt.count {
                    let start = pkt.startIndex + 22
                    fa.fecMap[gStart] = (gCount, Data(pkt[start..<(start + pLen)]))
                    tryFecRecover(fa)
                    drainPending(nowMs: nowMs)
                }

            default:
                break
            }
        }
    }

    private func sendSelectiveNack(_ fa: FrameAssembly) {
        stateLock.lock()
        let sess = session
        let isCl = closed
        stateLock.unlock()
        guard !isCl, let sess = sess else { return }

        var missing: [UInt16] = []
        for i in 0..<fa.pktTotal where fa.chunks[i] == nil {
            missing.append(UInt16(i))
            if missing.count >= 24 { break }
        }
        guard !missing.isEmpty else { return }
        var pkt = Data(capacity: 14 + missing.count * 2)
        UltraLinkProtocol.appendUInt32BE(&pkt, UltraLinkProtocol.magicNack)
        UltraLinkProtocol.appendUInt32BE(&pkt, connId)
        UltraLinkProtocol.appendUInt32BE(&pkt, fa.frameId)
        UltraLinkProtocol.appendUInt16BE(&pkt, UInt16(missing.count))
        for idx in missing { UltraLinkProtocol.appendUInt16BE(&pkt, idx) }
        sess.send(pkt)
    }

    public func requestFastIdrThrottled() {
        let now = UltraLinkProtocol.nowEpochMs()
        stateLock.lock()
        guard !closed, (now - lastIdrReqMs) >= 350, let sess = session else {
            stateLock.unlock()
            return
        }
        lastIdrReqMs = now
        stateLock.unlock()

        var pkt = Data(capacity: 8)
        UltraLinkProtocol.appendUInt32BE(&pkt, UltraLinkProtocol.magicIdr)
        UltraLinkProtocol.appendUInt32BE(&pkt, connId)
        sess.send(pkt)
    }

    private func pumpAndKeepaliveLoop() {
        var lastKa: Int64 = 0
        var lastSec = UltraLinkProtocol.nowEpochMs()
        while !isClosed() {
            usleep(10_000)
            stateLock.lock()
            let rel = relChannel
            let sess = session
            let rtt = lastRttMs
            let probe = need3dCursorProbe
            stateLock.unlock()

            rel?.pumpRetransmits()
            let now = UltraLinkProtocol.nowEpochMs()
            if now - lastKa >= 250, let sess = sess {
                lastKa = now
                sess.send(UltraLinkProtocol.buildKeepalivePacket(
                    connId: connId,
                    timestampMs: now,
                    measuredRttMs: rtt,
                    need3dCursorProbe: probe
                ))
            }
            if now - lastSec >= 1000 {
                let dt = max(1, now - lastSec)
                lastSec = now
                stateLock.lock()
                let fps = decodedFramesThisSec
                decodedFramesThisSec = 0
                let bytes = rxVideoBytesThisSec
                rxVideoBytesThisSec = 0
                liveStats.fps = fps
                liveStats.bitrateKbps = Int((bytes * 8) / dt)
                liveStats.fecRecovered = fecRecoveredCount
                let snap = liveStats
                stateLock.unlock()

                DispatchQueue.main.async { [weak self] in
                    self?.onStatsUpdated?(snap)
                }
            }
        }
    }

    // MARK: - Complete Split Input API (Exact Parity with Android StreamInputRouter)

    private func sendUnreliableInput(_ payload: Data) {
        inputQueue.async { [weak self] in
            guard let self = self else { return }
            self.stateLock.lock()
            guard !self.closed, let sess = self.session else {
                self.stateLock.unlock()
                return
            }
            let seq = self.inputSeq
            self.inputSeq &+= 1
            self.stateLock.unlock()

            var pkt = Data(capacity: 12 + payload.count)
            UltraLinkProtocol.appendUInt32BE(&pkt, UltraLinkProtocol.magicInput)
            UltraLinkProtocol.appendUInt32BE(&pkt, self.connId)
            UltraLinkProtocol.appendUInt32BE(&pkt, seq)
            pkt.append(payload)
            sess.send(pkt)
        }
    }

    private func sendReliableInput(_ payload: Data) {
        inputQueue.async { [weak self] in
            guard let self = self else { return }
            self.stateLock.lock()
            let rel = self.relChannel
            let isCl = self.closed
            self.stateLock.unlock()
            guard !isCl else { return }
            rel?.sendMessage(type: UltraLinkProtocol.msgInputRel, payload: payload)
        }
    }

    public func sendMousePosition(x: Int16, y: Int16, refW: Int16, refH: Int16, reliable: Bool = false) {
        var p = Data(capacity: 9)
        p.append(UltraLinkProtocol.inAbsMouse)
        UltraLinkProtocol.appendInt16BE(&p, x)
        UltraLinkProtocol.appendInt16BE(&p, y)
        UltraLinkProtocol.appendInt16BE(&p, refW)
        UltraLinkProtocol.appendInt16BE(&p, refH)
        if reliable {
            sendReliableInput(p)
        } else {
            sendUnreliableInput(p)
        }
    }

    public func sendMouseMove(dx: Int16, dy: Int16) {
        var p = Data(capacity: 5)
        p.append(UltraLinkProtocol.inRelMouse)
        UltraLinkProtocol.appendInt16BE(&p, dx)
        UltraLinkProtocol.appendInt16BE(&p, dy)
        sendUnreliableInput(p)
    }

    public func sendTrackpadMove(dx: Int16, dy: Int16) {
        var p = Data(capacity: 5)
        p.append(UltraLinkProtocol.inTrackpadMove)
        UltraLinkProtocol.appendInt16BE(&p, dx)
        UltraLinkProtocol.appendInt16BE(&p, dy)
        sendUnreliableInput(p)
    }

    public func sendMouseButton(down: Bool, button: UInt8) {
        sendReliableInput(Data([UltraLinkProtocol.inMouseBtn, button, down ? 1 : 0]))
    }

    public func sendMouseScroll(dy: Int16, dx: Int16 = 0) {
        var p = Data(capacity: 5)
        p.append(UltraLinkProtocol.inMouseScroll)
        UltraLinkProtocol.appendInt16BE(&p, dy)
        UltraLinkProtocol.appendInt16BE(&p, dx)
        sendUnreliableInput(p)
    }

    public func sendKeyboard(vkCode: UInt16, down: Bool) {
        var p = Data(capacity: 4)
        p.append(UltraLinkProtocol.inKey)
        UltraLinkProtocol.appendUInt16BE(&p, vkCode)
        p.append(down ? 1 : 0)
        sendReliableInput(p)
    }

    /// Sends Windows shortcut with Android modifier bitmask: 0x01=Shift, 0x02=Ctrl, 0x04=Alt, 0x08=Win.
    public func sendShortcut(vk: UInt16, modifiers: UInt8) {
        var mods: [UInt16] = []
        if (modifiers & 0x01) != 0 { mods.append(0x10) }
        if (modifiers & 0x02) != 0 { mods.append(0x11) }
        if (modifiers & 0x04) != 0 { mods.append(0x12) }
        if (modifiers & 0x08) != 0 { mods.append(0x5B) }
        for m in mods { sendKeyboard(vkCode: m, down: true) }
        sendKeyboard(vkCode: vk, down: true)
        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.sendKeyboard(vkCode: vk, down: false)
            for m in mods.reversed() { self?.sendKeyboard(vkCode: m, down: false) }
        }
    }

    /// Native Windows Multi-Touch injection (`IN_TOUCH = 8`, 12 bytes).
    /// eventType: 1=DOWN, 2=UP, 3=MOVE, 4=CANCEL, 7=CANCEL_ALL.
    public func sendNativeTouch(eventType: UInt8, pointerId: Int32, nx: Float, ny: Float, pressure: Float = 0.7) {
        let clampedX = max(0, min(1, nx))
        let clampedY = max(0, min(1, ny))
        let ux = UInt16(clamping: Int(round(clampedX * 65535.0)))
        let uy = UInt16(clamping: Int(round(clampedY * 65535.0)))
        let up = UInt16(clamping: max(1, min(1024, Int(round((pressure > 0.05 ? pressure : 0.7) * 1024.0)))))

        var p = Data(capacity: 12)
        p.append(UltraLinkProtocol.inTouch)
        p.append(eventType)
        UltraLinkProtocol.appendUInt32BE(&p, UInt32(bitPattern: pointerId))
        UltraLinkProtocol.appendUInt16BE(&p, ux)
        UltraLinkProtocol.appendUInt16BE(&p, uy)
        UltraLinkProtocol.appendUInt16BE(&p, up)

        if eventType == 0x03 || eventType == 0x00 {
            sendUnreliableInput(p)
        } else {
            sendReliableInput(p)
        }
    }

    /// Windows 10/11 Precision Touchpad Gesture (`IN_TRACKPAD_GESTURE = 9`, 5 bytes).
    public func sendTrackpadGesture(action: UInt8, param1: Int16 = 0, param2: UInt8 = 0) {
        var p = Data(capacity: 5)
        p.append(UltraLinkProtocol.inTrackpadGesture)
        p.append(action)
        UltraLinkProtocol.appendInt16BE(&p, param1)
        p.append(param2)

        if action == 2 { // PINCH_DELTA
            sendUnreliableInput(p)
        } else {
            sendReliableInput(p)
        }
    }

    public func sendUnicodeText(_ text: String) {
        guard !text.isEmpty else { return }
        var p = Data([UltraLinkProtocol.inUnicode])
        p.append(Data(text.utf8))
        sendReliableInput(p)
    }

    public func sendReleaseAll() {
        sendReliableInput(Data([UltraLinkProtocol.inReleaseAll]))
    }

    public func stop() {
        stateLock.lock()
        if closed {
            stateLock.unlock()
            return
        }
        closed = true
        connected = false
        let rel = relChannel
        let sess = session
        let dec = videoDecoder
        let aud = audioPlayer
        let sems = Array(rpcSemaphores.values)
        rpcSemaphores.removeAll()
        stateLock.unlock()

        welcomeSem.signal()
        for s in sems { s.signal() }
        rel?.sendMessage(type: UltraLinkProtocol.msgClose, payload: Data())
        dec?.flush()
        aud?.stop(deactivateSession: true)
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.04) {
            sess?.close()
        }
    }
}
