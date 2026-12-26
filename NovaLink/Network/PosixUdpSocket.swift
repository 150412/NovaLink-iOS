import Foundation
import Darwin

public struct UdpEndpoint: Hashable {
    public let host: String
    public let port: UInt16
    public let isIPv6: Bool

    public init(host: String, port: UInt16, isIPv6: Bool? = nil) {
        let trimmed = host.trimmingCharacters(in: CharacterSet(charactersIn: " []\r\n\t"))
        self.host = trimmed
        self.port = port
        self.isIPv6 = isIPv6 ?? trimmed.contains(":")
    }
}

/// High-performance POSIX BSD UDP socket for iOS supporting IPv4, IPv6, LAN Broadcast,
/// 4MB socket buffers, DSCP AF41 WMM Video QoS, and poll()-based timeouts.
public final class PosixUdpSocket {
    public let isIPv6: Bool
    private var fd: Int32 = -1
    private let lock = NSLock()
    private var closedFlag = false

    public var isClosed: Bool {
        lock.lock()
        let c = closedFlag || fd < 0
        lock.unlock()
        return c
    }

    public init?(isIPv6: Bool = false, bindAddress: String? = nil, port: UInt16 = 0, enableBroadcast: Bool = false) {
        self.isIPv6 = isIPv6
        let family = isIPv6 ? AF_INET6 : AF_INET
        let sock = Darwin.socket(family, SOCK_DGRAM, IPPROTO_UDP)
        guard sock >= 0 else { return nil }

        var one: Int32 = 1
        setsockopt(sock, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        if enableBroadcast && !isIPv6 {
            setsockopt(sock, SOL_SOCKET, SO_BROADCAST, &one, socklen_t(MemoryLayout<Int32>.size))
        }
        var rcvBuf: Int32 = 4 * 1024 * 1024
        var sndBuf: Int32 = 2 * 1024 * 1024
        setsockopt(sock, SOL_SOCKET, SO_RCVBUF, &rcvBuf, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(sock, SOL_SOCKET, SO_SNDBUF, &sndBuf, socklen_t(MemoryLayout<Int32>.size))

        var dscp: Int32 = 0x88 // DSCP AF41 WMM Video
        if isIPv6 {
            setsockopt(sock, IPPROTO_IPV6, IPV6_V6ONLY, &one, socklen_t(MemoryLayout<Int32>.size))
            setsockopt(sock, IPPROTO_IPV6, IPV6_TCLASS, &dscp, socklen_t(MemoryLayout<Int32>.size))
            var addr = sockaddr_in6()
            addr.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            addr.sin6_family = sa_family_t(AF_INET6)
            addr.sin6_port = port.bigEndian
            if let b = bindAddress, !b.isEmpty {
                var in6 = in6_addr()
                if inet_pton(AF_INET6, b, &in6) == 1 {
                    addr.sin6_addr = in6
                } else {
                    addr.sin6_addr = in6addr_any
                }
            } else {
                addr.sin6_addr = in6addr_any
            }
            var bindRc = withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.bind(sock, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
                }
            }
            if bindRc != 0 && bindAddress != nil {
                // Fallback to wildcard in6addr_any if specific temporary/deprecated IPv6 address rejected bind()
                addr.sin6_addr = in6addr_any
                bindRc = withUnsafePointer(to: &addr) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        Darwin.bind(sock, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
                    }
                }
            }
            if bindRc != 0 {
                Darwin.close(sock)
                return nil
            }
        } else {
            setsockopt(sock, IPPROTO_IP, IP_TOS, &dscp, socklen_t(MemoryLayout<Int32>.size))
            var addr = sockaddr_in()
            addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = port.bigEndian
            if let b = bindAddress, !b.isEmpty {
                var in4 = in_addr()
                if inet_pton(AF_INET, b, &in4) == 1 {
                    addr.sin_addr = in4
                } else {
                    addr.sin_addr = in_addr(s_addr: INADDR_ANY.bigEndian)
                }
            } else {
                addr.sin_addr = in_addr(s_addr: INADDR_ANY.bigEndian)
            }
            let bindRc = withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.bind(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            if bindRc != 0 {
                Darwin.close(sock)
                return nil
            }
        }

        self.fd = sock
    }

    deinit {
        close()
    }

    public var localPort: UInt16 {
        lock.lock()
        let s = fd
        lock.unlock()
        guard s >= 0 else { return 0 }
        if isIPv6 {
            var addr = sockaddr_in6()
            var len = socklen_t(MemoryLayout<sockaddr_in6>.size)
            let rc = withUnsafeMutablePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(s, $0, &len) }
            }
            return rc == 0 ? UInt16(bigEndian: addr.sin6_port) : 0
        } else {
            var addr = sockaddr_in()
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            let rc = withUnsafeMutablePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(s, $0, &len) }
            }
            return rc == 0 ? UInt16(bigEndian: addr.sin_port) : 0
        }
    }

    @discardableResult
    public func send(_ data: Data, to endpoint: UdpEndpoint) -> Bool {
        lock.lock()
        let s = fd
        let closed = closedFlag
        lock.unlock()
        guard !closed, s >= 0 else { return false }

        if isIPv6 {
            var addr = sockaddr_in6()
            addr.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            addr.sin6_family = sa_family_t(AF_INET6)
            addr.sin6_port = endpoint.port.bigEndian
            if inet_pton(AF_INET6, endpoint.host, &addr.sin6_addr) != 1 {
                guard let resolved = Self.resolveSockAddr6(endpoint.host, port: endpoint.port) else { return false }
                addr = resolved
            }
            let sent = data.withUnsafeBytes { raw -> Int in
                guard let ptr = raw.baseAddress else { return -1 }
                return withUnsafePointer(to: &addr) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        Darwin.sendto(s, ptr, data.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
                    }
                }
            }
            return sent == data.count
        } else {
            var addr = sockaddr_in()
            addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = endpoint.port.bigEndian
            if inet_pton(AF_INET, endpoint.host, &addr.sin_addr) != 1 {
                guard let ip4 = Self.resolveIPv4(endpoint.host), inet_pton(AF_INET, ip4, &addr.sin_addr) == 1 else {
                    return false
                }
            }
            let sent = data.withUnsafeBytes { raw -> Int in
                guard let ptr = raw.baseAddress else { return -1 }
                return withUnsafePointer(to: &addr) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        Darwin.sendto(s, ptr, data.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
            return sent == data.count
        }
    }

    /// Receives one UDP datagram with poll() timeout in milliseconds. Returns nil on timeout or close.
    public func receive(maxBytes: Int = 4096, timeoutMs: Int32 = 200) -> (data: Data, from: UdpEndpoint)? {
        lock.lock()
        let s = fd
        let closed = closedFlag
        lock.unlock()
        guard !closed, s >= 0 else { return nil }

        var pfd = pollfd(fd: s, events: Int16(POLLIN), revents: 0)
        let pr = poll(&pfd, 1, timeoutMs)
        if pr <= 0 { return nil }
        if (pfd.revents & Int16(POLLERR | POLLHUP | POLLNVAL)) != 0 { return nil }

        var buf = [UInt8](repeating: 0, count: maxBytes)
        var storage = sockaddr_storage()
        var addrLen = socklen_t(MemoryLayout<sockaddr_storage>.size)

        let n = buf.withUnsafeMutableBytes { raw -> Int in
            withUnsafeMutablePointer(to: &storage) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    Darwin.recvfrom(s, raw.baseAddress, maxBytes, 0, sa, &addrLen)
                }
            }
        }
        guard n > 0 else { return nil }

        var hostStr = ""
        var remotePort: UInt16 = 0
        var remoteV6 = false

        if storage.ss_family == sa_family_t(AF_INET) {
            var sin = withUnsafePointer(to: &storage) {
                $0.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
            }
            var cBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            inet_ntop(AF_INET, &sin.sin_addr, &cBuf, socklen_t(INET_ADDRSTRLEN))
            hostStr = String(cString: cBuf)
            remotePort = UInt16(bigEndian: sin.sin_port)
        } else if storage.ss_family == sa_family_t(AF_INET6) {
            var sin6 = withUnsafePointer(to: &storage) {
                $0.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee }
            }
            var cBuf = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            inet_ntop(AF_INET6, &sin6.sin6_addr, &cBuf, socklen_t(INET6_ADDRSTRLEN))
            hostStr = String(cString: cBuf)
            remotePort = UInt16(bigEndian: sin6.sin6_port)
            remoteV6 = true
        }

        return (Data(buf[0..<n]), UdpEndpoint(host: hostStr, port: remotePort, isIPv6: remoteV6))
    }

    public func close() {
        lock.lock()
        let s = fd
        fd = -1
        closedFlag = true
        lock.unlock()
        if s >= 0 {
            Darwin.close(s)
        }
    }

    // MARK: - DNS & Interface Utilities

    private static let dnsLock = NSLock()
    private static var dnsCache4: [String: String] = [:]

    public static func resolveSockAddr6(_ hostOrIp: String, port: UInt16) -> sockaddr_in6? {
        let trimmed = hostOrIp.trimmingCharacters(in: CharacterSet(charactersIn: " []\r\n\t"))
        var hints = addrinfo()
        hints.ai_family = AF_INET6
        hints.ai_socktype = SOCK_DGRAM
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(trimmed, String(port), &hints, &res) == 0, let first = res else { return nil }
        defer { freeaddrinfo(first) }
        var sin6 = first.pointee.ai_addr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee }
        sin6.sin6_port = port.bigEndian
        return sin6
    }

    public static func resolveIPv4(_ hostOrIp: String) -> String? {
        let trimmed = hostOrIp.trimmingCharacters(in: .whitespacesAndNewlines)
        var test4 = in_addr()
        if inet_pton(AF_INET, trimmed, &test4) == 1 { return trimmed }

        dnsLock.lock()
        if let cached = dnsCache4[trimmed] {
            dnsLock.unlock()
            return cached
        }
        dnsLock.unlock()

        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_DGRAM
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(trimmed, nil, &hints, &res) == 0, let first = res else { return nil }
        defer { freeaddrinfo(first) }
        var sin = first.pointee.ai_addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
        var cBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        inet_ntop(AF_INET, &sin.sin_addr, &cBuf, socklen_t(INET_ADDRSTRLEN))
        let resolved = String(cString: cBuf)
        if !resolved.isEmpty {
            dnsLock.lock()
            if dnsCache4.count > 64 { dnsCache4.removeAll() }
            dnsCache4[trimmed] = resolved
            dnsLock.unlock()
        }
        return resolved
    }

    public static func detectLocalBroadcastAddresses() -> [String] {
        var result: [String] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return ["255.255.255.255"] }
        defer { freeifaddrs(first) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = ptr {
            let flags = Int32(cur.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoop = (flags & IFF_LOOPBACK) != 0
            let hasBcast = (flags & IFF_BROADCAST) != 0
            let name = String(cString: cur.pointee.ifa_name).lowercased()
            if isUp && !isLoop && hasBcast && !name.hasPrefix("utun") && !name.hasPrefix("pdp_ip") && !name.hasPrefix("ipsec") {
                if let sa = cur.pointee.ifa_addr, sa.pointee.sa_family == sa_family_t(AF_INET),
                   let dst = cur.pointee.ifa_dstaddr, dst.pointee.sa_family == sa_family_t(AF_INET) {
                    var sin = dst.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                    var cBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                    inet_ntop(AF_INET, &sin.sin_addr, &cBuf, socklen_t(INET_ADDRSTRLEN))
                    let bcast = String(cString: cBuf)
                    if !bcast.isEmpty && !result.contains(bcast) {
                        result.append(bcast)
                    }
                }
            }
            ptr = cur.pointee.ifa_next
        }
        if !result.contains("255.255.255.255") {
            result.append("255.255.255.255")
        }
        return result
    }

    public static func detectGlobalIPv6Addresses() -> [String] {
        var nonEui: [String] = []
        var eui: [String] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(first) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = ptr {
            let flags = Int32(cur.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoop = (flags & IFF_LOOPBACK) != 0
            let name = String(cString: cur.pointee.ifa_name).lowercased()
            if isUp && !isLoop && !name.hasPrefix("utun") && !name.hasPrefix("ipsec") {
                if let sa = cur.pointee.ifa_addr, sa.pointee.sa_family == sa_family_t(AF_INET6) {
                    var sin6 = sa.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee }
                    let firstByte = withUnsafeBytes(of: sin6.sin6_addr) { $0[0] }
                    // Global Unicast 2000::/3
                    if (firstByte & 0xE0) == 0x20 {
                        var cBuf = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                        inet_ntop(AF_INET6, &sin6.sin6_addr, &cBuf, socklen_t(INET6_ADDRSTRLEN))
                        let ip6 = String(cString: cBuf)
                        if !ip6.isEmpty {
                            if ip6.lowercased().contains("ff:fe") {
                                if !eui.contains(ip6) { eui.append(ip6) }
                            } else {
                                if !nonEui.contains(ip6) { nonEui.append(ip6) }
                            }
                        }
                    }
                }
            }
            ptr = cur.pointee.ifa_next
        }
        return nonEui + eui
    }

    public static func detectActiveGlobalIPv6() -> String {
        let s = Darwin.socket(AF_INET6, SOCK_DGRAM, IPPROTO_UDP)
        if s >= 0 {
            defer { Darwin.close(s) }
            var dst = sockaddr_in6()
            dst.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            dst.sin6_family = sa_family_t(AF_INET6)
            dst.sin6_port = UInt16(53).bigEndian
            if inet_pton(AF_INET6, "2400:3200::1", &dst.sin6_addr) == 1 {
                let rc = withUnsafePointer(to: &dst) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        Darwin.connect(s, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
                    }
                }
                if rc == 0 {
                    var local = sockaddr_in6()
                    var len = socklen_t(MemoryLayout<sockaddr_in6>.size)
                    let grc = withUnsafeMutablePointer(to: &local) {
                        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(s, $0, &len) }
                    }
                    if grc == 0 {
                        let firstByte = withUnsafeBytes(of: local.sin6_addr) { $0[0] }
                        if (firstByte & 0xE0) == 0x20 {
                            var cBuf = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                            inet_ntop(AF_INET6, &local.sin6_addr, &cBuf, socklen_t(INET6_ADDRSTRLEN))
                            let ip = String(cString: cBuf)
                            if !ip.isEmpty { return ip }
                        }
                    }
                }
            }
        }
        return detectGlobalIPv6Addresses().first ?? ""
    }
}
