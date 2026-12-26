import Foundation
import UIKit

public struct ScreenWallFeedState {
    public var image: UIImage?
    public var isLive: Bool = false
    public var fps: Int = 0
    public var kbps: Int = 0
    public var width: Int = 0
    public var height: Int = 0
    public var resTag: String = "540P"
    public var statusText: String = "连接中..."
    public var authRequired: Bool = false
    public var forbidden: Bool = false

    public var throughputText: String {
        if kbps >= 1024 {
            return String(format: "%.1f MB/s", Double(kbps) / 1024.0)
        }
        return "\(max(0, kbps)) KB/s"
    }
}

/// Robust Multi-Quality & Multi-FPS (5~60fps) MJPEG Live Screen Wall client for iOS.
/// - Connects to GET /api/v1/screen-wall/stream (multipart/x-mixed-replace; boundary=novalinkframe)
/// - Strict RFC-3986 query escaping (fixes corrupted auth codes / device names with +, &, =, #)
/// - Worker URL/parameter signature diffing (restarts automatically when LAN IP, IPv6, port, or auth updates)
/// - Generation-guarded callbacks (stale cancelled workers can never clobber resumed/updated state)
/// - Hardened multipart parser supporting Content-Length, X-Frame-Width/Height, and JPEG SOI/EOI fallback
/// - Off-main-thread JPEG decoding (`preparingForDisplay()`) + bounded black-frame filter (never sticks forever on dark desktops)
@MainActor
public final class ScreenWallStreamClient: ObservableObject {
    @Published public private(set) var feeds: [String: ScreenWallFeedState] = [:]

    private var workers: [String: FeedWorker] = [:]
    private var currentQuality: WallQualityMode = .standard
    private var currentFps: Int = 30
    private var activeEndpoints: [HostEndpoint] = []

    public init() {}

    public func syncFeeds(endpoints: [HostEndpoint], quality: WallQualityMode, fps: Int) {
        currentQuality = quality
        currentFps = fps
        activeEndpoints = endpoints

        let wantedKeys = Set(endpoints.map(\.stableKey))
        for key in Array(workers.keys) where !wantedKeys.contains(key) {
            workers[key]?.stop()
            workers.removeValue(forKey: key)
        }

        for ep in endpoints {
            let key = ep.stableKey
            let resolvedAuth = Self.resolvedAuth(for: ep)
            let urls = Self.buildCandidateUrls(for: ep, auth: resolvedAuth, quality: quality, fps: fps)

            guard !urls.isEmpty else {
                workers[key]?.stop()
                workers.removeValue(forKey: key)
                var cur = feeds[key] ?? ScreenWallFeedState(resTag: quality.resTag)
                cur.isLive = false
                cur.statusText = "缺少可用地址"
                cur.authRequired = false
                feeds[key] = cur
                continue
            }

            let signature = "\(quality.rawValue)|\(fps)|\(urls.map(\.absoluteString).joined(separator: "|"))"
            if let existing = workers[key], existing.signature == signature, !existing.isStopped {
                continue
            }

            // Replace old worker cleanly when URL, auth, quality, or FPS changes
            workers[key]?.stop()
            workers.removeValue(forKey: key)

            let prevImage = feeds[key]?.image
            var initial = feeds[key] ?? ScreenWallFeedState(image: prevImage, resTag: quality.resTag)
            initial.resTag = prevImage != nil ? initial.resTag : quality.resTag
            initial.authRequired = false
            initial.forbidden = false
            if prevImage == nil {
                initial.isLive = false
                initial.statusText = "连接中..."
            }
            feeds[key] = initial

            let workerId = UUID()
            let worker = FeedWorker(
                id: workerId,
                signature: signature,
                candidateUrls: urls,
                quality: quality,
                fps: fps,
                hadCachedFrame: prevImage != nil
            ) { [weak self] update in
                Task { @MainActor [weak self] in
                    guard let self = self else { return }
                    // Ignore stale updates from stopped/replaced workers
                    guard let current = self.workers[key], current.id == workerId else { return }
                    var cur = self.feeds[key] ?? ScreenWallFeedState(resTag: quality.resTag)
                    if let img = update.image { cur.image = img }
                    cur.isLive = update.isLive
                    cur.fps = update.fps
                    cur.kbps = update.kbps
                    if update.width > 0 { cur.width = update.width }
                    if update.height > 0 { cur.height = update.height }
                    cur.resTag = update.resTag
                    cur.statusText = update.statusText
                    cur.authRequired = update.authRequired
                    cur.forbidden = update.forbidden
                    self.feeds[key] = cur
                }
            }
            workers[key] = worker
            worker.start()
        }
    }

