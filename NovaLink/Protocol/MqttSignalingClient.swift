import Foundation
import Darwin

/// Zero-dependency pure-Swift MQTT 3.1.1 multi-broker signaling client for iOS.
/// Connects concurrently to broker.emqx.io:1883 and test.mosquitto.org:1883 with deduplicated delivery.
public final class MqttSignalingClient {
    public static let defaultBrokers: [(host: String, port: UInt16)] = [
        ("broker.emqx.io", 1883),
        ("test.mosquitto.org", 1883)
    ]

    private final class SingleBroker {
        let host: String
        let port: UInt16
        let clientId: String
        let onMessage: (String, String) -> Void
        let onConnected: (() -> Void)?

        private let stateLock = NSLock()
        private let writeLock = NSLock()
        private var subs: Set<String> = []
        private var fd: Int32 = -1
        private var closed: Bool = false
        private var connectedFlag: Bool = false
        private var nextPid: UInt16 = 1

        var isConnected: Bool {
            stateLock.lock()
            let v = connectedFlag && !closed
            stateLock.unlock()
            return v
        }

        init(host: String, port: UInt16, clientId: String, onMessage: @escaping (String, String) -> Void, onConnected: (() -> Void)?) {
            self.host = host
            self.port = port
            self.clientId = clientId
            self.onMessage = onMessage
            self.onConnected = onConnected
        }

        func addSubscription(_ topic: String) {
            guard !topic.isEmpty else { return }
            stateLock.lock()
            let inserted = subs.insert(topic).inserted
            let live = connectedFlag && !closed
            stateLock.unlock()
            if inserted && live {
                DispatchQueue.global(qos: .utility).async { [weak self] in
                    self?.sendSubscribe(topic)
                }
            }
        }

        func start() {
            let thread = Thread { [weak self] in
                self?.runLoop()
            }
            thread.name = "MS7-Mqtt-\(host)"
            thread.start()
        }

        func close() {
            stateLock.lock()
            closed = true
            connectedFlag = false
            let curFd = fd
            fd = -1
            stateLock.unlock()
            if curFd >= 0 {
                Darwin.shutdown(curFd, SHUT_RDWR)
                Darwin.close(curFd)
            }
        }

        @discardableResult
        func publish(topic: String, payload: String, retain: Bool) -> Bool {
            guard isConnected else { return false }
            var body = Data()
            MqttSignalingClient.writeMqttString(&body, topic)
            body.append(Data(payload.utf8))
            let hdr: UInt8 = 0x30 | (retain ? 0x01 : 0x00)
            return writeRaw(MqttSignalingClient.buildFrame(header: hdr, body: body))
        }

        private func isClosed() -> Bool {
            stateLock.lock()
            let c = closed
            stateLock.unlock()
            return c
        }

        private func runLoop() {
            var backoffMs: useconds_t = 1_500_000
            while !isClosed() {
                if connectOnce() {
                    backoffMs = 1_500_000
                    readLoop()
                }
                stateLock.lock()
                connectedFlag = false
                let oldFd = fd
                fd = -1
                stateLock.unlock()
                if oldFd >= 0 {
                    Darwin.shutdown(oldFd, SHUT_RDWR)
                    Darwin.close(oldFd)
                }
                if isClosed() { break }
                usleep(backoffMs)
                backoffMs = min(backoffMs * 2, 12_000_000)
            }
        }

        private func connectOnce() -> Bool {
            let sock = Self.connectTcp(host: host, port: port, timeoutMs: 4500)
            guard sock >= 0 else { return false }

            // Build MQTT 3.1.1 CONNECT packet
            var body = Data()
            MqttSignalingClient.writeMqttString(&body, "MQTT")
            body.append(4)    // Protocol Level 3.1.1
            body.append(0x02) // CleanSession
            body.append(0)
            body.append(45)   // KeepAlive = 45s
            MqttSignalingClient.writeMqttString(&body, clientId)
            let connPkt = MqttSignalingClient.buildFrame(header: 0x10, body: body)

            guard Self.sendAll(fd: sock, data: connPkt) else {
                Darwin.close(sock)
                return false
            }

            guard let ack = Self.readExact(fd: sock, count: 4, timeoutMs: 4500),
                  ack.count == 4, ack[0] == 0x20, ack[3] == 0 else {
                Darwin.close(sock)
                return false
            }

            stateLock.lock()
            if closed {
                stateLock.unlock()
                Darwin.close(sock)
                return false
            }
            fd = sock
            connectedFlag = true
            let currentSubs = Array(subs)
            stateLock.unlock()

            for t in currentSubs {
                sendSubscribe(t)
            }
            if let onConn = onConnected {
                DispatchQueue.global(qos: .utility).async { onConn() }
            }
            return true
        }

