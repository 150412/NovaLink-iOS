import SwiftUI

/// 1:1 SwiftUI port of Android Tab 1 (实时屏幕墙):
/// Continuous MJPEG ScreenWallStreamClient, 3 layout modes (单列大图 / 双列网格 / 紧凑列表),
/// Quality (360P/540P/720P/1080P) & FPS (5/15/30/60) dual glass pill pickers, Pause/Refresh/Theme orbs.
public struct ScreenWallTabView: View {
    @EnvironmentObject private var store: AppStore

    public init() {}

    public var body: some View {
        ScreenWallTabContent(wallClient: store.screenWallClient)
    }
}

private struct ScreenWallTabContent: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject var wallClient: ScreenWallStreamClient
    @Environment(\.colorScheme) private var scheme

    @State private var refreshSpin: Double = 0
    @State private var showQualityPicker = false
    @State private var showFpsPicker = false

    var body: some View {
        let dark = (scheme == .dark)
        let eyebrowInfo = store.wallPaused ? "PAUSED" : "\(store.wallQuality.resTag) · \(store.wallFps)FPS"

        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                // Header Row
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("NOVALINK · LIVE WALL · \(eyebrowInfo)")
                            .font(.system(size: 10.2, weight: .bold))
                            .tracking(1.2)
                            .foregroundColor(NovaTheme.eyebrow(dark: dark))
                        HStack(spacing: 9) {
                            Text("实时屏幕墙")
                                .font(.system(size: 25, weight: .bold))
                                .foregroundColor(NovaTheme.textPrimary(dark: dark))
                            Text("● \(store.onlineHosts.count) LIVE")
                                .font(.system(size: 10.6, weight: .bold))
                                .foregroundColor(NovaTheme.eyebrow(dark: dark))
                                .padding(.horizontal, 9).padding(.vertical, 3.5)
                                .background(Capsule().fill(NovaTheme.accentSoft(dark: dark)))
                        }
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        Button { store.wallPaused.toggle() } label: {
                            Image(systemName: store.wallPaused ? "play.fill" : "pause.fill")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(store.wallPaused ? NovaTheme.emerald : NovaTheme.textPrimary(dark: dark))
                                .frame(width: 38, height: 38)
                                .liquidGlassCard(cornerRadius: 19)
                        }
                        .buttonStyle(.plain)

                        Button {
                            store.wallPaused = false
                            withAnimation(.easeOut(duration: 0.42)) { refreshSpin += 360 }
                            Task { await store.scanLan() }
                        } label: {
                            Image(systemName: "macbook.and.iphone")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(NovaTheme.textPrimary(dark: dark))
                                .rotationEffect(.degrees(refreshSpin))
                                .frame(width: 38, height: 38)
                                .liquidGlassCard(cornerRadius: 19)
                        }
                        .buttonStyle(.plain)

                        Button { withAnimation(.easeInOut(duration: 0.22)) { store.darkTheme.toggle() } } label: {
                            Image(systemName: dark ? "sun.max.fill" : "moon.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(dark ? Color(red: 0.984, green: 0.749, blue: 0.141) : NovaTheme.accentLight)
                                .frame(width: 38, height: 38)
                                .liquidGlassCard(cornerRadius: 19)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 14)

                // 3-Mode Segmented Layout Switcher
                HStack(spacing: 4) {
                    ForEach(WallLayoutMode.allCases) { mode in
                        let sel = (store.wallLayout == mode)
                        Button {
                            withAnimation(.easeOut(duration: 0.20)) { store.wallLayout = mode }
                        } label: {
                            Text(mode.title)
                                .font(.system(size: 12.2, weight: sel ? .bold : .medium))
                                .foregroundColor(sel ? .white : NovaTheme.textSecondary(dark: dark))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8.5)
                                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(sel ? AnyShapeStyle(NovaTheme.primaryGradient) : AnyShapeStyle(Color.clear)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(5)
                .liquidGlassCard(cornerRadius: 18)
                .padding(.bottom, 10)

                // Quality & FPS Dual Pill Strip
                HStack(spacing: 10) {
                    Button { showQualityPicker = true } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "sparkles.tv")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(NovaTheme.accentDark)
                                .frame(width: 26, height: 26)
                                .background(RoundedRectangle(cornerRadius: 9).fill(NovaTheme.accentDark.opacity(0.16)))
                            Text("画质").font(.system(size: 11.4, weight: .bold)).foregroundColor(NovaTheme.textSecondary(dark: dark))
                            Spacer()
                            Text("\(store.wallQuality.shortTitle) ▾").font(.system(size: 11.8, weight: .bold)).foregroundColor(NovaTheme.eyebrow(dark: dark)).lineLimit(1)
                        }
                        .padding(.horizontal, 11).padding(.vertical, 9)
                        .liquidGlassCard(cornerRadius: 16)
                    }
                    .buttonStyle(.plain)

                    Button { showFpsPicker = true } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "speedometer")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(NovaTheme.cyan)
                                .frame(width: 26, height: 26)
                                .background(RoundedRectangle(cornerRadius: 9).fill(NovaTheme.cyan.opacity(0.16)))
                            Text("帧率").font(.system(size: 11.4, weight: .bold)).foregroundColor(NovaTheme.textSecondary(dark: dark))
                            Spacer()
                            Text("\(store.wallFps) FPS ▾").font(.system(size: 11.8, weight: .bold)).foregroundColor(NovaTheme.eyebrow(dark: dark)).lineLimit(1)
                        }
                        .padding(.horizontal, 11).padding(.vertical, 9)
                        .liquidGlassCard(cornerRadius: 16)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.bottom, 14)

                // Live Feeds Content
                if store.onlineHosts.isEmpty {
                    Button { store.selectedTab = 0 } label: {
                        Text("暂未检测到在线电脑画面\n下拉刷新或前往「设备」页扫码配对电脑")
                            .font(.system(size: 13))
                            .foregroundColor(NovaTheme.textSecondary(dark: dark))
                            .multilineTextAlignment(.center)
                            .lineSpacing(4)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 24).padding(.vertical, 42)
                            .liquidGlassCard(cornerRadius: 22)
                    }
                    .buttonStyle(.plain)
                } else {
                    switch store.wallLayout {
                    case .single:
                        VStack(spacing: 13) {
                            ForEach(store.onlineHosts) { ep in
                                singleWallCard(ep, feed: wallClient.feeds[ep.stableKey])
                            }
                        }
                    case .grid2:
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 11), GridItem(.flexible(), spacing: 11)], spacing: 11) {
                            ForEach(store.onlineHosts) { ep in
                                grid2WallCard(ep, feed: wallClient.feeds[ep.stableKey])
                            }
                        }
                    case .list:
                        VStack(spacing: 10) {
                            ForEach(store.onlineHosts) { ep in
                                listWallCard(ep, feed: wallClient.feeds[ep.stableKey])
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 108)
        }
        .refreshable {
            store.wallPaused = false
            await store.scanLan()
        }
        .confirmationDialog("屏幕墙画质", isPresented: $showQualityPicker) {
            ForEach(WallQualityMode.allCases) { q in
                Button(q.detailTitle) { store.wallQuality = q }
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("屏幕墙帧率", isPresented: $showFpsPicker) {
            Button("5 FPS · 极省电巡检") { store.wallFps = 5 }
            Button("15 FPS · 节能流畅") { store.wallFps = 15 }
            Button("30 FPS · 丝滑实时") { store.wallFps = 30 }
            Button("60 FPS · 电竞高刷") { store.wallFps = 60 }
            Button("取消", role: .cancel) {}
        }
    }

    // Single 1-Column Cinema Tile (224pt)
    private func singleWallCard(_ ep: HostEndpoint, feed: ScreenWallFeedState?) -> some View {
        let img = feed?.image ?? CoverImageStore.loadCover(for: ep.stableKey)
        let badge = store.wallPaused ? "已暂停" : ((feed?.isLive == true) ? "LIVE \(max(1, feed!.fps))fps · \(feed!.resTag) · \(feed!.throughputText)" : "连接中...")
        return ZStack {
            Win11WallpaperView(muted: false)
            if let img = img {
                GeometryReader { g in Image(uiImage: img).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped() }
            }
            VStack {
                HStack {
                    HStack(spacing: 5) {
                        Circle().fill(store.wallPaused ? NovaTheme.amber : NovaTheme.emerald).frame(width: 7, height: 7)
                        Text(badge).font(.system(size: 10.5, weight: .bold)).foregroundColor(.white).lineLimit(1)
                    }
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Capsule().fill(Color(red: 0.031, green: 0.055, blue: 0.118).opacity(0.74)))
                    Spacer()
                    Button { withAnimation { store.detailHost = ep } } label: {
                        Text("详情 ⋮").font(.system(size: 10.5, weight: .bold)).foregroundColor(.white)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Capsule().fill(Color(red: 0.031, green: 0.055, blue: 0.118).opacity(0.68)))
                    }
                }
                .padding(11)
                Spacer()
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ep.displayTitle).font(.system(size: 17.5, weight: .bold)).foregroundColor(.white).lineLimit(1)
                        Text("点击画面即可秒连 2K 120Hz 远控").font(.system(size: 10.8)).foregroundColor(Color.white.opacity(0.76))
                    }
                    Spacer()
                    Button { store.connect(to: ep) } label: {
                        Text("⚡ 连接").font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(Capsule().fill(NovaTheme.primaryGradient))
                    }
                }
                .padding(.horizontal, 15).padding(.top, 24).padding(.bottom, 14)
                .background(LinearGradient(colors: [.clear, Color(red: 0.024, green: 0.043, blue: 0.094).opacity(0.75), Color(red: 0.024, green: 0.043, blue: 0.094).opacity(0.94)], startPoint: .top, endPoint: .bottom))
            }
        }
        .frame(height: 224)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .liquidGlassCard(cornerRadius: 22)
        .onTapGesture { store.connect(to: ep) }
    }

    // 2-Column Grid Tile (Default)
    private func grid2WallCard(_ ep: HostEndpoint, feed: ScreenWallFeedState?) -> some View {
        let dark = (scheme == .dark)
        let img = feed?.image ?? CoverImageStore.loadCover(for: ep.stableKey)
        let badge = store.wallPaused ? "已暂停" : ((feed?.isLive == true) ? "LIVE \(max(1, feed!.fps))fps · \(feed!.resTag)" : "连接中...")
        return VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Win11WallpaperView(muted: false)
                if let img = img {
                    GeometryReader { g in Image(uiImage: img).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped() }
                }
                HStack(spacing: 4) {
                    Circle().fill(store.wallPaused ? NovaTheme.amber : NovaTheme.emerald).frame(width: 5.5, height: 5.5)
                    Text(badge).font(.system(size: 9.4, weight: .bold)).foregroundColor(.white).lineLimit(1)
                }
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(Capsule().fill(Color(red: 0.027, green: 0.047, blue: 0.102).opacity(0.76)))
                .padding(7)
            }
            .frame(height: 116)
            .clipped()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ep.displayTitle).font(.system(size: 13.2, weight: .bold)).foregroundColor(NovaTheme.textPrimary(dark: dark)).lineLimit(1)
                    Text(ep.liveRouteTag.isEmpty ? "局域网" : ep.liveRouteTag).font(.system(size: 10.2)).foregroundColor(NovaTheme.eyebrow(dark: dark)).lineLimit(1)
                }
                Spacer()
                Button { withAnimation { store.detailHost = ep } } label: {
                    Text("⋮").font(.system(size: 16, weight: .bold)).foregroundColor(NovaTheme.textSecondary(dark: dark)).padding(.horizontal, 4)
                }
            }
            .padding(.leading, 10).padding(.trailing, 8).padding(.vertical, 9)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .liquidGlassCard(cornerRadius: 18)
        .onTapGesture { store.connect(to: ep) }
    }

    // Compact List Tile (88pt)
    private func listWallCard(_ ep: HostEndpoint, feed: ScreenWallFeedState?) -> some View {
        let dark = (scheme == .dark)
        let img = feed?.image ?? CoverImageStore.loadCover(for: ep.stableKey)
        let sub = store.wallPaused ? "已暂停" : ((feed?.isLive == true) ? "LIVE \(max(1, feed!.fps))fps · \(feed!.resTag) · \(feed!.throughputText)" : "连接中...")
        return HStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Win11WallpaperView(muted: false)
                if let img = img {
                    Image(uiImage: img).resizable().scaledToFill().frame(width: 122, height: 68).clipped()
                }
                Circle().fill(store.wallPaused ? NovaTheme.amber : NovaTheme.emerald).frame(width: 7, height: 7).padding(6)
            }
            .frame(width: 122, height: 68)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(ep.displayTitle).font(.system(size: 15, weight: .bold)).foregroundColor(NovaTheme.textPrimary(dark: dark)).lineLimit(1)
                Text(sub).font(.system(size: 11.2, weight: .bold)).foregroundColor(NovaTheme.eyebrow(dark: dark)).lineLimit(1)
            }
            .padding(.leading, 12).padding(.trailing, 8)
            Spacer(minLength: 4)
            Button { store.connect(to: ep) } label: {
                Text("连接").font(.system(size: 11.8, weight: .bold)).foregroundColor(.white)
                    .padding(.horizontal, 13).padding(.vertical, 6.5)
                    .background(Capsule().fill(NovaTheme.primaryGradient))
            }
        }
        .padding(.leading, 10).padding(.trailing, 12).padding(.vertical, 10)
        .frame(height: 88)
        .liquidGlassCard(cornerRadius: 18)
        .onTapGesture { withAnimation { store.detailHost = ep } }
    }
}