    /// Forces full reconnection for all online hosts (including hosts previously halted by 401/403).
    public func forceRetryAll(endpoints: [HostEndpoint], quality: WallQualityMode, fps: Int) {
        for (_, w) in workers { w.stop() }
        workers.removeAll()
        syncFeeds(endpoints: endpoints, quality: quality, fps: fps)
    }

    public func stopAll() {
        for (_, w) in workers { w.stop() }
        workers.removeAll()
        for key in Array(feeds.keys) {
            feeds[key]?.isLive = false
            feeds[key]?.fps = 0
            feeds[key]?.kbps = 0
            feeds[key]?.statusText = "已暂停"
        }
    }

    public func cachedImage(for stableKey: String) -> UIImage? {
        feeds[stableKey]?.image
    }

    private static func resolvedAuth(for ep: HostEndpoint) -> String {
        let trimmed = ep.auth.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let cleanId = ep.deviceId.filter(\.isNumber)
        if !cleanId.isEmpty, let cached = UserDefaults.standard.string(forKey: "auth_\(cleanId)")?.trimmingCharacters(in: .whitespacesAndNewlines), !cached.isEmpty {
            return cached
        }
        return ""
    }

    private static let queryValueAllowed: CharacterSet = {
        var cs = CharacterSet.urlQueryAllowed
        cs.remove(charactersIn: "+&=#;/?:@")
        return cs
    }()

    private static func encodeQueryValue(_ raw: String) -> String {
        raw.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? ""
    }

    private static func buildCandidateUrls(for ep: HostEndpoint, auth: String, quality: WallQualityMode, fps: Int) -> [URL] {
        var hosts: [String] = []
        let lan = ep.lanIp.trimmingCharacters(in: CharacterSet(charactersIn: " []\r\n\t"))
        let v6 = ep.publicIpv6.trimmingCharacters(in: CharacterSet(charactersIn: " []\r\n\t"))
        if ep.isP2p {
            if !v6.isEmpty { hosts.append("[\(v6)]") }
            if !lan.isEmpty { hosts.append(lan) }
        } else {
            if !lan.isEmpty { hosts.append(lan) }
            if !v6.isEmpty { hosts.append("[\(v6)]") }
        }
        // Deduplicate while preserving preference order
        var uniqueHosts: [String] = []
        var seen = Set<String>()
        for h in hosts where seen.insert(h.lowercased()).inserted {
            uniqueHosts.append(h)
        }

        let port = ep.coordPort > 0 ? ep.coordPort : AppConstants.defaultCoordPort
        let qParts: [String] = [
            "fps=\(fps)",
            "quality=\(encodeQueryValue(quality.rawValue))",
            "auth=\(encodeQueryValue(auth))",
            "clientId=\(encodeQueryValue(HostApiClient.clientDeviceId()))",
            "clientName=\(encodeQueryValue(HostApiClient.clientDeviceName()))",
            "clientOs=iOS",
            "clientVer=\(encodeQueryValue(AppConstants.appVersion))"
        ]
        let query = qParts.joined(separator: "&")

        return uniqueHosts.compactMap { h in
            URL(string: "http://\(h):\(port)/api/v1/screen-wall/stream?\(query)")
        }
    }
}

private final class FeedWorker: NSObject, URLSessionDataDelegate {
    struct Update {
        var image: UIImage?
        var isLive: Bool
        var fps: Int
        var kbps: Int
        var width: Int
        var height: Int
        var resTag: String
        var statusText: String
        var authRequired: Bool = false
        var forbidden: Bool = false
    }

    let id: UUID
    let signature: String

    private let candidateUrls: [URL]
    private let quality: WallQualityMode
    private let targetFps: Int
    private let onUpdate: (Update) -> Void

