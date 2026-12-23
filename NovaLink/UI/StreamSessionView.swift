import SwiftUI
import AVFoundation
import UIKit

/// Fullscreen 120Hz Hardware-Decoded Remote Desktop View with Direct Touch / Precision Trackpad,
/// Soft Keyboard Text Input, Shortcut Dock, Live Telemetry HUD, and Customizable Virtual Gaming Buttons.
public struct StreamSessionView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let endpoint: HostEndpoint

    @State private var client = NativeStreamClient()
    @State private var statusText: String = "正在建立 UltraLink v7 极速直连..."
    @State private var isConnected: Bool = false
    @State private var errorMessage: String? = nil
    @State private var stats = NativeStreamClient.Stats()
    @State private var hostWidth: Int = 2560
    @State private var hostHeight: Int = 1440

    @State private var showToolbar: Bool = false
    @State private var editVirtualKeys: Bool = false
    @State private var showTextBar: Bool = false
    @State private var inputText: String = ""
    @State private var audioMuted: Bool = false

    public init(endpoint: HostEndpoint) {
        self.endpoint = endpoint
    }

    public var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Hardware 120Hz Video Surface + Touch / Trackpad Input Layer
            VideoDisplaySurface(
                touchMode: store.touchMode,
                hostWidth: hostWidth,
                hostHeight: hostHeight,
                client: client,
                onLayerReady: { layer in
                    startStream(layer: layer)
                }
            )
            .ignoresSafeArea()

            // Customizable Virtual Gaming / PC Controls Overlay
            if isConnected && (store.virtualButtonsEnabled || editVirtualKeys) {
                VirtualControlsOverlayView(client: client, editMode: $editVirtualKeys)
                    .ignoresSafeArea()
            }

            // Live Telemetry HUD (Top-Left)
            if isConnected && store.showHud {
                VStack {
                    HStack {
                        HStack(spacing: 8) {
                            Text(stats.routeTag.isEmpty ? "⚡ UDP" : stats.routeTag)
                                .foregroundColor(NovaTheme.emerald)
                            Text("\(stats.fps) FPS")
                                .foregroundColor(.white)
                            Text("\(stats.rttMs) ms")
                                .foregroundColor(NovaTheme.cyan)
                            Text(String(format: "%.1f Mbps", Double(stats.bitrateKbps) / 1000.0))
                                .foregroundColor(.white.opacity(0.85))
                            Text(stats.codec)
                                .foregroundColor(.white.opacity(0.75))
                        }
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.black.opacity(0.58)))
                        Spacer()
                    }
                    .padding(.leading, 14)
                    .padding(.top, 10)
                    Spacer()
                }
                .allowsHitTesting(false)
            }

            // Floating Top-Right Quick Menu Trigger
            VStack {
                HStack {
                    Spacer()
                    Button {
                        withAnimation(.spring(response: 0.25)) {
                            showToolbar.toggle()
                        }
                    } label: {
                        Image(systemName: showToolbar ? "xmark" : "slider.horizontal.3")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(Color.black.opacity(0.60)).overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1)))
                    }
                    .padding(.trailing, 14)
                    .padding(.top, 10)
                }

                if showToolbar {
                    floatingControlBar
                        .padding(.horizontal, 14)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer()
            }

            // Inline Text / Chinese IME Sender Bar
            if showTextBar {
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        TextField("输入中文或英文发送到电脑...", text: $inputText)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { sendTextNow() }
                        Button("发送") { sendTextNow() }
                            .buttonStyle(.borderedProminent)
                        Button {
                            showTextBar = false
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.gray)
                                .font(.title3)
                        }
                    }
                    .padding(10)
                    .background(.ultraThinMaterial)
                }
            }

            // Connecting / Error Overlay
            if !isConnected {
                VStack(spacing: 14) {
                    if let err = errorMessage {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.system(size: 36))
                            .foregroundColor(NovaTheme.amber)
                        Text("连接中断")
                            .font(.headline)
                            .foregroundColor(.white)
                        Text(err)
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.8))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                        Button("返回工作台") { closeSession() }
                            .buttonStyle(.borderedProminent)
                    } else {
                        ProgressView()
                            .scaleEffect(1.25)
                            .tint(NovaTheme.cyan)
                        Text(endpoint.hostName)
                            .font(.headline)
                            .foregroundColor(.white)
                        Text(statusText)
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.8))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                        Button("取消连接") { closeSession() }
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.white.opacity(0.75))
                            .padding(.top, 6)
                    }
                }
                .padding(24)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(red: 0.06, green: 0.09, blue: 0.16).opacity(0.92)))
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            audioMuted = !store.enableAudio
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            client.stop()
        }
    }

    private var floatingControlBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                toolPill(icon: store.touchMode == .trackpad ? "hand.draw.fill" : "hand.tap.fill",
                         title: store.touchMode == .trackpad ? "触控板" : "直触") {
                    store.touchMode = store.touchMode == .trackpad ? .direct : .trackpad
                }
                toolPill(icon: "gamecontroller.fill", title: store.virtualButtonsEnabled ? "键位:开" : "键位:关",
                         highlighted: store.virtualButtonsEnabled) {
                    store.virtualButtonsEnabled.toggle()
                }
                toolPill(icon: "pencil.circle.fill", title: "自定义键位", highlighted: editVirtualKeys) {
                    store.virtualButtonsEnabled = true
                    editVirtualKeys.toggle()
                    showToolbar = false
                }
                toolPill(icon: "keyboard", title: "打字") {
                    showTextBar.toggle()
                    showToolbar = false
                }
                toolPill(icon: audioMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", title: audioMuted ? "静音" : "声音") {
                    audioMuted.toggle()
                    client.setAudioEnabled(!audioMuted)
                }
                toolPill(icon: "arrow.triangle.2.circlepath", title: "刷新画面") {
                    client.requestFastIdrThrottled()
                }

                // Quick Windows Shortcuts
                toolPill(icon: "square.grid.2x2.fill", title: "Win") { client.sendKeyCombo([0x5B]) }
                toolPill(icon: "rectangle.on.rectangle", title: "Alt+Tab") { client.sendKeyCombo([0x12, 0x09]) }
                toolPill(icon: "escape", title: "Esc") { client.sendKeyCombo([0x1B]) }
                toolPill(icon: "lock.shield", title: "Ctrl+Alt+Del") { client.sendKeyCombo([0x11, 0x12, 0x2E]) }

                Menu {
                    ForEach(QualityPreset.all) { p in
                        Button(p.title) {
                            store.qualityIndex = p.id
                            client.sendReconfig(preset: p)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles.tv")
                        Text(store.activePreset.title)
                    }
                    .font(.caption.weight(.bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.white.opacity(0.16)))
                }

                Button {
                    closeSession()
                } label: {
                    Label("断开", systemImage: "xmark.circle.fill")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(NovaTheme.crimson))
                }
            }
            .padding(8)
        }
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(red: 0.06, green: 0.10, blue: 0.18).opacity(0.90))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.16), lineWidth: 1))
        )
    }

    private func toolPill(icon: String, title: String, highlighted: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                Text(title)
            }
            .font(.caption.weight(.bold))
            .foregroundColor(.white)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Capsule().fill(highlighted ? NovaTheme.accent : Color.white.opacity(0.16)))
        }
    }

    private func startStream(layer: AVSampleBufferDisplayLayer) {
        client.onStatus = { msg in statusText = msg }
        client.onConnected = { w, h, _, _, _ in
            hostWidth = w
            hostHeight = h
            isConnected = true
        }
        client.onStatsUpdated = { s in stats = s }
        client.onDisconnected = { reason in
            isConnected = false
            errorMessage = reason
        }
        client.start(
            endpoint: endpoint,
            auth: endpoint.auth,
            preset: store.activePreset,
            preferHevc: store.preferHevc,
            enableAudio: store.enableAudio,
            customRelay: store.customRelay,
            displayLayer: layer
        )
    }

    private func sendTextNow() {
        let t = inputText
        guard !t.isEmpty else { return }
        client.sendUnicodeText(t)
        inputText = ""
    }

    private func closeSession() {
        client.stop()
        store.activeStreamTarget = nil
        dismiss()
    }
}

