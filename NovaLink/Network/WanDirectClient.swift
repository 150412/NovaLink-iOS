import Foundation

/// Active punched UltraLink v7 UDP session (LAN, IPv6 P2P, IPv4 P2P, or Stateless UDP Relay).
public final class UltraLinkSession {
    public let socket: PosixUdpSocket
    public let remoteEndpoint: UdpEndpoint
    public let relayRoomHash: Data?
    public let isWan: Bool
    public let routeTag: String
    public let routeDetail: String
    public let initialRttMs: Int

    private let ownedSockets: [PosixUdpSocket]
    private let lock = NSLock()
    private var closed = false

    public init(
        socket: PosixUdpSocket,
        remoteEndpoint: UdpEndpoint,
        relayRoomHash: Data?,
        isWan: Bool,
        routeTag: String,
        routeDetail: String,
        initialRttMs: Int,
        ownedSockets: [PosixUdpSocket]
    ) {
        self.socket = socket
        self.remoteEndpoint = remoteEndpoint
        self.relayRoomHash = relayRoomHash
        self.isWan = isWan
        self.routeTag = routeTag
        self.routeDetail = routeDetail
        self.initialRttMs = max(1, initialRttMs)
        self.ownedSockets = ownedSockets
    }

    public func send(_ payload: Data) {
        lock.lock()
        let isClosed = closed
        lock.unlock()
        guard !isClosed, !payload.isEmpty else { return }

        if let room = relayRoomHash {
            let wrapped = UltraLinkProtocol.wrapRelayPacket(roomHash16: room, inner: payload)
            socket.send(wrapped, to: remoteEndpoint)
        } else {
            socket.send(payload, to: remoteEndpoint)
        }
    }

    public func close() {
        lock.lock()
        if closed {
            lock.unlock()
            return
        }
        closed = true
        lock.unlock()

        for s in ownedSockets {
            s.close()
        }
    }
}

public enum WanDirectError: LocalizedError {
    case socketCreateFailed
    case cancelled
    case missingDeviceId
    case signalingUnavailable
    case hostOffline(String)
    case punchTimeout

    public var errorDescription: String? {
        switch self {
        case .socketCreateFailed: return "无法创建本地 UDP 套接字"
        case .cancelled: return "连接已取消"
        case .missingDeviceId: return "局域网主机不可达，请扫码或输入 9 位电脑识别码进行异地直连"
        case .signalingUnavailable: return "无法连接异地直连信令节点，请检查手机网络"
        case .hostOffline(let id): return "未收到电脑 \(id) 的在线响应（请确认电脑已运行 NovaLink 且开启异地直连）"
        case .punchTimeout: return "双端直连打洞超时（若双端均无 IPv6 且为对称型 NAT，可在「直连」页填写自定义 UDP 中继）"
        }
    }
}

