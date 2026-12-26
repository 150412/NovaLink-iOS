import SwiftUI
import PhotosUI
import UIKit

/// 1:1 SwiftUI port of Android Tab 0 (星驰工作台) + Full-Screen Slide-In DeviceDetailOverlayView.
public struct DevicesTabView: View {
    @EnvironmentObject private var store: AppStore

    @State private var onlineExpanded: Bool = true
    @State private var offlineExpanded: Bool = true
    @State private var refreshSpinAngle: Double = 0
    @State private var showQrScanner: Bool = false
    @State private var toastMsg: String? = nil

    public init() {}

    public var body: some View {
        DevicesTabContent(
            wallClient: store.screenWallClient,
            onlineExpanded: $onlineExpanded,
            offlineExpanded: $offlineExpanded,
            refreshSpinAngle: $refreshSpinAngle,
            showQrScanner: $showQrScanner,
            toastMsg: $toastMsg
        )
    }
}

private struct DevicesTabContent: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject var wallClient: ScreenWallStreamClient
    @Environment(\.colorScheme) private var scheme

    @Binding var onlineExpanded: Bool
    @Binding var offlineExpanded: Bool
    @Binding var refreshSpinAngle: Double
    @Binding var showQrScanner: Bool
    @Binding var toastMsg: String?

    var body: some View {
        let dark = (scheme == .dark)
        ZStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    // Editorial Header + Top-Right 2 Circular Glass Orbs
                    HStack(alignment: .center) {
                        EditorialHeaderView(eyebrow: "NOVALINK · ULTRALINK V7", title: "星驰工作台")
                        Spacer()
                        HStack(spacing: 10) {
                            NovaGlassContainer(spacing: 10) {
                                HStack(spacing: 10) {
                                    Button {
                                        withAnimation(.easeOut(duration: 0.42)) { refreshSpinAngle += 360 }
                                        showToast("正在扫描在线电脑...")
                                        Task { await store.scanLan() }
                                    } label: {
                                        Image(systemName: "arrow.clockwise")
                                            .font(.system(size: 15.5, weight: .semibold))
                                            .foregroundColor(NovaTheme.textPrimary(dark: dark))
                                            .rotationEffect(.degrees(refreshSpinAngle))
                                            .frame(width: 40, height: 40)
                                            .contentShape(Circle())
                                            .liquidGlassCircle(interactive: true)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("刷新设备列表")

                                    Button { showQrScanner = true } label: {
                                        Image(systemName: "qrcode.viewfinder")
                                            .font(.system(size: 17, weight: .semibold))
                                            .foregroundColor(NovaTheme.eyebrow(dark: dark))
                                            .frame(width: 40, height: 40)
                                            .contentShape(Circle())
                                            .liquidGlassCircle(interactive: true)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("扫码配对")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 2)
                    .padding(.top, 4)
                    .padding(.bottom, 18)

                    // Collapsible Section 1: 在线工作站
                    Button {
                        withAnimation(.easeOut(duration: 0.20)) { onlineExpanded.toggle() }
                    } label: {
                        HStack(spacing: 7) {
                            Circle().fill(NovaTheme.emerald).frame(width: 7, height: 7)
                            Text("在线工作站 · \(store.onlineHosts.count)")
                                .font(.system(size: 12.2, weight: .bold))
                                .tracking(0.5)
                                .foregroundColor(NovaTheme.textSecondary(dark: dark))
                            Image(systemName: "chevron.up")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(NovaTheme.textSecondary(dark: dark))
                                .rotationEffect(.degrees(onlineExpanded ? 0 : 180))
                            Spacer()
                            if store.isScanning { ProgressView().scaleEffect(0.75) }
                        }
                        .padding(.horizontal, 2)
                        .padding(.bottom, 10)
                    }
                    .buttonStyle(.plain)

                    if onlineExpanded {
                        if let hero = store.onlineHosts.first {
                            HeroWorkstationCard(
                                endpoint: hero,
                                feed: wallClient.feeds[hero.stableKey],
                                coverRevision: store.coverRevision,
                                screenWallEnabled: store.screenWallEnabled,
                                onConnect: { store.connect(to: hero) },
                                onDetail: { withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.23)) { store.detailHost = hero } }
                            )
                            .padding(.bottom, 14)

                            ForEach(Array(store.onlineHosts.dropFirst())) { ep in
                                CompactWorkstationCard(
                                    endpoint: ep,
                                    isOnline: true,
                                    feed: wallClient.feeds[ep.stableKey],
                                    coverRevision: store.coverRevision,
                                    screenWallEnabled: store.screenWallEnabled,
                                    onPrimary: { store.connect(to: ep) },
                                    onDetail: { withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.23)) { store.detailHost = ep } }
                                )
                                .padding(.bottom, 11)
                            }
                        }
                    }

                    // Collapsible Section 2: 离线设备
                    if !store.offlineHosts.isEmpty {
                        Button {
                            withAnimation(.easeOut(duration: 0.20)) { offlineExpanded.toggle() }
                        } label: {
                            HStack(spacing: 6) {
                                Text("离线设备 · \(store.offlineHosts.count)")
                                    .font(.system(size: 12.2, weight: .bold))
                                    .tracking(0.5)
                                    .foregroundColor(NovaTheme.textSecondary(dark: dark))
                                Image(systemName: "chevron.up")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(NovaTheme.textSecondary(dark: dark))
                                    .rotationEffect(.degrees(offlineExpanded ? 0 : 180))
                                Spacer()
                            }
                            .padding(.horizontal, 2)
                            .padding(.top, 14)
                            .padding(.bottom, 10)
                        }
                        .buttonStyle(.plain)

                        if offlineExpanded {
                            ForEach(store.offlineHosts) { ep in
                                CompactWorkstationCard(
                                    endpoint: ep,
                                    isOnline: false,
                                    feed: nil,
                                    coverRevision: store.coverRevision,
                                    screenWallEnabled: false,
                                    onPrimary: { wakeOfflineHost(ep) },
                                    onDetail: { withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.23)) { store.detailHost = ep } }
                                )
                                .padding(.bottom, 11)
                            }
                        }
                    }

                    // Empty State
                    if store.onlineHosts.isEmpty && store.offlineHosts.isEmpty {
                        Text("暂未发现在线工作站\n请确认电脑已启动 NovaLink · 下拉刷新或点击右上角扫码秒连")
                            .font(.system(size: 12.8))
                            .foregroundColor(NovaTheme.textSecondary(dark: dark))
                            .multilineTextAlignment(.center)
                            .lineSpacing(4)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 34)
                            .liquidGlassCard(cornerRadius: 20)
                            .padding(.top, 8)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .novaTabScrollBottomPadding()
            }
            .novaSoftScrollEdges()
            .refreshable {
                await store.scanLan()
            }

            if let msg = toastMsg {
                VStack {
                    Spacer()
                    Text(msg)
                        .font(.caption.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .liquidGlassCapsule(forceDark: true, tint: Color.black.opacity(0.62))
                        .padding(.bottom, 22)
                }
                .allowsHitTesting(false)
            }
        }
        .sheet(isPresented: $showQrScanner) {
            QrScannerView { code in
                showQrScanner = false
                if let ep = HostEndpoint.parseQrOrUrl(code) {
                    store.connect(to: ep)
                } else {
                    showToast("无法识别的 NovaLink 二维码")
                }
            }
        }
    }

    private func wakeOfflineHost(_ ep: HostEndpoint) {
        if ep.macAddress.trimmingCharacters(in: .whitespaces).isEmpty {
            showToast("未记录该设备网卡 MAC，请在详情中编辑补填")
            withAnimation { store.detailHost = ep }
            return
        }
        let ok = HostApiClient.sendWakeOnLan(macAddress: ep.macAddress)
        showToast(ok ? "⚡ 已发送 Wake-on-LAN 远程开机包" : "MAC 地址格式无效")
    }

    private func showToast(_ msg: String) {
        toastMsg = msg
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            if toastMsg == msg { toastMsg = nil }
        }
    }
}

