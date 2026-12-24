import Foundation
import UIKit

public struct ScreenWallFeedState {
    public var image: UIImage?
    public var isLive: Bool = false
    public var fps: Int = 0
    public var kbps: Int = 0
    public var resTag: String = "540P"
    public var statusText: String = "连接中..."

    public var throughputText: String {
        if kbps >= 1024 {
            return String(format: "%.1f MB/s", Double(kbps) / 1024.0)
        }
        return "\(max(0, kbps)) KB/s"
    }
}

/// 1:1 Swift port of Android ScreenWallStreamClient.java:
/// Connects to GET /api/v1/screen-wall/stream (multipart/x-mixed-replace MJPEG),
/// supports LAN <-> IPv6 automatic failover, black-frame filtering on initial connect,
/// live FPS / KB/s / resolution telemetry, and zero-flash cached frames across quality switches.
@MainActor
public final class ScreenWallStreamClient: ObservableObject {
    @Published public private(set) var feeds: [String: ScreenWallFeedState] = [:]

    private var workers: [String: FeedWorker] = [:]
    private var currentQuality: WallQualityMode = .standard
    private var currentFps: Int = 30
    private var activeEndpoints: [HostEndpoint] = []

    public init() {}

    public func syncFeeds(endpoints: [HostEndpoint], quality: WallQualityMode, fps: Int) {
        let paramsChanged = (quality != currentQuality || fps != currentFps)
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
            if paramsChanged, let existing = workers[key] {
                existing.stop()
                workers.removeValue(forKey: key)
            }
            if workers[key] == nil {
                let prevImage = feeds[key]?.image
                if feeds[key] == nil {
                    feeds[key] = ScreenWallFeedState(image: prevImage, isLive: false, fps: 0, kbps: 0, resTag: quality.resTag, statusText: "连接中...")
                }
                let worker = FeedWorker(
                    endpoint: ep,
                    quality: quality,
                    fps: fps,
                    hadCachedFrame: prevImage != nil
                ) { [weak self] update in
                    Task { @MainActor [weak self] in
                        guard let self = self else { return }
                        var cur = self.feeds[key] ?? ScreenWallFeedState()
                        if let img = update.image { cur.image = img }
                        cur.isLive = update.isLive
                        cur.fps = update.fps
                        cur.kbps = update.kbps
                        cur.resTag = update.resTag
                        cur.statusText = update.statusText
                        self.feeds[key] = cur
                    }
                }
                workers[key] = worker
                worker.start()
            }
        }
    }

    public func stopAll() {
        for (_, w) in workers { w.stop() }
        workers.removeAll()
        for key in Array(feeds.keys) {
            feeds[key]?.isLive = false
            feeds[key]?.statusText = "已暂停"
        }
    }

    public func cachedImage(for stableKey: String) -> UIImage? {
        feeds[stableKey]?.image
    }
}

private final class FeedWorker: NSObject, URLSessionDataDelegate {
    struct Update {
        var image: UIImage?
        var isLive: Bool
        var fps: Int
        var kbps: Int
        var resTag: String
        var statusText: String
    }

    private let endpoint: HostEndpoint
    private let quality: WallQualityMode
    private let targetFps: Int
    private let onUpdate: (Update) -> Void

    private let lock = NSLock()
    private var stopped = false
    private var session: URLSession?
    private var currentTask: URLSessionDataTask?
    private var candidateUrls: [URL] = []
    private var urlIndex = 0
    private var backoffMs: Int = 1200

    // Incremental MJPEG parser state
    private var rxBuffer = Data()
    private var expectedBodyLength: Int? = nil
    private var isLive = false
    private var framesInWindow = 0
    private var bytesInWindow = 0
    private var windowStartMs = UltraLinkProtocol.nowEpochMs()
    private var lastFps = 0
    private var lastKbps = 0
    private var lastResTag: String
    private var lastUiEmitMs: Int64 = 0

    init(endpoint: HostEndpoint, quality: WallQualityMode, fps: Int, hadCachedFrame: Bool, onUpdate: @escaping (Update) -> Void) {
        self.endpoint = endpoint
        self.quality = quality
        self.targetFps = fps
        self.lastResTag = quality.resTag
        self.isLive = hadCachedFrame
        self.onUpdate = onUpdate
        super.init()
        self.candidateUrls = buildCandidateUrls()
    }