        private func sendSubscribe(_ topic: String) {
            guard isConnected else { return }
            stateLock.lock()
            let pid = nextPid
            nextPid = nextPid == UInt16.max ? 1 : nextPid + 1
            stateLock.unlock()

            var body = Data()
            body.append(UInt8((pid >> 8) & 0xFF))
            body.append(UInt8(pid & 0xFF))
            MqttSignalingClient.writeMqttString(&body, topic)
            body.append(0) // QoS 0
            _ = writeRaw(MqttSignalingClient.buildFrame(header: 0x82, body: body))
        }

        private func readLoop() {
            var lastPing = Date()
            while !isClosed() {
                stateLock.lock()
                let curFd = fd
                stateLock.unlock()
                if curFd < 0 { break }

                if Date().timeIntervalSince(lastPing) >= 22.0 {
                    lastPing = Date()
                    _ = writeRaw(Data([0xC0, 0x00]))
                }

                var pfd = pollfd(fd: curFd, events: Int16(POLLIN), revents: 0)
                let pr = poll(&pfd, 1, 1000)
                if pr == 0 { continue }
                if pr < 0 {
                    if errno == EINTR { continue }
                    break
                }
                if (pfd.revents & Int16(POLLERR | POLLHUP | POLLNVAL)) != 0 { break }

                guard let hdr = Self.readExact(fd: curFd, count: 1, timeoutMs: 3000) else { break }
                let pktType = (hdr[0] >> 4) & 0x0F
                let qos = (hdr[0] >> 1) & 0x03
                guard let remLen = Self.readRemainingLength(fd: curFd, timeoutMs: 3000),
                      remLen >= 0 && remLen <= 512 * 1024 else { break }

                let body: Data
                if remLen > 0 {
                    guard let b = Self.readExact(fd: curFd, count: remLen, timeoutMs: 4000) else { break }
                    body = b
                } else {
                    body = Data()
                }

                if pktType == 3 && body.count >= 2 { // PUBLISH
                    let tLen = (Int(body[0]) << 8) | Int(body[1])
                    var pos = 2 + tLen
                    if pos > body.count { continue }
                    let topic = String(data: body[2..<(2 + tLen)], encoding: .utf8) ?? ""
                    if qos > 0 { pos += 2 }
                    if pos > body.count { continue }
                    let payload = String(data: body[pos..<body.count], encoding: .utf8) ?? ""
                    onMessage(topic, payload)
                }
            }
        }

        private func writeRaw(_ data: Data) -> Bool {
            writeLock.lock()
            defer { writeLock.unlock() }
            stateLock.lock()
            let curFd = fd
            let live = connectedFlag && !closed
            stateLock.unlock()
            guard live, curFd >= 0 else { return false }
            return Self.sendAll(fd: curFd, data: data)
        }

        private static func connectTcp(host: String, port: UInt16, timeoutMs: Int32) -> Int32 {
            var hints = addrinfo()
            hints.ai_family = AF_UNSPEC
            hints.ai_socktype = SOCK_STREAM
            hints.ai_protocol = IPPROTO_TCP

            var res: UnsafeMutablePointer<addrinfo>?
            let portStr = "\(port)"
            guard getaddrinfo(host, portStr, &hints, &res) == 0, let first = res else { return -1 }
            defer { freeaddrinfo(first) }

            var ptr: UnsafeMutablePointer<addrinfo>? = first
            while let ai = ptr {
                let s = Darwin.socket(ai.pointee.ai_family, ai.pointee.ai_socktype, ai.pointee.ai_protocol)
                if s >= 0 {
                    var noSig: Int32 = 1
                    setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &noSig, socklen_t(MemoryLayout<Int32>.size))
                    var noDelay: Int32 = 1
                    setsockopt(s, IPPROTO_TCP, TCP_NODELAY, &noDelay, socklen_t(MemoryLayout<Int32>.size))

                    let flags = fcntl(s, F_GETFL, 0)
                    _ = fcntl(s, F_SETFL, flags | O_NONBLOCK)
                    let rc = Darwin.connect(s, ai.pointee.ai_addr, ai.pointee.ai_addrlen)
                    var connected = (rc == 0)
                    if rc < 0 && errno == EINPROGRESS {
                        var pfd = pollfd(fd: s, events: Int16(POLLOUT), revents: 0)
                        if poll(&pfd, 1, timeoutMs) > 0 {
                            var err: Int32 = 0
                            var errLen = socklen_t(MemoryLayout<Int32>.size)
                            if getsockopt(s, SOL_SOCKET, SO_ERROR, &err, &errLen) == 0 && err == 0 {
                                connected = true
                            }
                        }
                    }
                    if connected {
                        _ = fcntl(s, F_SETFL, flags & ~O_NONBLOCK)
                        return s
                    }
                    Darwin.close(s)
                }
                ptr = ai.pointee.ai_next
            }
            return -1
        }