// MARK: - 220pt Hero Workstation Card (Live MJPEG Preview / Custom Cover / Win11 Wallpaper)

private struct HeroWorkstationCard: View {
    let endpoint: HostEndpoint
    let feed: ScreenWallFeedState?
    let coverRevision: Int
    let screenWallEnabled: Bool
    let onConnect: () -> Void
    let onDetail: () -> Void

    private var previewImage: UIImage? {
        if screenWallEnabled, let live = feed?.image { return live }
        _ = coverRevision
        return CoverImageStore.loadCover(for: endpoint.stableKey)
    }

    private var statusBadgeText: String {
        let route = endpoint.liveRouteTag.isEmpty ? "局域网" : endpoint.liveRouteTag
        let rttPart = endpoint.liveLatencyMs > 0 ? " · \(endpoint.liveLatencyMs)ms" : ""
        if screenWallEnabled, let f = feed, f.isLive {
            return "LIVE \(max(1, f.fps))fps · \(f.resTag) · \(route)\(rttPart)"
        }
        return "在线 · \(route)\(rttPart)"
    }

    var body: some View {
        ZStack {
            Win11WallpaperView(muted: false)

            if let img = previewImage {
                GeometryReader { g in
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: g.size.width, height: g.size.height)
                        .clipped()
                }
                .allowsHitTesting(false)
            }

            // Bottom Scrim + Top Pills
            VStack {
                HStack {
                    HStack(spacing: 6) {
                        Circle().fill(NovaTheme.emerald).frame(width: 7, height: 7)
                        Text(statusBadgeText)
                            .font(.system(size: 10.8, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                    }
                    .padding(.leading, 10).padding(.trailing, 11).padding(.vertical, 5)
                    .liquidGlassCapsule(forceDark: true, tint: Color.black.opacity(0.45), clearStyle: true)

                    Spacer()

                    Button(action: onDetail) {
                        Text("详情 ⋮")
                            .font(.system(size: 10.8, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 11).padding(.vertical, 5)
                            .contentShape(Capsule())
                            .liquidGlassCapsule(interactive: true, forceDark: true, tint: Color.black.opacity(0.38), clearStyle: true)
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)

                Spacer()

                HStack(alignment: .bottom, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(endpoint.displayTitle)
                            .font(.system(size: 19.5, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Text("2K 120Hz · HEVC · UltraLink v7")
                            .font(.system(size: 11))
                            .foregroundColor(Color(red: 0.796, green: 0.835, blue: 0.882).opacity(0.75))
                    }
                    Spacer()
                    Button(action: onConnect) {
                        Text("⚡ 连接")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(NovaTheme.primaryGradient).overlay(Capsule().stroke(Color.white.opacity(0.32), lineWidth: 0.9)))
                    }
                }
                .padding(.leading, 16).padding(.trailing, 14).padding(.top, 26).padding(.bottom, 15)
                .background(
                    LinearGradient(
                        colors: [Color(red: 0.024, green: 0.031, blue: 0.055).opacity(0), Color(red: 0.027, green: 0.039, blue: 0.071).opacity(0.73), Color(red: 0.027, green: 0.039, blue: 0.071).opacity(0.95)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
        .frame(height: 220)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.9)
                .allowsHitTesting(false)
        )
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onTapGesture(perform: onDetail)
    }
}

// MARK: - 88pt Compact Workstation Card (108x68pt Preview Thumbnail)

private struct CompactWorkstationCard: View {
    @Environment(\.colorScheme) private var scheme
    let endpoint: HostEndpoint
    let isOnline: Bool
    let feed: ScreenWallFeedState?
    let coverRevision: Int
    let screenWallEnabled: Bool
    let onPrimary: () -> Void
    let onDetail: () -> Void

    private var previewImage: UIImage? {
        if isOnline && screenWallEnabled, let live = feed?.image { return live }
        _ = coverRevision
        return CoverImageStore.loadCover(for: endpoint.stableKey)
    }

    var body: some View {
        let dark = (scheme == .dark)
        HStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Win11WallpaperView(muted: !isOnline)
                if let img = previewImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 108, height: 68)
                        .clipped()
                        .allowsHitTesting(false)
                }
                Circle()
                    .fill(isOnline ? NovaTheme.emerald : Color(red: 0.392, green: 0.455, blue: 0.545))
                    .frame(width: 8, height: 8)
                    .padding(6)
            }
            .frame(width: 108, height: 68)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(endpoint.displayTitle)
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundColor(NovaTheme.textPrimary(dark: dark))
                    .lineLimit(1)
                if isOnline {
                    let route = endpoint.liveRouteTag.isEmpty ? "局域网" : endpoint.liveRouteTag
                    let rtt = endpoint.liveLatencyMs > 0 ? " · \(endpoint.liveLatencyMs)ms" : ""
                    Text("\(route)\(rtt)")
                        .font(.system(size: 11.2))
                        .foregroundColor(NovaTheme.eyebrow(dark: dark))
                        .lineLimit(1)
                } else {
                    Text("已离线 · \(endpoint.formattedCode)")
                        .font(.system(size: 11.2))
                        .foregroundColor(NovaTheme.textSecondary(dark: dark))
                        .lineLimit(1)
                }
            }
            .padding(.leading, 13)
            .padding(.trailing, 8)

            Spacer(minLength: 4)

            Button(action: onPrimary) {
                Text(isOnline ? "连接" : "唤醒")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(isOnline ? .white : NovaTheme.textSecondary(dark: dark))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(isOnline ? AnyShapeStyle(NovaTheme.primaryGradient) : AnyShapeStyle(NovaTheme.pillBg(dark: dark))))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 10).padding(.trailing, 12).padding(.vertical, 10)
        .frame(height: 88)
        .liquidGlassCard(cornerRadius: 18)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onTapGesture(perform: onDetail)
    }
}

// MARK: - Full-Screen Device Detail Overlay (1:1 Android detailOverlay)

public struct DeviceDetailOverlayView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme
    let endpoint: HostEndpoint