    private let lock = NSLock()
    private var _stopped = false
    private var session: URLSession?
    private var currentTask: URLSessionDataTask?
    private var urlIndex = 0
    private var backoffMs: Int = 900
    private var retryWork: DispatchWorkItem?
    private var gotFrameThisAttempt = false

    // Incremental MJPEG parser state
    private enum ParseState {
        case header
        case fixedBody(Int)
        case scanJpegEnd
    }
    private var parseState: ParseState = .header
    private var rxBuffer = Data()
    private var lastFrameWidth: Int = 0
    private var lastFrameHeight: Int = 0

    private var isLive = false
    private var skippedBlackCount = 0
    private var workerStartMs = UltraLinkProtocol.nowEpochMs()
    private var framesInWindow = 0
    private var bytesInWindow = 0
    private var windowStartMs = UltraLinkProtocol.nowEpochMs()
    private var lastFps = 0
    private var lastKbps = 0
    private var lastResTag: String
    private var lastUiEmitMs: Int64 = 0

    private static let crlf2 = Data([0x0D, 0x0A, 0x0D, 0x0A])
    private static let lf2 = Data([0x0A, 0x0A])
    private static let jpegSoi = Data([0xFF, 0xD8])
    private static let jpegEoi = Data([0xFF, 0xD9])

    var isStopped: Bool {
        lock.lock()
        let v = _stopped
        lock.unlock()
        return v
    }

    init(id: UUID, signature: String, candidateUrls: [URL], quality: WallQualityMode, fps: Int, hadCachedFrame: Bool, onUpdate: @escaping (Update) -> Void) {
        self.id = id
        self.signature = signature
        self.candidateUrls = candidateUrls
        self.quality = quality
        self.targetFps = fps
        self.lastResTag = quality.resTag
        self.isLive = hadCachedFrame
        self.onUpdate = onUpdate
        super.init()
    }