        private static func sendAll(fd: Int32, data: Data) -> Bool {
            return data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return true }
                var sent = 0
                while sent < data.count {
                    let n = Darwin.send(fd, base.advanced(by: sent), data.count - sent, 0)
                    if n <= 0 {
                        if n < 0 && errno == EINTR { continue }
                        return false
                    }
                    sent += n
                }
                return true
            }
        }

        private static func readExact(fd: Int32, count: Int, timeoutMs: Int32) -> Data? {
            if count == 0 { return Data() }
            var buf = [UInt8](repeating: 0, count: count)
            var got = 0
            while got < count {
                var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
                let pr = poll(&pfd, 1, timeoutMs)
                if pr <= 0 {
                    if pr < 0 && errno == EINTR { continue }
                    return nil
                }
                let n = buf.withUnsafeMutableBytes { raw in
                    Darwin.recv(fd, raw.baseAddress!.advanced(by: got), count - got, 0)
                }
                if n <= 0 {
                    if n < 0 && errno == EINTR { continue }
                    return nil
                }
                got += n
            }
            return Data(buf)
        }

        private static func readRemainingLength(fd: Int32, timeoutMs: Int32) -> Int? {
            var mult = 1
            var val = 0
            for _ in 0..<4 {
                guard let b = readExact(fd: fd, count: 1, timeoutMs: timeoutMs) else { return nil }
                let enc = Int(b[0])
                val += (enc & 127) * mult
                if (enc & 128) == 0 { return val }
                mult *= 128
            }
            return nil
        }
    }

    private var brokers: [SingleBroker] = []
    private let dedupLock = NSLock()
    private var seenKeys: Set<String> = []
    private var seenOrder: [String] = []
    private let callback: (String, String) -> Void

    public init(clientIdPrefix: String, callback: @escaping (String, String) -> Void, onConnected: (() -> Void)? = nil) {
        self.callback = callback
        for (idx, b) in Self.defaultBrokers.enumerated() {
            let cid = "\(clientIdPrefix)-\(idx)-\(Int.random(in: 1000...9999))"
            brokers.append(SingleBroker(host: b.host, port: b.port, clientId: cid, onMessage: { [weak self] t, p in
                self?.handleDedup(topic: t, payload: p)
            }, onConnected: onConnected))
        }
    }

    private func handleDedup(topic: String, payload: String) {
        let key = "\(topic)|\(payload.count)|\(payload.prefix(32))"
        dedupLock.lock()
        let isNew = seenKeys.insert(key).inserted
        if isNew {
            seenOrder.append(key)
            while seenOrder.count > 256 {
                let oldest = seenOrder.removeFirst()
                seenKeys.remove(oldest)
            }
        }
        dedupLock.unlock()
        if isNew {
            callback(topic, payload)
        }
    }

    public func addSubscription(_ topic: String) {
        for b in brokers { b.addSubscription(topic) }
    }

    public func start() {
        for b in brokers { b.start() }
    }

    public var isAnyConnected: Bool {
        brokers.contains(where: { $0.isConnected })
    }

    @discardableResult
    public func publish(topic: String, payload: String, retain: Bool = false) -> Bool {
        var any = false
        for b in brokers {
            if b.publish(topic: topic, payload: payload, retain: retain) { any = true }
        }
        return any
    }

    public func close() {
        for b in brokers { b.close() }
    }

    static func writeMqttString(_ out: inout Data, _ s: String) {
        let u = Data(s.utf8)
        out.append(UInt8((u.count >> 8) & 0xFF))
        out.append(UInt8(u.count & 0xFF))
        out.append(u)
    }

    static func buildFrame(header: UInt8, body: Data) -> Data {
        var out = Data(capacity: body.count + 5)
        out.append(header)
        var len = body.count
        repeat {
            var enc = len % 128
            len /= 128
            if len > 0 { enc |= 128 }
            out.append(UInt8(enc))
        } while len > 0
        out.append(body)
        return out
    }
}
