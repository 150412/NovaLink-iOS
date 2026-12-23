import Foundation

/// Discovers NovaLink Windows PCs on the local Wi-Fi LAN via UDP port 47992 ("MOONSHINE_DISCOVER_V1").
public enum LanScanner {
    private static let magicData = Data("MOONSHINE_DISCOVER_V1".utf8)

    public static func scan(timeoutMs: Int = 1100) async -> [HostEndpoint] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let hosts = scanSync(timeoutMs: timeoutMs)
                continuation.resume(returning: hosts)
            }
        }
    }

    public static func scanSync(timeoutMs: Int = 1100) -> [HostEndpoint] {
        var found: [String: HostEndpoint] = [:]
        guard let sock = PosixUdpSocket(isIPv6: false, bindAddress: nil, port: 0, enableBroadcast: true) else {
            return []
        }
        defer { sock.close() }

        let targets = PosixUdpSocket.detectLocalBroadcastAddresses()
        let sendWave = {
            for bcast in targets {
                sock.send(magicData, to: UdpEndpoint(host: bcast, port: UInt16(AppConstants.discoveryPort), isIPv6: false))
            }
        }

        let start = UltraLinkProtocol.nowEpochMs()
        let deadline = start + Int64(max(650, timeoutMs))
        sendWave()
        var sentWave2 = false

        while UltraLinkProtocol.nowEpochMs() < deadline {
            if !sentWave2 && (UltraLinkProtocol.nowEpochMs() - start) >= 280 {
                sendWave()
                sentWave2 = true
            }
            let remain = max(50, min(220, Int32(deadline - UltraLinkProtocol.nowEpochMs())))
            guard let pkt = sock.receive(maxBytes: 4096, timeoutMs: remain) else { continue }
            guard let obj = try? JSONSerialization.jsonObject(with: pkt.data) as? [String: Any] else { continue }

            // Skip phone hosts; this iOS app controls PCs
            if let devType = obj["deviceType"] as? String, devType.lowercased() == "phone" {
                continue
            }

            var ep = HostEndpoint()
            ep.hostName = (obj["hostName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? pkt.from.host
            if ep.hostName.isEmpty { ep.hostName = pkt.from.host }
            ep.deviceId = (obj["deviceId"] as? String) ?? ""
            let jsonLan = (obj["lanIp"] as? String) ?? ""
            ep.lanIp = jsonLan.isEmpty ? pkt.from.host : jsonLan
            ep.publicIpv6 = (obj["publicIpv6"] as? String) ?? ""
            ep.macAddress = (obj["macAddress"] as? String) ?? ""
            ep.coordPort = (obj["coordPort"] as? Int) ?? AppConstants.defaultCoordPort
            ep.udpPort = (obj["udpPort"] as? Int) ?? AppConstants.defaultUdpPort
            ep.sunshineReady = (obj["sunshineReady"] as? Bool) ?? true
            ep.isP2p = false
            ep.isOnline = true
            ep.liveRouteTag = "局域网"
            found[ep.stableKey] = ep
        }

        return Array(found.values).sorted { $0.hostName.localizedCaseInsensitiveCompare($1.hostName) == .orderedAscending }
    }
}