    @State private var quickApps: [QuickLaunchApp] = []
    @State private var selectedPhoto: PhotosPickerItem? = nil
    @State private var showMoreMenu = false
    @State private var showSecurityActions = false
    @State private var showTerminalDialog = false
    @State private var terminalCmd = "hostname; Get-Date"
    @State private var terminalOutput: String? = nil
    @State private var showEditAliasDialog = false
    @State private var editName = ""
    @State private var editMac = ""
    @State private var showAuthDialog = false
    @State private var newAuthCode = ""
    @State private var toastMsg: String? = nil

    private var liveEndpoint: HostEndpoint {
        store.onlineHosts.first(where: { $0.stableKey == endpoint.stableKey })
            ?? store.savedHosts.first(where: { $0.stableKey == endpoint.stableKey })
            ?? endpoint
    }

    public var body: some View {
        let dark = (scheme == .dark)
        let ep = liveEndpoint
        let feed = store.screenWallClient.feeds[ep.stableKey]
        let previewImg = feed?.image ?? CoverImageStore.loadCover(for: ep.stableKey)

        ZStack {
            AmbientBackground()

            VStack(spacing: 0) {
                // Top Bar
                HStack(spacing: 10) {
                    Button {
                        withAnimation(.easeOut(duration: 0.17)) { store.detailHost = nil }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(NovaTheme.textPrimary(dark: dark))
                            .frame(width: 40, height: 40)
                            .contentShape(Circle())
                            .liquidGlassCircle(interactive: true)
                    }
                    .buttonStyle(.plain)

                    HStack(spacing: 5) {
                        Circle().fill(ep.isOnline ? NovaTheme.emerald : Color.gray).frame(width: 7, height: 7)
                        Text(ep.isOnline ? "在线 · \(ep.liveRouteTag.isEmpty ? "局域网" : ep.liveRouteTag)" : "离线")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(ep.isOnline ? .white : NovaTheme.textSecondary(dark: dark))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .liquidGlassCapsule(forceDark: ep.isOnline, tint: ep.isOnline ? Color(red: 0.078, green: 0.102, blue: 0.161).opacity(0.68) : nil)

                    Text(ep.displayTitle)
                        .font(.system(size: 17.5, weight: .bold))
                        .foregroundColor(NovaTheme.textPrimary(dark: dark))
                        .lineLimit(1)

                    Spacer()

                    Button { showMoreMenu = true } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(NovaTheme.textPrimary(dark: dark))
                            .frame(width: 40, height: 40)
                            .contentShape(Circle())
                            .liquidGlassCircle(interactive: true)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 10)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        // Cinema Hero Card (224pt)
                        ZStack {
                            Win11WallpaperView(muted: !ep.isOnline)
                            if let img = previewImg {
                                GeometryReader { g in
                                    Image(uiImage: img).resizable().scaledToFill()
                                        .frame(width: g.size.width, height: g.size.height).clipped()
                                }
                                .allowsHitTesting(false)
                            }
                            VStack {
                                HStack {
                                    Spacer()
                                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                                        Text("🖼 更换封面")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 12).padding(.vertical, 6)
                                            .liquidGlassCapsule(interactive: true, forceDark: true, tint: Color.black.opacity(0.45), clearStyle: true)
                                    }
                                }
                                .padding(12)
                                Spacer()
                                Button { store.connect(to: ep) } label: {
                                    Text("⚡ 进入远程桌面  ·  2K 120Hz")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(NovaTheme.primaryGradient).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.32), lineWidth: 0.9)))
                                }
                                .buttonStyle(.plain)
                                .padding(.horizontal, 16).padding(.top, 26).padding(.bottom, 16)
                                .background(
                                    LinearGradient(colors: [Color(red: 0.024, green: 0.031, blue: 0.055).opacity(0), Color(red: 0.027, green: 0.039, blue: 0.071).opacity(0.80), Color(red: 0.027, green: 0.039, blue: 0.071).opacity(0.95)], startPoint: .top, endPoint: .bottom)
                                    .allowsHitTesting(false)
                                )
                            }
                        }
                        .frame(height: 224)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.28), lineWidth: 0.9).allowsHitTesting(false))
                        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .onTapGesture { store.connect(to: ep) }

                        // 2x2 Bento Quick-Action Grid
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            bentoTile(icon: "folder.badge.gearshape", color: NovaTheme.accentLight, title: "文件传输", subtitle: "跨端不限速互传") {
                                store.selectedTransferHost = ep
                                store.detailHost = nil
                                store.selectedTab = 3
                            }
                            bentoTile(icon: "play.display", color: NovaTheme.cyan, title: "极速串流", subtitle: "2K 120Hz 原画直连") {
                                store.connect(to: ep)
                            }
                            bentoTile(icon: "terminal", color: NovaTheme.violet, title: "远程终端", subtitle: "PowerShell / CMD") {
                                showTerminalDialog = true
                            }
                            bentoTile(icon: "shield.fill", color: NovaTheme.amber, title: "安全与电源", subtitle: "锁屏 · 解锁 · 唤醒") {
                                showSecurityActions = true
                            }
                        }

                        // 快速启动应用 Section (Dashed Box)
                        Text("快速启动应用")
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundColor(NovaTheme.textPrimary(dark: dark))
                            .padding(.top, 8)

                        VStack(spacing: 8) {
                            if quickApps.isEmpty {
                                VStack(spacing: 8) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 20, weight: .semibold))
                                        .foregroundColor(NovaTheme.textSecondary(dark: dark))
                                        .frame(width: 46, height: 46)
                                        .background(Circle().fill(NovaTheme.pillBg(dark: dark)))
                                    Text("添加应用")
                                        .font(.system(size: 12.5))
                                        .foregroundColor(NovaTheme.textSecondary(dark: dark))
                                    Text("在电脑端 NovaLink 添加快速启动程序后自动同步到此")
                                        .font(.caption2)
                                        .foregroundColor(NovaTheme.textSecondary(dark: dark).opacity(0.8))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 26)
                            } else {
                                ForEach(quickApps) { app in
                                    Button {
                                        Task {
                                            let ok = await HostApiClient.runQuickLaunchApp(on: ep, auth: ep.auth, appId: app.id)
                                            showToast(ok ? "已在电脑启动「\(app.name)」" : "启动失败")
                                        }
                                    } label: {
                                        HStack {
                                            Text(app.iconEmoji).font(.title3)
                                            Text(app.name).font(.subheadline.bold()).foregroundColor(NovaTheme.textPrimary(dark: dark))
                                            Spacer()
                                            Text("启动 ›").font(.caption.bold()).foregroundColor(NovaTheme.accent(dark: dark))
                                        }
                                        .padding(.horizontal, 12).padding(.vertical, 10)
                                        .liquidGlassCard(cornerRadius: 12, isSubCard: true)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(14)
                        .frame(minHeight: 150)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(dark ? Color(red: 0.58, green: 0.64, blue: 0.72).opacity(0.24) : Color(red: 0.796, green: 0.835, blue: 0.882), style: StrokeStyle(lineWidth: 1.2, dash: [8, 6]))
                        )
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 32)
                }
                .novaSoftScrollEdges()
            }

            if let msg = toastMsg {
                VStack {
                    Spacer()
                    Text(msg).font(.caption.bold()).foregroundColor(.white)
                        .padding(.horizontal, 16).padding(.vertical, 9)
                        .liquidGlassCapsule(forceDark: true, tint: Color.black.opacity(0.62))
                        .padding(.bottom, 24)
                }
                .allowsHitTesting(false)
            }
        }
        .task {
            quickApps = await HostApiClient.fetchQuickLaunchApps(from: ep, auth: ep.auth)
        }
        .onChange(of: selectedPhoto) { item in
            guard let item = item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    if CoverImageStore.saveCover(img, for: ep.stableKey) {
                        store.coverRevision += 1
                        showToast("已更新设备封面")
                    }
                }
            }
        }
        .confirmationDialog("设备选项 · \(ep.displayTitle)", isPresented: $showMoreMenu) {
            Button(ep.pinned ? "取消置顶" : "置顶常用") { store.togglePin(ep) }
            Button("🔄 恢复默认封面") { CoverImageStore.removeCover(for: ep.stableKey); store.coverRevision += 1; showToast("已恢复默认封面") }
            Button("⚡ 发送 Wake-on-LAN 远程开机") {
                let ok = HostApiClient.sendWakeOnLan(macAddress: ep.macAddress)
                showToast(ok ? "已发送 WOL 魔术包" : "请先在「编辑备注 / MAC」填写网卡 MAC")
            }
            Button("编辑备注名称 / 网卡 MAC") {
                editName = ep.hostName; editMac = ep.macAddress; showEditAliasDialog = true
            }
            Button("进入文件传输") {
                store.selectedTransferHost = ep; store.detailHost = nil; store.selectedTab = 3
            }
            Button("重新输入访问密码并连接") {
                newAuthCode = ep.auth; showAuthDialog = true
            }
            Button("删除此历史记录", role: .destructive) { store.removeSavedHost(ep) }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("\(ep.displayTitle) · 安全与电源", isPresented: $showSecurityActions) {
            Button("⚡ 远程开机 (Wake-on-LAN)") {
                let ok = HostApiClient.sendWakeOnLan(macAddress: ep.macAddress)
                showToast(ok ? "已发送 WOL 魔术包" : "未设置有效 MAC 地址")
            }
            Button("🔒 锁定电脑屏幕") { Task { let r = await HostApiClient.sendRemoteAction(to: ep, auth: ep.auth, action: "lock"); showToast(r.message) } }
            Button("🔇 被控端静音") { Task { let r = await HostApiClient.sendRemoteAction(to: ep, auth: ep.auth, action: "mute"); showToast(r.message) } }
            Button("🔊 恢复电脑声音") { Task { let r = await HostApiClient.sendRemoteAction(to: ep, auth: ep.auth, action: "unmute"); showToast(r.message) } }
            Button("🙈 开启防窥黑屏") { Task { let r = await HostApiClient.sendRemoteAction(to: ep, auth: ep.auth, action: "privacy_on"); showToast(r.message) } }
            Button("🔑 重新输入密码并连接") { newAuthCode = ep.auth; showAuthDialog = true }
            Button("取消", role: .cancel) {}
        }
        .alert("远程终端 · \(ep.displayTitle)", isPresented: $showTerminalDialog) {
            TextField("PowerShell / CMD 命令", text: $terminalCmd)
            Button("取消", role: .cancel) {}
            Button("执行") {
                Task { terminalOutput = await HostApiClient.execRemoteCommand(on: ep, auth: ep.auth, command: terminalCmd) }
            }
        }
        .alert("终端输出", isPresented: Binding(get: { terminalOutput != nil }, set: { if !$0 { terminalOutput = nil } })) {
            Button("复制输出") { if let o = terminalOutput { UIPasteboard.general.string = o } }
            Button("确定", role: .cancel) {}
        } message: {
            Text(terminalOutput ?? "")
        }
        .alert("编辑备注名称 / 网卡 MAC", isPresented: $showEditAliasDialog) {
            TextField("设备名称", text: $editName)
            TextField("网卡 MAC（如 AA:BB:CC:DD:EE:FF）", text: $editMac)
            Button("取消", role: .cancel) {}
            Button("保存") {
                store.updateHostAliasAndMac(ep, name: editName, mac: editMac)
                showToast("已保存设备信息")
            }
        }
        .alert("重新输入访问密码", isPresented: $showAuthDialog) {
            TextField("6 位连接密码", text: $newAuthCode)
            Button("取消", role: .cancel) {}
            Button("保存并连接") {
                store.updateHostAuth(ep, newAuth: newAuthCode)
                var updated = ep; updated.auth = newAuthCode
                store.connect(to: updated)
            }
        }
    }

    private func bentoTile(icon: String, color: Color, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        let dark = (scheme == .dark)
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(color)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(color.opacity(dark ? 0.18 : 0.11)))
                Text(title)
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundColor(NovaTheme.textPrimary(dark: dark))
                    .padding(.top, 10)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundColor(NovaTheme.textSecondary(dark: dark))
                    .padding(.top, 3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .liquidGlassCard(cornerRadius: 18, interactive: true)
        }
        .buttonStyle(.plain)
    }

    private func showToast(_ msg: String) {
        toastMsg = msg
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            if toastMsg == msg { toastMsg = nil }
        }
    }
}