    func start() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 10.0
        cfg.timeoutIntervalForResource = 0
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpShouldUsePipelining = false
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        self.session = URLSession(configuration: cfg, delegate: self, delegateQueue: queue)
        connectNext()
    }

    func stop() {
        lock.lock()
        if _stopped {
            lock.unlock()
            return
        }
        _stopped = true
        let work = retryWork
        retryWork = nil
        let t = currentTask
        let s = session
        currentTask = nil
        session = nil
        lock.unlock()
        work?.cancel()
        t?.cancel()
        s?.invalidateAndCancel()
    }

    private func connectNext() {
        guard !isStopped, !candidateUrls.isEmpty else { return }
        let url = candidateUrls[urlIndex % candidateUrls.count]
        rxBuffer.removeAll(keepingCapacity: true)
        parseState = .header
        gotFrameThisAttempt = false

        var req = URLRequest(url: url)
        req.timeoutInterval = 10.0
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        req.setValue("multipart/x-mixed-replace, image/jpeg", forHTTPHeaderField: "Accept")

        lock.lock()
        guard !_stopped, let sess = session else {
            lock.unlock()
            return
        }
        let task = sess.dataTask(with: req)
        currentTask = task
        lock.unlock()
        task.resume()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 401 {
                onUpdate(Update(image: nil, isLive: false, fps: 0, kbps: 0, width: 0, height: 0, resTag: lastResTag, statusText: "需要访问密码", authRequired: true))
                completionHandler(.cancel)
                stop()
                return
            }
            if http.statusCode == 403 {
                onUpdate(Update(image: nil, isLive: false, fps: 0, kbps: 0, width: 0, height: 0, resTag: lastResTag, statusText: "电脑已关闭远程权限", forbidden: true))
                completionHandler(.cancel)
                stop()
                return
            }
            if http.statusCode != 200 {
                onUpdate(Update(image: nil, isLive: false, fps: 0, kbps: 0, width: 0, height: 0, resTag: lastResTag, statusText: "HTTP \(http.statusCode) · 重试中"))
                completionHandler(.cancel)
                return
            }
            backoffMs = 900
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !isStopped else { return }
        rxBuffer.append(data)
        // Guard against runaway memory if peer emits malformed garbage
        if rxBuffer.count > 8 * 1024 * 1024 {
            rxBuffer.removeAll(keepingCapacity: false)
            parseState = .header
            return
        }
        drainMultipartFrames()
        // Compact slice storage periodically so Data.startIndex never grows unboundedly
        if rxBuffer.startIndex > 65536 {
            rxBuffer = Data(rxBuffer)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard !isStopped else { return }
        if isLive && !gotFrameThisAttempt {
            isLive = false
        }
        let reason: String
        if let nsErr = error as NSError?, nsErr.code == NSURLErrorTimedOut {
            reason = "连接超时，重试中..."
        } else if let nsErr = error as NSError?, nsErr.code == NSURLErrorCannotConnectToHost {
            reason = "端口不可达，重试中..."
        } else {
            reason = "重连中..."
        }
        onUpdate(Update(image: nil, isLive: false, fps: 0, kbps: 0, width: lastFrameWidth, height: lastFrameHeight, resTag: lastResTag, statusText: reason))

        let prevHadFrame = gotFrameThisAttempt
        if prevHadFrame {
            backoffMs = 900
        } else {
            urlIndex = (urlIndex + 1) % max(1, candidateUrls.count)
        }

        let delayMs: Int
        if !prevHadFrame && candidateUrls.count > 1 && urlIndex != 0 {
            delayMs = 180
        } else {
            delayMs = backoffMs
            backoffMs = min(4500, Int(Double(backoffMs) * 1.6))
        }

        let work = DispatchWorkItem { [weak self] in
            self?.connectNext()
        }
        lock.lock()
        guard !_stopped else { lock.unlock(); return }
        retryWork?.cancel()
        retryWork = work
        lock.unlock()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(delayMs), execute: work)
    }

    private func drainMultipartFrames() {
        while true {
            switch parseState {
            case .header:
                // Find end of multipart headers (\r\n\r\n or \n\n)
                let endRange: Range<Data.Index>?
                if let r1 = rxBuffer.range(of: Self.crlf2), let r2 = rxBuffer.range(of: Self.lf2) {
                    endRange = r1.lowerBound <= r2.lowerBound ? r1 : r2
                } else if let r1 = rxBuffer.range(of: Self.crlf2) {
                    endRange = r1
                } else if let r2 = rxBuffer.range(of: Self.lf2) {
                    endRange = r2
                } else {
                    return
                }
                guard let headerEnd = endRange else { return }
                let headerSlice = rxBuffer[rxBuffer.startIndex..<headerEnd.lowerBound]
                rxBuffer.removeSubrange(rxBuffer.startIndex..<headerEnd.upperBound)

                guard let headerStr = String(data: headerSlice, encoding: .isoLatin1) else { continue }
                let lowerAll = headerStr.lowercased()
                let looksValid = lowerAll.contains("novalinkframe") || lowerAll.contains("content-type:") || lowerAll.contains("content-length:")
                if !looksValid {
                    // Resync: ignore spurious header-like binary bytes after a malformed chunk
                    continue
                }

                var parsedLen: Int? = nil
                var parsedW = 0
                var parsedH = 0
                for rawLine in headerStr.split(whereSeparator: \.isNewline) {
                    let line = rawLine.trimmingCharacters(in: .whitespaces)
                    let lower = line.lowercased()
                    if lower.hasPrefix("content-length:") {
                        let val = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                        if let len = Int(val), len > 0 && len <= 6 * 1024 * 1024 {
                            parsedLen = len
                        }
                    } else if lower.hasPrefix("x-frame-width:") {
                        let val = line.dropFirst("x-frame-width:".count).trimmingCharacters(in: .whitespaces)
                        parsedW = Int(val) ?? 0
                    } else if lower.hasPrefix("x-frame-height:") {
                        let val = line.dropFirst("x-frame-height:".count).trimmingCharacters(in: .whitespaces)
                        parsedH = Int(val) ?? 0
                    }
                }
                if parsedW > 0 { lastFrameWidth = parsedW }
                if parsedH > 0 { lastFrameHeight = parsedH }

                if let len = parsedLen {
                    parseState = .fixedBody(len)
                } else {
                    parseState = .scanJpegEnd
                }

            case .fixedBody(let bodyLen):
                guard rxBuffer.count >= bodyLen else { return }
                let start = rxBuffer.startIndex
                let end = rxBuffer.index(start, offsetBy: bodyLen)
                let frameBytes = Data(rxBuffer[start..<end])
                rxBuffer.removeSubrange(start..<end)
                parseState = .header
                handleDecodedJpeg(frameBytes)

            case .scanJpegEnd:
                guard let soi = rxBuffer.range(of: Self.jpegSoi) else {
                    if rxBuffer.count > 2 {
                        rxBuffer.removeSubrange(rxBuffer.startIndex..<rxBuffer.index(rxBuffer.endIndex, offsetBy: -2))
                    }
                    return
                }
                if soi.lowerBound > rxBuffer.startIndex {
                    rxBuffer.removeSubrange(rxBuffer.startIndex..<soi.lowerBound)
                }
                let searchStart = rxBuffer.index(rxBuffer.startIndex, offsetBy: min(2, rxBuffer.count))
                guard let eoi = rxBuffer.range(of: Self.jpegEoi, in: searchStart..<rxBuffer.endIndex) else { return }
                let frameBytes = Data(rxBuffer[rxBuffer.startIndex..<eoi.upperBound])
                rxBuffer.removeSubrange(rxBuffer.startIndex..<eoi.upperBound)
                parseState = .header
                handleDecodedJpeg(frameBytes)
            }
        }
    }

    private func handleDecodedJpeg(_ data: Data) {
        guard data.count > 128, let rawImg = UIImage(data: data) else { return }
        let now = UltraLinkProtocol.nowEpochMs()

        // Only filter transient black DWM frames briefly on initial connect so dark/OLED/lock desktops always render
        if !isLive && skippedBlackCount < 6 && (now - workerStartMs) < 2200 && Self.isNearlyBlack(rawImg) {
            skippedBlackCount += 1
            return
        }

        // Pre-decode on this worker queue so SwiftUI Image rendering never stalls the main thread at 60fps
        let readyImg = rawImg.preparingForDisplay() ?? rawImg

        isLive = true
        gotFrameThisAttempt = true
        skippedBlackCount = 0
        framesInWindow += 1
        bytesInWindow += data.count

        let pixelW = lastFrameWidth > 0 ? lastFrameWidth : (rawImg.cgImage?.width ?? Int(rawImg.size.width * rawImg.scale))
        let pixelH = lastFrameHeight > 0 ? lastFrameHeight : (rawImg.cgImage?.height ?? Int(rawImg.size.height * rawImg.scale))
        let maxDim = max(pixelW, pixelH)
        if maxDim >= 1700 { lastResTag = "1080P" }
        else if maxDim >= 1150 { lastResTag = "720P" }
        else if maxDim >= 840 { lastResTag = "540P" }
        else { lastResTag = "360P" }

        let elapsed = now - windowStartMs
        if elapsed >= 1000 {
            lastFps = max(1, min(60, Int(round(Double(framesInWindow) * 1000.0 / Double(elapsed)))))
            lastKbps = Int((Double(bytesInWindow) / 1024.0) * 1000.0 / Double(elapsed))
            framesInWindow = 0
            bytesInWindow = 0
            windowStartMs = now
        } else if lastFps == 0 {
            lastFps = max(1, min(60, targetFps))
        }

        // Light UI backpressure (~66fps cap)
        if now - lastUiEmitMs >= 15 {
            lastUiEmitMs = now
            onUpdate(Update(
                image: readyImg,
                isLive: true,
                fps: max(1, lastFps),
                kbps: lastKbps,
                width: pixelW,
                height: pixelH,
                resTag: lastResTag,
                statusText: "LIVE"
            ))
        }
    }

    /// Single-context 8x6 luminance check (fast & zero per-pixel CGContext churn).
    private static func isNearlyBlack(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage, cg.width >= 8, cg.height >= 8 else { return false }
        let sampleW = 8, sampleH = 6
        var pixels = [UInt8](repeating: 0, count: sampleW * sampleH * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: sampleW,
            height: sampleH,
            bitsPerComponent: 8,
            bytesPerRow: sampleW * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }
        ctx.interpolationQuality = .low
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))
        var i = 0
        while i < pixels.count {
            if pixels[i] > 8 || pixels[i + 1] > 8 || pixels[i + 2] > 8 {
                return false
            }
            i += 4
        }
        return true
    }
}
