import Foundation
import UIKit

/// HTTP & Wake-on-LAN API client for NovaLink PC PairingCoordinatorService (port 47991).
public enum HostApiClient {
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 30
        return URLSession(configuration: cfg)
    }()

    public static func clientDeviceId() -> String {
        let key = "novalink_ios_device_uuid"
        if let existing = UserDefaults.standard.string(forKey: key), !existing.isEmpty {
            return existing
        }
        let created = "ios_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased()
        UserDefaults.standard.set(created, forKey: key)
        return created
    }

    private static let nameLock = NSLock()
    private static var cachedDeviceName: String = "iPhone"

    @MainActor
    public static func captureDeviceName() {
        let name = UIDevice.current.name
        nameLock.lock()
        cachedDeviceName = name.isEmpty ? "iPhone" : name
        nameLock.unlock()
    }

    public static func clientDeviceName() -> String {
        nameLock.lock()
        let v = cachedDeviceName
        nameLock.unlock()
        return v
    }

    private static func formatUrlHost(_ host: String) -> String {
        let h = host.trimmingCharacters(in: CharacterSet(charactersIn: " []\r\n\t"))
        if h.contains(":") { return "[\(h)]" }
        return h
    }

    private static func baseUrl(for ep: HostEndpoint) -> String? {
        let h = ep.preferredHttpHost
        guard !h.isEmpty else { return nil }
        let port = ep.coordPort > 0 ? ep.coordPort : AppConstants.defaultCoordPort
        return "http://\(formatUrlHost(h)):\(port)"
    }

    // MARK: - Device Presence Heartbeat (Registers this iPhone/iPad cleanly as iOS on PC "全部设备")

    public static func sendHeartbeat(to ep: HostEndpoint, auth: String) async {
        guard let base = baseUrl(for: ep), let url = URL(string: "\(base)/api/v1/devices/heartbeat") else { return }
        let body: [String: Any] = [
            "deviceId": clientDeviceId(),
            "name": clientDeviceName(),
            "os": AppConstants.osName,
            "version": AppConstants.appVersion,
            "auth": auth.isEmpty ? ep.auth : auth
        ]
        guard let json = try? JSONSerialization.data(withJSONObject: body) else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = json
        _ = try? await session.data(for: req)
    }

    // MARK: - Screen Wall Single JPEG Frame

    public static func fetchScreenWallFrame(from ep: HostEndpoint, auth: String, quality: String = "sd") async -> UIImage? {
        guard let base = baseUrl(for: ep) else { return nil }
        let effectiveAuth = (auth.isEmpty ? ep.auth : auth).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        guard let url = URL(string: "\(base)/api/v1/screen-wall/frame?quality=\(quality)&auth=\(effectiveAuth)") else { return nil }
        do {
            let (data, resp) = try await session.data(from: url)
            if let http = resp as? HTTPURLResponse, http.statusCode == 200 {
                return UIImage(data: data)
            }
        } catch {}
        return nil
    }

    // MARK: - Remote Actions (lock / sleep / reboot / shutdown)

    public static func sendRemoteAction(to ep: HostEndpoint, auth: String, action: String) async -> (ok: Bool, message: String) {
        guard let base = baseUrl(for: ep), let url = URL(string: "\(base)/api/v1/remote-action") else {
            return (false, "主机地址不可达")
        }
        let body: [String: Any] = [
            "action": action,
            "auth": auth.isEmpty ? ep.auth : auth
        ]
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        do {
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let ok = (obj["ok"] as? Bool) ?? (code == 200)
                let msg = (obj["message"] as? String) ?? (obj["error"] as? String) ?? (ok ? "指令已发送" : "请求失败(\(code))")
                return (ok, msg)
            }
            return (code == 200, code == 200 ? "指令已发送" : "HTTP \(code)")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    // MARK: - Quick Launch Apps

    public static func fetchQuickLaunchApps(from ep: HostEndpoint, auth: String) async -> [QuickLaunchApp] {
        guard let base = baseUrl(for: ep) else { return [] }
        let a = (auth.isEmpty ? ep.auth : auth).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        guard let url = URL(string: "\(base)/api/v1/quicklaunch/list?auth=\(a)") else { return [] }
        do {
            let (data, _) = try await session.data(from: url)
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let arr = obj["apps"] as? [[String: Any]] else { return [] }
            return arr.compactMap { item in
                guard let id = item["id"] as? String, let name = item["name"] as? String else { return nil }
                return QuickLaunchApp(id: id, name: name, iconEmoji: (item["iconEmoji"] as? String) ?? "🚀")
            }
        } catch { return [] }
    }

    public static func runQuickLaunchApp(on ep: HostEndpoint, auth: String, appId: String) async -> Bool {
        guard let base = baseUrl(for: ep), let url = URL(string: "\(base)/api/v1/quicklaunch/run") else { return false }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["id": appId, "auth": auth.isEmpty ? ep.auth : auth])
        do {
            let (_, resp) = try await session.data(for: req)
            return (resp as? HTTPURLResponse)?.statusCode == 200
        } catch { return false }
    }

    // MARK: - Remote PowerShell Terminal

    public static func execRemoteCommand(on ep: HostEndpoint, auth: String, command: String) async -> String {
        guard let base = baseUrl(for: ep), let url = URL(string: "\(base)/api/v1/terminal/exec") else {
            return "无法连接主机 HTTP 坐标服务"
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["command": command, "auth": auth.isEmpty ? ep.auth : auth])
        do {
            let (data, _) = try await session.data(for: req)
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if (obj["ok"] as? Bool) == true {
                    let out = (obj["stdout"] as? String) ?? ""
                    let err = (obj["stderr"] as? String) ?? ""
                    let combined = (out + "\n" + err).trimmingCharacters(in: .whitespacesAndNewlines)
                    return combined.isEmpty ? "(执行完成，无输出)" : combined
                }
                return (obj["error"] as? String) ?? "执行失败"
            }
            return "响应解析失败"
        } catch {
            return "执行异常: \(error.localizedDescription)"
        }
    }

    // MARK: - Bidirectional File Transfer

    public static func listSharedFiles(from ep: HostEndpoint, auth: String) async throws -> [RemoteSharedFile] {
        guard let base = baseUrl(for: ep) else { throw URLError(.badURL) }
        let a = (auth.isEmpty ? ep.auth : auth).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        guard let url = URL(string: "\(base)/api/v1/files/list?auth=\(a)") else { throw URLError(.badURL) }
        let (data, resp) = try await session.data(from: url)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "NovaLink", code: code, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code)"])
        }
        if (obj["ok"] as? Bool) != true {
            let err = (obj["error"] as? String) ?? "访问被拒绝 (HTTP \(code))"
            throw NSError(domain: "NovaLink", code: code, userInfo: [NSLocalizedDescriptionKey: err])
        }
        let arr = (obj["files"] as? [[String: Any]]) ?? []
        return arr.compactMap { f in
            guard let id = f["id"] as? String, let name = f["name"] as? String else { return nil }
            let size = (f["size"] as? NSNumber)?.int64Value ?? 0
            let sizeText = (f["sizeText"] as? String) ?? ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
            let ts = (f["timestamp"] as? String) ?? ""
            return RemoteSharedFile(id: id, name: name, size: size, sizeText: sizeText, timestamp: ts)
        }
    }

    public static func downloadSharedFile(from ep: HostEndpoint, auth: String, file: RemoteSharedFile) async throws -> URL {
        guard let base = baseUrl(for: ep) else { throw URLError(.badURL) }
        let a = (auth.isEmpty ? ep.auth : auth).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let safeId = file.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? file.id
        guard let url = URL(string: "\(base)/api/v1/files/download/\(safeId)?auth=\(a)") else { throw URLError(.badURL) }
        let (tmpUrl, resp) = try await session.download(from: url)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            throw NSError(domain: "NovaLink", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "下载失败 HTTP \(http.statusCode)"])
        }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dstDir = docs.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dstDir, withIntermediateDirectories: true)
        let dst = dstDir.appendingPathComponent(file.name)
        try? FileManager.default.removeItem(at: dst)
        try FileManager.default.moveItem(at: tmpUrl, to: dst)
        return dst
    }

    public static func uploadFile(to ep: HostEndpoint, auth: String, fileName: String, fileData: Data) async throws {
        guard let base = baseUrl(for: ep) else { throw URLError(.badURL) }
        let a = (auth.isEmpty ? ep.auth : auth).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let n = fileName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "upload.bin"
        let p = clientDeviceName().addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "iPhone"
        guard let url = URL(string: "\(base)/api/v1/files/upload?name=\(n)&peer=\(p)&auth=\(a)") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let (data, resp) = try await session.upload(for: req, from: fileData)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code != 200 {
            let err = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw NSError(domain: "NovaLink", code: code, userInfo: [NSLocalizedDescriptionKey: err ?? "上传失败 HTTP \(code)"])
        }
    }

    // MARK: - Wake-on-LAN (Magic Packet UDP 9 & 7)

    public static func sendWakeOnLan(macAddress: String) -> Bool {
        let hex = macAddress.filter { $0.isHexDigit }
        guard hex.count == 12 else { return false }
        var macBytes: [UInt8] = []
        var idx = hex.startIndex
        for _ in 0..<6 {
            let next = hex.index(idx, offsetBy: 2)
            guard let b = UInt8(hex[idx..<next], radix: 16) else { return false }
            macBytes.append(b)
            idx = next
        }
        var pkt = Data(repeating: 0xFF, count: 6)
        for _ in 0..<16 { pkt.append(contentsOf: macBytes) }
        guard let sock = PosixUdpSocket(isIPv6: false, bindAddress: nil, port: 0, enableBroadcast: true) else { return false }
        defer { sock.close() }
        for bcast in PosixUdpSocket.detectLocalBroadcastAddresses() {
            sock.send(pkt, to: UdpEndpoint(host: bcast, port: 9, isIPv6: false))
            sock.send(pkt, to: UdpEndpoint(host: bcast, port: 7, isIPv6: false))
        }
        return true
    }
}