    func start() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 4.5
        cfg.timeoutIntervalForResource = 0
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        self.session = URLSession(configuration: cfg, delegate: self, delegateQueue: queue)
        connectNext()
    }

    func stop() {
        lock.lock()
        stopped = true
        let t = currentTask
        let s = session
        currentTask = nil
        session = nil
        lock.unlock()
        t?.cancel()
        s?.invalidateAndCancel()
    }

    private func isStopped() -> Bool {
        lock.lock()
        let v = stopped
        lock.unlock()
        return v
    }

    private func buildCandidateUrls() -> [URL] {
        var hosts: [String] = []
        let lan = endpoint.lanIp.trimmingCharacters(in: CharacterSet(charactersIn: " []\r\n\t"))
        let v6 = endpoint.publicIpv6.trimmingCharacters(in: CharacterSet(charactersIn: " []\r\n\t"))
        if endpoint.isP2p {
            if !v6.isEmpty { hosts.append("[\(v6)]") }
            if !lan.isEmpty { hosts.append(lan) }
        } else {
            if !lan.isEmpty { hosts.append(lan) }
            if !v6.isEmpty { hosts.append("[\(v6)]") }
        }
        let port = endpoint.coordPort > 0 ? endpoint.coordPort : AppConstants.defaultCoordPort
        let qAuth = endpoint.auth.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let qCid = HostApiClient.clientDeviceId().addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let qName = HostApiClient.clientDeviceName().addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "iPhone"
        let qVer = AppConstants.appVersion.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "2.1.259a"

        return hosts.compactMap { h in
            URL(string: "http://\(h):\(port)/api/v1/screen-wall/stream?fps=\(targetFps)&quality=\(quality.rawValue)&auth=\(qAuth)&clientId=\(qCid)&clientName=\(qName)&clientOs=iOS&clientVer=\(qVer)")
        }
    }

    private func connectNext() {
        guard !isStopped(), !candidateUrls.isEmpty else { return }
        let url = candidateUrls[urlIndex % candidateUrls.count]
        rxBuffer.removeAll(keepingCapacity: true)
        expectedBodyLength = nil

        var req = URLRequest(url: url)
        req.timeoutInterval = 3.2
        req.setValue("close", forHTTPHeaderField: "Connection")

        lock.lock()
        guard !stopped, let sess = session else {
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
            if http.statusCode == 401 || http.statusCode == 403 {
                onUpdate(Update(image: nil, isLive: false, fps: 0, kbps: 0, resTag: lastResTag, statusText: "需要访问密码"))
                stop()
                completionHandler(.cancel)
                return
            }
            if http.statusCode != 200 {
                completionHandler(.cancel)
                return
            }
            backoffMs = 1200
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !isStopped() else { return }
        rxBuffer.append(data)
        if rxBuffer.count > 6 * 1024 * 1024 {
            rxBuffer.removeAll(keepingCapacity: false)
            expectedBodyLength = nil
            return
        }
        drainMultipartFrames()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard !isStopped() else { return }
        urlIndex += 1
        let delayMs = (urlIndex < candidateUrls.count) ? 200 : backoffMs
        backoffMs = min(5000, backoffMs * 2)
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(delayMs)) { [weak self] in
            self?.connectNext()
        }
    }

    private func drainMultipartFrames() {
        let crlf2 = Data([0x0D, 0x0A, 0x0D, 0x0A])
        let lf2 = Data([0x0A, 0x0A])

        while true {
            if let bodyLen = expectedBodyLength {
                guard rxBuffer.count >= bodyLen else { return }
                let jpegData = rxBuffer.prefix(bodyLen)
                rxBuffer.removeFirst(bodyLen)
                expectedBodyLength = nil
                handleDecodedJpeg(Data(jpegData))
            } else {
                // Find end of multipart headers
                let headerEnd: Range<Data.Index>?
                if let r = rxBuffer.range(of: crlf2) {
                    headerEnd = r
                } else if let r = rxBuffer.range(of: lf2) {
                    headerEnd = r
                } else {
                    return
                }
                guard let endRange = headerEnd else { return }
                let headerData = rxBuffer[rxBuffer.startIndex..<endRange.lowerBound]
                rxBuffer.removeSubrange(rxBuffer.startIndex..<endRange.upperBound)

                if let headerStr = String(data: headerData, encoding: .isoLatin1) {
                    for line in headerStr.split(whereSeparator: \.isNewline) {
                        let lower = line.lowercased()
                        if lower.hasPrefix("content-length:") {
                            let valStr = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                            if let len = Int(valStr), len > 0 && len <= 4 * 1024 * 1024 {
                                expectedBodyLength = len
                            }
                            break
                        }
                    }
                }
            }
        }
    }

    private func handleDecodedJpeg(_ data: Data) {
        guard let img = UIImage(data: data) else { return }
        if !isLive && Self.isNearlyBlack(img) {
            return
        }
        isLive = true
        framesInWindow += 1
        bytesInWindow += data.count

        let maxDim = max(Int(img.size.width * img.scale), Int(img.size.height * img.scale))
        if maxDim >= 1700 { lastResTag = "1080P" }
        else if maxDim >= 1150 { lastResTag = "720P" }
        else if maxDim >= 840 { lastResTag = "540P" }
        else { lastResTag = "360P" }

        let now = UltraLinkProtocol.nowEpochMs()
        let elapsed = now - windowStartMs
        if elapsed >= 1000 {
            lastFps = max(1, min(60, Int(round(Double(framesInWindow) * 1000.0 / Double(elapsed)))))
            lastKbps = Int((Double(bytesInWindow) / 1024.0) * 1000.0 / Double(elapsed))
            framesInWindow = 0
            bytesInWindow = 0
            windowStartMs = now
        }

        // Light UI backpressure at >= 15ms intervals (~66fps cap)
        if now - lastUiEmitMs >= 15 {
            lastUiEmitMs = now
            onUpdate(Update(
                image: img,
                isLive: true,
                fps: max(1, lastFps),
                kbps: lastKbps,
                resTag: lastResTag,
                statusText: "LIVE"
            ))
        }
    }

    /// 3x3 interior grid check matching Android's black-frame filter on DWM mode switches.
    private static func isNearlyBlack(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage, cg.width >= 8, cg.height >= 8 else { return false }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var pixel = [UInt8](repeating: 0, count: 4)
        let w = cg.width, h = cg.height
        let xs = [w / 4, w / 2, (w * 3) / 4]
        let ys = [h / 4, h / 2, (h * 3) / 4]

        for y in ys {
            for x in xs {
                guard let ctx = CGContext(
                    data: &pixel,
                    width: 1,
                    height: 1,
                    bitsPerComponent: 8,
                    bytesPerRow: 4,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) else { return false }
                ctx.draw(cg, in: CGRect(x: -x, y: -(h - 1 - y), width: w, height: h))
                if pixel[0] > 6 || pixel[1] > 6 || pixel[2] > 6 {
                    return false
                }
            }
        }
        return true
    }
}