/// Zero-VPN Direct P2P Hole-Punching Engine for iOS:
/// Races: LAN UDP -> Direct Public IPv6 -> Multi-STUN IPv4 ICE + Symmetric Port Spray -> Optional UDP Relay.
public final class WanDirectClient {
    public static func connectToHost(
        endpoint ep: HostEndpoint,
        customRelayOverride: String = "",
        onStatus: ((String) -> Void)? = nil
    ) async throws -> UltraLinkSession {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let sess = try connectSync(endpoint: ep, customRelayOverride: customRelayOverride, onStatus: onStatus)
                    continuation.resume(returning: sess)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    public static func connectToHostSync(
        endpoint ep: HostEndpoint,
        customRelayOverride: String = "",
        onStatus: ((String) -> Void)? = nil
    ) throws -> UltraLinkSession {
        try connectSync(endpoint: ep, customRelayOverride: customRelayOverride, onStatus: onStatus)
    }

    private static func connectSync(
        endpoint ep: HostEndpoint,
        customRelayOverride: String,
        onStatus: ((String) -> Void)?
    ) throws -> UltraLinkSession {
        guard let udp4 = PosixUdpSocket(isIPv6: false, bindAddress: nil, port: 0) else {
            throw WanDirectError.socketCreateFailed
        }
        var owned: [PosixUdpSocket] = [udp4]

        var allV6 = PosixUdpSocket.detectGlobalIPv6Addresses()
        let myIpv6 = PosixUdpSocket.detectActiveGlobalIPv6()
        if !myIpv6.isEmpty && !allV6.contains(myIpv6) {
            allV6.insert(myIpv6, at: 0)
        }
        var udp6: PosixUdpSocket? = nil
        if !myIpv6.isEmpty, let s6 = PosixUdpSocket(isIPv6: true, bindAddress: myIpv6, port: 0) {
            udp6 = s6
            owned.append(s6)
        }

        let nonce: UInt64 = UInt64.random(in: 1...UInt64.max) | 1
        let nonceHex = String(format: "%016llx", nonce)
        let targetPort = UInt16(ep.udpPort > 0 ? ep.udpPort : AppConstants.defaultUdpPort)

        func closeAll() {
            for s in owned { s.close() }
        }

        // 1. Instant LAN UDP fast-path (240ms)
        let cleanLan = ep.lanIp.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanLan.isEmpty {
            onStatus?("正在检测局域网极速 UDP 直连 (\(cleanLan))...")
            let lanTarget = UdpEndpoint(host: cleanLan, port: targetPort, isIPv6: false)
            if let rtt = tryDirectPunch(sock: udp4, target: lanTarget, nonce: nonce, relayRoom: nil, timeoutMs: 260) {
                udp6?.close()
                return UltraLinkSession(
                    socket: udp4,
                    remoteEndpoint: lanTarget,
                    relayRoomHash: nil,
                    isWan: false,
                    routeTag: "⚡ LAN UDP",
                    routeDetail: "局域网极速直连",
                    initialRttMs: rtt,
                    ownedSockets: [udp4]
                )
            }
        }

        // 2. Direct saved Public IPv6 fast-path (320ms)
        let cleanV6 = ep.publicIpv6.trimmingCharacters(in: CharacterSet(charactersIn: " []\r\n\t"))
        if let s6 = udp6, !cleanV6.isEmpty {
            onStatus?("正在尝试 IPv6 原生直通...")
            let v6Target = UdpEndpoint(host: cleanV6, port: targetPort, isIPv6: true)
            if let rtt = tryDirectPunch(sock: s6, target: v6Target, nonce: nonce, relayRoom: nil, timeoutMs: 340) {
                udp4.close()
                return UltraLinkSession(
                    socket: s6,
                    remoteEndpoint: v6Target,
                    relayRoomHash: nil,
                    isWan: true,
                    routeTag: "⚡ IPv6 P2P",
                    routeDetail: "IPv6 原生直通",
                    initialRttMs: rtt,
                    ownedSockets: [s6]
                )
            }
        }

        let devId = ep.deviceId.filter(\.isNumber)
        guard devId.count == 9 else {
            closeAll()
            throw WanDirectError.missingDeviceId
        }

        // 3. Probe local STUN IPv4 + NAT type
        onStatus?("正在探测网络（IPv6 + 国内 STUN 打洞地址）...")
        let stun = probeStun(on: udp4)
        let myV6Port = Int(udp6?.localPort ?? 0)

        // 4. Encrypted MQTT Signaling Rendezvous
        onStatus?("正在通过加密信令唤醒电脑 \(ep.formattedCode)...")
        let devTopic = SignalingCrypto.deriveDeviceTopic(devId)
        let devKey = SignalingCrypto.deriveDeviceKey(devId)
        let clientId = "ios-\(Int.random(in: 100000...999999))"

        let ackSem = DispatchSemaphore(value: 0)
        let ackLock = NSLock()
        var ackJsonStr: String? = nil

        let sig = MqttSignalingClient(clientIdPrefix: "ms7i-\(clientId)") { topic, payload in
            if topic == "\(devTopic)/ack/\(clientId)" {
                if let plain = SignalingCrypto.decryptBase64(key: devKey, base64Payload: payload), !plain.isEmpty {
                    ackLock.lock()
                    let first = (ackJsonStr == nil)
                    if first { ackJsonStr = plain }
                    ackLock.unlock()
                    if first { ackSem.signal() }
                }
            }
        }
        sig.addSubscription("\(devTopic)/ack/\(clientId)")
        sig.start()
        defer { sig.close() }

        let sigWaitStart = UltraLinkProtocol.nowEpochMs()
        while !sig.isAnyConnected && (UltraLinkProtocol.nowEpochMs() - sigWaitStart) < 4500 {
            usleep(80_000)
        }
        guard sig.isAnyConnected else {
            closeAll()
            throw WanDirectError.signalingUnavailable
        }

        let effectiveRelay = !customRelayOverride.trimmingCharacters(in: .whitespaces).isEmpty
            ? customRelayOverride.trimmingCharacters(in: .whitespaces)
            : ep.customRelay.trimmingCharacters(in: .whitespaces)

        let reqObj: [String: Any] = [
            "clientId": clientId,
            "nonce": nonceHex,
            "ipv6": myIpv6,
            "ipv6Port": myV6Port,
            "ipv6List": allV6,
            "stunIpv4": stun.primary,
            "stunIpv4Alt": stun.alt,
            "natType": stun.natType,
            "relayAddr": effectiveRelay,
            "ts": UltraLinkProtocol.nowEpochMs()
        ]
        guard let reqData = try? JSONSerialization.data(withJSONObject: reqObj),
              let reqStr = String(data: reqData, encoding: .utf8),
              let encReq = SignalingCrypto.encryptBase64(key: devKey, plaintextJson: reqStr) else {
            closeAll()
            throw WanDirectError.signalingUnavailable
        }

        sig.publish(topic: "\(devTopic)/req", payload: encReq, retain: false)

        if ackSem.wait(timeout: .now() + .seconds(6)) != .success {
            closeAll()
            throw WanDirectError.hostOffline(ep.formattedCode)
        }

        ackLock.lock()
        let rawAck = ackJsonStr ?? ""
        ackLock.unlock()
        guard let ackData = rawAck.data(using: .utf8),
              let ackObj = try? JSONSerialization.jsonObject(with: ackData) as? [String: Any] else {
            closeAll()
            throw WanDirectError.hostOffline(ep.formattedCode)
        }

        let hostLan = (ackObj["lanIp"] as? String) ?? ""
        let hostV6 = (ackObj["ipv6"] as? String) ?? ""
        let hostUdpPort = UInt16((ackObj["udpPort"] as? Int) ?? Int(targetPort))
        let hostStun = (ackObj["stunIpv4"] as? String) ?? ""
        let hostNat = (ackObj["natType"] as? String) ?? ""
        let hostRelay = (ackObj["relayAddr"] as? String) ?? effectiveRelay

        onStatus?("已收到电脑应答，正在并发双向打洞（IPv6 + IPv4）...")

        // 5. Parallel Bilateral Hole-Punching Race
        let winLock = NSLock()
        var winner: UltraLinkSession? = nil
        let winSem = DispatchSemaphore(value: 0)
        var stopped = false

        func isStopped() -> Bool {
            winLock.lock()
            let v = stopped || winner != nil
            winLock.unlock()
            return v
        }

        var relayEp: UdpEndpoint? = nil
        var relayRoom: Data? = nil
        var relayUseV6 = false
        if !hostRelay.isEmpty {
            let parts = parseHostPort(hostRelay, defaultPort: UltraLinkProtocol.defaultRelayPort)
            if parts.host.contains(":"), udp6 != nil {
                relayEp = UdpEndpoint(host: parts.host, port: parts.port, isIPv6: true)
                relayRoom = UltraLinkProtocol.computeRelayRoomHash(sessionNonce: nonce)
                relayUseV6 = true
            } else if let ip = PosixUdpSocket.resolveIPv4(parts.host) {
                relayEp = UdpEndpoint(host: ip, port: parts.port, isIPv6: false)
                relayRoom = UltraLinkProtocol.computeRelayRoomHash(sessionNonce: nonce)
            }
        }

        func startReceiver(sock: PosixUdpSocket, isV6: Bool) {
            DispatchQueue.global(qos: .userInteractive).async {
                while !isStopped() && !sock.isClosed {
                    guard let pkt = sock.receive(maxBytes: 2048, timeoutMs: 120) else { continue }
                    var payload = pkt.data
                    var isRelayed = false
                    if payload.count >= 24 && UltraLinkProtocol.readUInt32BE(payload, at: 0) == UltraLinkProtocol.magicRelay {
                        payload = Data(payload[20...])
                        isRelayed = true
                    }
                    guard payload.count >= 24 else { continue }
                    let magic = UltraLinkProtocol.readUInt32BE(payload, at: 0)
                    guard magic == UltraLinkProtocol.magicPunchAck || magic == UltraLinkProtocol.magicPunch else { continue }
                    let rxNonce = UltraLinkProtocol.readUInt64BE(payload, at: 4)
                    guard rxNonce == nonce else { continue }

                    let sentTs = UltraLinkProtocol.readInt64BE(payload, at: 12)
                    let now = UltraLinkProtocol.nowEpochMs()
                    let rtt = magic == UltraLinkProtocol.magicPunchAck
                        ? max(1, min(999, Int(now - sentTs)))
                        : 18
                    let winRelay = isRelayed ? relayRoom : nil
                    if magic == UltraLinkProtocol.magicPunch {
                        let ack = UltraLinkProtocol.buildPunchPacket(isAck: true, sessionNonce: nonce, timestampMs: sentTs, candidateTag: 0)
                        let wire = winRelay != nil ? UltraLinkProtocol.wrapRelayPacket(roomHash16: winRelay!, inner: ack) : ack
                        sock.send(wire, to: pkt.from)
                    }

                    let isLan = !isV6 && !isRelayed && !hostLan.isEmpty && pkt.from.host == hostLan
                    let tag = isV6 ? "⚡ IPv6 P2P" : (isRelayed ? "☁ UDP 中继" : (isLan ? "⚡ LAN UDP" : "⚡ IPv4 P2P"))
                    let detail = isV6 ? "IPv6 双向打洞直连" : (isRelayed ? "自定义极速 UDP 中继" : (isLan ? "局域网极速直连" : "IPv4 STUN 打洞直连"))
                    let peerEp = (isRelayed && relayEp != nil) ? relayEp! : pkt.from

                    let sess = UltraLinkSession(
                        socket: sock,
                        remoteEndpoint: peerEp,
                        relayRoomHash: winRelay,
                        isWan: !isLan,
                        routeTag: tag,
                        routeDetail: detail,
                        initialRttMs: rtt,
                        ownedSockets: [sock]
                    )

                    winLock.lock()
                    let didWin = (winner == nil && !stopped)
                    if didWin { winner = sess }
                    winLock.unlock()
                    if didWin {
                        winSem.signal()
                        return
                    }
                }
            }
        }

        startReceiver(sock: udp4, isV6: false)
        if let s6 = udp6 { startReceiver(sock: s6, isV6: true) }

        func launchSender(sock: PosixUdpSocket, target: UdpEndpoint, rHash: Data?, delayMs: Int = 0, spraySymmetric: Bool = false) {
            DispatchQueue.global(qos: .userInitiated).async {
                if delayMs > 0 { usleep(useconds_t(delayMs * 1000)) }
                for round in 0..<85 {
                    if isStopped() || sock.isClosed { break }
                    let pkt = UltraLinkProtocol.buildPunchPacket(isAck: false, sessionNonce: nonce, timestampMs: UltraLinkProtocol.nowEpochMs(), candidateTag: 0)
                    let wire = rHash != nil ? UltraLinkProtocol.wrapRelayPacket(roomHash16: rHash!, inner: pkt) : pkt
                    sock.send(wire, to: target)

                    if spraySymmetric && rHash == nil && !target.isIPv6 {
                        let basePort = Int(target.port)
                        let delta = (round % 32) + 1
                        if basePort + delta <= 65535 {
                            sock.send(pkt, to: UdpEndpoint(host: target.host, port: UInt16(basePort + delta), isIPv6: false))
                        }
                        if basePort - delta >= 1024 {
                            sock.send(pkt, to: UdpEndpoint(host: target.host, port: UInt16(basePort - delta), isIPv6: false))
                        }
                    }
                    usleep(55_000)
                }
            }
        }

        if !hostLan.isEmpty {
            launchSender(sock: udp4, target: UdpEndpoint(host: hostLan, port: hostUdpPort, isIPv6: false), rHash: nil)
        }
        if let s6 = udp6, !hostV6.isEmpty {
            launchSender(sock: s6, target: UdpEndpoint(host: hostV6, port: hostUdpPort, isIPv6: true), rHash: nil)
        }
        if !hostStun.isEmpty {
            let hp = parseHostPort(hostStun, defaultPort: hostUdpPort)
            let spray = hostNat.lowercased().contains("symmetric")
            launchSender(sock: udp4, target: UdpEndpoint(host: hp.host, port: hp.port, isIPv6: false), rHash: nil, spraySymmetric: spray)
        }
        if let rEp = relayEp, let rRoom = relayRoom {
            if relayUseV6, let s6 = udp6 {
                launchSender(sock: s6, target: rEp, rHash: rRoom, delayMs: 1800)
            } else {
                launchSender(sock: udp4, target: rEp, rHash: rRoom, delayMs: 1800)
            }
        }

        _ = winSem.wait(timeout: .now() + .milliseconds(5600))
        winLock.lock()
        stopped = true
        let finalWinner = winner
        winLock.unlock()

        if let w = finalWinner {
            for s in owned where s !== w.socket {
                s.close()
            }
            return w
        }

        closeAll()
        throw WanDirectError.punchTimeout
    }

    private static func tryDirectPunch(sock: PosixUdpSocket, target: UdpEndpoint, nonce: UInt64, relayRoom: Data?, timeoutMs: Int) -> Int? {
        let deadline = UltraLinkProtocol.nowEpochMs() + Int64(timeoutMs)
        var lastSend: Int64 = 0
        while UltraLinkProtocol.nowEpochMs() < deadline && !sock.isClosed {
            let now = UltraLinkProtocol.nowEpochMs()
            if now - lastSend >= 55 {
                lastSend = now
                let pkt = UltraLinkProtocol.buildPunchPacket(isAck: false, sessionNonce: nonce, timestampMs: now, candidateTag: 0)
                let wire = relayRoom != nil ? UltraLinkProtocol.wrapRelayPacket(roomHash16: relayRoom!, inner: pkt) : pkt
                sock.send(wire, to: target)
            }
            let waitMs = max(10, min(50, Int32(deadline - UltraLinkProtocol.nowEpochMs())))
            if let rx = sock.receive(maxBytes: 2048, timeoutMs: waitMs) {
                var payload = rx.data
                if payload.count >= 24 && UltraLinkProtocol.readUInt32BE(payload, at: 0) == UltraLinkProtocol.magicRelay {
                    payload = Data(payload[20...])
                }
                if payload.count >= 24 {
                    let magic = UltraLinkProtocol.readUInt32BE(payload, at: 0)
                    let rxNonce = UltraLinkProtocol.readUInt64BE(payload, at: 4)
                    if (magic == UltraLinkProtocol.magicPunchAck || magic == UltraLinkProtocol.magicPunch) && rxNonce == nonce {
                        let ts = UltraLinkProtocol.readInt64BE(payload, at: 12)
                        let rtt = max(1, min(999, Int(UltraLinkProtocol.nowEpochMs() - ts)))
                        return rtt
                    }
                }
            }
        }
        return nil
    }

    private static func probeStun(on sock: PosixUdpSocket) -> (primary: String, natType: String, alt: String) {
        var mapped: [(ip: String, port: UInt16)] = []
        for srv in StunHelper.domesticStunServers {
            guard let ip = PosixUdpSocket.resolveIPv4(srv.host) else { continue }
            let req = StunHelper.buildBindingRequest()
            sock.send(req.packet, to: UdpEndpoint(host: ip, port: srv.port, isIPv6: false))
            let deadline = UltraLinkProtocol.nowEpochMs() + 900
            while UltraLinkProtocol.nowEpochMs() < deadline {
                let waitMs = max(25, Int32(deadline - UltraLinkProtocol.nowEpochMs()))
                guard let rx = sock.receive(maxBytes: 512, timeoutMs: waitMs) else { break }
                if let res = StunHelper.parseMappedAddress(rx.data, expectedTxId: req.txId) {
                    mapped.append(res)
                    break
                }
            }
            if mapped.count >= 2 { break }
        }
        guard !mapped.isEmpty else { return ("", "Unknown", "") }
        let p1 = "\(mapped[0].ip):\(mapped[0].port)"
        if mapped.count >= 2 {
            let p2 = "\(mapped[1].ip):\(mapped[1].port)"
            let sameIp = mapped[0].ip == mapped[1].ip
            let diff = abs(Int(mapped[0].port) - Int(mapped[1].port))
            let nat = (sameIp && diff == 0) ? "Cone" : (sameIp && diff <= 16 ? "SymmetricSeq" : "Symmetric")
            return (p1, nat, p2)
        }
        return (p1, "Cone", "")
    }

    private static func parseHostPort(_ raw: String, defaultPort: UInt16) -> (host: String, port: UInt16) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let idx = s.range(of: "://") { s = String(s[idx.upperBound...]) }
        if s.hasPrefix("["), let closeBracket = s.firstIndex(of: "]") {
            let host = String(s[s.index(after: s.startIndex)..<closeBracket])
            let after = s[s.index(after: closeBracket)...]
            if after.hasPrefix(":"), let p = UInt16(after.dropFirst()) {
                return (host, p)
            }
            return (host, defaultPort)
        }
        let colonCount = s.reduce(0) { $1 == ":" ? $0 + 1 : $0 }
        if colonCount == 1, let colon = s.lastIndex(of: ":"), let p = UInt16(s[s.index(after: colon)...]) {
            return (String(s[..<colon]), p)
        }
        return (s.trimmingCharacters(in: CharacterSet(charactersIn: "[]")), defaultPort)
    }
}