// MARK: - UIKit AVSampleBufferDisplayLayer + Precision Trackpad / Direct Touch Surface

private struct VideoDisplaySurface: UIViewRepresentable {
    let touchMode: TouchControlMode
    let hostWidth: Int
    let hostHeight: Int
    let client: NativeStreamClient
    let onLayerReady: (AVSampleBufferDisplayLayer) -> Void

    func makeUIView(context: Context) -> StreamCanvasUIView {
        let view = StreamCanvasUIView()
        view.client = client
        view.touchMode = touchMode
        view.hostWidth = hostWidth
        view.hostHeight = hostHeight
        DispatchQueue.main.async {
            onLayerReady(view.displayLayer)
        }
        return view
    }

    func updateUIView(_ uiView: StreamCanvasUIView, context: Context) {
        uiView.touchMode = touchMode
        uiView.hostWidth = hostWidth
        uiView.hostHeight = hostHeight
    }
}

private final class StreamCanvasUIView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var displayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }

    weak var client: NativeStreamClient?
    var touchMode: TouchControlMode = .trackpad
    var hostWidth: Int = 2560
    var hostHeight: Int = 1440

    private var activeTouches: [UITouch: CGPoint] = [:]
    private var touchStartTime: TimeInterval = 0
    private var totalMoveDist: CGFloat = 0
    private var twoFingerStartCentroid: CGPoint = .zero
    private var twoFingerMoved: Bool = false
    private var directMouseDown: Bool = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isMultipleTouchEnabled = true
        displayLayer.videoGravity = .resizeAspect
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        isMultipleTouchEnabled = true
        displayLayer.videoGravity = .resizeAspect
    }

    private func videoRect() -> CGRect {
        let bw = bounds.width, bh = bounds.height
        guard bw > 1, bh > 1, hostWidth > 0, hostHeight > 0 else { return bounds }
        let aspect = CGFloat(hostWidth) / CGFloat(hostHeight)
        let w: CGFloat
        let h: CGFloat
        if bw / bh > aspect {
            h = bh
            w = h * aspect
        } else {
            w = bw
            h = w / aspect
        }
        return CGRect(x: (bw - w) * 0.5, y: (bh - h) * 0.5, width: w, height: h)
    }

    private func sendAbsolutePosition(for point: CGPoint) {
        let r = videoRect()
        let nx = max(0, min(1, (point.x - r.minX) / max(1, r.width)))
        let ny = max(0, min(1, (point.y - r.minY) / max(1, r.height)))
        let x = Int16(clamping: Int(round(nx * CGFloat(hostWidth))))
        let y = Int16(clamping: Int(round(ny * CGFloat(hostHeight))))
        client?.sendMousePosition(x: x, y: y, refW: Int16(clamping: hostWidth), refH: Int16(clamping: hostHeight))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            activeTouches[t] = t.location(in: self)
        }
        if activeTouches.count == 1, let first = touches.first {
            touchStartTime = first.timestamp
            totalMoveDist = 0
            twoFingerMoved = false
            if touchMode == .direct {
                sendAbsolutePosition(for: first.location(in: self))
                client?.sendMouseButton(down: true, button: 1)
                directMouseDown = true
            }
        } else if activeTouches.count == 2 {
            if directMouseDown {
                client?.sendMouseButton(down: false, button: 1)
                directMouseDown = false
            }
            let pts = Array(activeTouches.values)
            twoFingerStartCentroid = CGPoint(x: (pts[0].x + pts[1].x) * 0.5, y: (pts[0].y + pts[1].y) * 0.5)
            twoFingerMoved = false
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if activeTouches.count == 1, let t = touches.first, let prev = activeTouches[t] {
            let cur = t.location(in: self)
            let dx = cur.x - prev.x
            let dy = cur.y - prev.y
            totalMoveDist += hypot(dx, dy)
            activeTouches[t] = cur

            if touchMode == .trackpad {
                let speed: CGFloat = 1.65
                let ix = Int16(clamping: Int(round(dx * speed)))
                let iy = Int16(clamping: Int(round(dy * speed)))
                if ix != 0 || iy != 0 {
                    client?.sendTrackpadMove(dx: ix, dy: iy)
                }
            } else {
                sendAbsolutePosition(for: cur)
            }
        } else if activeTouches.count == 2 {
            for t in touches { activeTouches[t] = t.location(in: self) }
            let pts = Array(activeTouches.values)
            let curCentroid = CGPoint(x: (pts[0].x + pts[1].x) * 0.5, y: (pts[0].y + pts[1].y) * 0.5)
            let dy = curCentroid.y - twoFingerStartCentroid.y
            let dx = curCentroid.x - twoFingerStartCentroid.x
            if hypot(dx, dy) > 6 {
                twoFingerMoved = true
                let scrollY = Int16(clamping: Int(round(dy * 2.2)))
                let scrollX = Int16(clamping: Int(round(dx * 2.2)))
                if scrollY != 0 || scrollX != 0 {
                    client?.sendMouseScroll(dy: scrollY, dx: scrollX)
                }
                twoFingerStartCentroid = curCentroid
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        let countBefore = activeTouches.count
        for t in touches { activeTouches.removeValue(forKey: t) }

        if touchMode == .direct && directMouseDown && activeTouches.isEmpty {
            client?.sendMouseButton(down: false, button: 1)
            directMouseDown = false
        } else if touchMode == .trackpad {
            if countBefore == 1 && activeTouches.isEmpty && totalMoveDist < 12 {
                // Single-finger tap -> Left Click
                client?.sendMouseButton(down: true, button: 1)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
                    self?.client?.sendMouseButton(down: false, button: 1)
                }
            } else if countBefore == 2 && !twoFingerMoved {
                // Two-finger tap -> Right Click
                client?.sendMouseButton(down: true, button: 3)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
                    self?.client?.sendMouseButton(down: false, button: 3)
                }
            }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        activeTouches.removeAll()
        if directMouseDown {
            client?.sendMouseButton(down: false, button: 1)
            directMouseDown = false
        }
    }
}
