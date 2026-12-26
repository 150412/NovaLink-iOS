import SwiftUI

/// Tab 1 (实时屏幕墙) with full iOS Liquid Glass adaptation, real error/auth status reporting,
/// proper refresh/retry controls, anchored glass pickers, and crisp hit-testing without card clipping.
public struct ScreenWallTabView: View {
    @EnvironmentObject private var store: AppStore

    public init() {}

    public var body: some View {
        ScreenWallTabContent(wallClient: store.screenWallClient)
            .onAppear {
                store.syncScreenWall()
            }
    }
}

private struct ScreenWallTabContent: View {
    private enum WallPickerKind {
        case quality, fps
    }

    @EnvironmentObject private var store: AppStore
    @ObservedObject var wallClient: ScreenWallStreamClient
    @Environment(\.colorScheme) private var scheme

    @State private var refreshSpin: Double = 0
    @State private var expandedPicker: WallPickerKind? = nil

    var body: some View {
        let dark = (scheme == .dark)
        let eyebrowInfo = store.wallPaused ? "PAUSED" : "\(store.wallQuality.resTag) · \(store.wallFps)FPS"

        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                // Header Row (responsive so title never clips against orb buttons on smaller screens)
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("NOVALINK · LIVE WALL · \(eyebrowInfo)")
                            .font(.system(size: 10.2, weight: .bold))
                            .tracking(1.2)
                            .foregroundColor(NovaTheme.eyebrow(dark: dark))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        HStack(spacing: 8) {
                            Text("实时屏幕墙")
                                .font(.system(size: 25, weight: .bold))
                                .foregroundColor(NovaTheme.textPrimary(dark: dark))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            Text("● \(store.onlineHosts.count) LIVE")
                                .font(.system(size: 10.4, weight: .bold))
                                .foregroundColor(NovaTheme.eyebrow(dark: dark))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3.5)
                                .liquidGlassCapsule(tint: NovaTheme.accent(dark: dark).opacity(0.16))
                                .fixedSize()
                        }
                    }
                    .layoutPriority(1)

                    Spacer(minLength: 4)

                    NovaGlassContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            Button { store.wallPaused.toggle() } label: {
                                Image(systemName: store.wallPaused ? "play.fill" : "pause.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(store.wallPaused ? NovaTheme.emerald : NovaTheme.textPrimary(dark: dark))
                                    .frame(width: 40, height: 40)
                                    .contentShape(Circle())
                                    .liquidGlassCircle(interactive: true)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(store.wallPaused ? "恢复屏幕墙" : "暂停屏幕墙")

                            Button {
                                withAnimation(.easeOut(duration: 0.45)) { refreshSpin += 360 }
                                Task {
                                    await store.scanLan()
                                    store.retryScreenWall()
                                }
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(NovaTheme.textPrimary(dark: dark))
                                    .rotationEffect(.degrees(refreshSpin))
                                    .frame(width: 40, height: 40)
                                    .contentShape(Circle())
                                    .liquidGlassCircle(interactive: true)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("刷新屏幕墙")

                            Button {
                                withAnimation(.easeInOut(duration: 0.22)) { store.darkTheme.toggle() }
                            } label: {
                                Image(systemName: dark ? "sun.max.fill" : "moon.fill")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(dark ? Color(red: 0.984, green: 0.749, blue: 0.141) : NovaTheme.accentLight)
                                    .frame(width: 40, height: 40)
                                    .contentShape(Circle())
                                    .liquidGlassCircle(interactive: true)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("切换深浅外观")
                        }
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 14)

                // 3-Mode Segmented Layout Switcher
                HStack(spacing: 4) {
                    ForEach(WallLayoutMode.allCases) { mode in
                        let sel = (store.wallLayout == mode)
                        Button {
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) { store.wallLayout = mode }
                        } label: {
                            Text(mode.title)
                                .font(.system(size: 12.2, weight: sel ? .bold : .medium))
                                .foregroundColor(sel ? .white : NovaTheme.textSecondary(dark: dark))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, minHeight: 34)
                                .background(
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .fill(sel ? AnyShapeStyle(NovaTheme.primaryGradient) : AnyShapeStyle(Color.clear))
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(5)
                .liquidGlassCard(cornerRadius: 18, interactive: true)
                .padding(.bottom, 10)

                // Quality & FPS Dual Pill Strip (direct Button + inline Liquid Glass selector drawer — zero Menu/glass gesture conflicts!)
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.84)) {
                                expandedPicker = (expandedPicker == .quality) ? nil : .quality
                            }
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "sparkles.tv")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(NovaTheme.accentDark)
                                    .frame(width: 26, height: 26)
                                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(NovaTheme.accentDark.opacity(0.16)))
                                Text("画质")
                                    .font(.system(size: 11.4, weight: .bold))
                                    .foregroundColor(NovaTheme.textSecondary(dark: dark))
                                    .lineLimit(1)
                                Spacer(minLength: 2)
                                Text("\(store.wallQuality.shortTitle) \(expandedPicker == .quality ? "▴" : "▾")")
                                    .font(.system(size: 11.6, weight: .bold))
                                    .foregroundColor(NovaTheme.eyebrow(dark: dark))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.78)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .liquidGlassCard(
                                cornerRadius: 16,
                                interactive: true,
                                tint: expandedPicker == .quality ? NovaTheme.accent(dark: dark).opacity(0.24) : nil
                            )
                        }
                        .buttonStyle(.plain)

                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.84)) {
                                expandedPicker = (expandedPicker == .fps) ? nil : .fps
                            }
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "speedometer")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(NovaTheme.cyan)
                                    .frame(width: 26, height: 26)
                                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(NovaTheme.cyan.opacity(0.16)))
                                Text("帧率")
                                    .font(.system(size: 11.4, weight: .bold))
                                    .foregroundColor(NovaTheme.textSecondary(dark: dark))
                                    .lineLimit(1)
                                Spacer(minLength: 2)
                                Text("\(store.wallFps) FPS \(expandedPicker == .fps ? "▴" : "▾")")
                                    .font(.system(size: 11.6, weight: .bold))
                                    .foregroundColor(NovaTheme.eyebrow(dark: dark))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.78)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .liquidGlassCard(
                                cornerRadius: 16,
                                interactive: true,
                                tint: expandedPicker == .fps ? NovaTheme.cyan.opacity(0.24) : nil
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    if expandedPicker == .quality {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                            ForEach(WallQualityMode.allCases) { q in
                                let sel = (store.wallQuality == q)
                                Button {
                                    if store.hapticEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                                    store.wallQuality = q
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) { expandedPicker = nil }
                                } label: {
                                    HStack(spacing: 5) {
                                        Text(q.shortTitle)
                                            .font(.system(size: 12.2, weight: sel ? .bold : .semibold))
                                            .foregroundColor(sel ? .white : NovaTheme.textPrimary(dark: dark))
                                            .lineLimit(1)
                                        Spacer(minLength: 2)
                                        if sel {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 13))
                                                .foregroundColor(.white)
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(maxWidth: .infinity, minHeight: 38)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(sel ? AnyShapeStyle(NovaTheme.primaryGradient) : AnyShapeStyle(NovaTheme.pillBg(dark: dark)))
                                    )
                                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(8)
                        .liquidGlassCard(cornerRadius: 18, isSubCard: true)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    } else if expandedPicker == .fps {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                            ForEach([(5, "5 FPS · 极省电"), (15, "15 FPS · 节能"), (30, "30 FPS · 丝滑"), (60, "60 FPS · 高刷")], id: \.0) { opt in
                                let sel = (store.wallFps == opt.0)
                                Button {
                                    if store.hapticEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                                    store.wallFps = opt.0
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) { expandedPicker = nil }
                                } label: {
                                    HStack(spacing: 5) {
                                        Text(opt.1)
                                            .font(.system(size: 12.0, weight: sel ? .bold : .semibold))
                                            .foregroundColor(sel ? .white : NovaTheme.textPrimary(dark: dark))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.82)
                                        Spacer(minLength: 2)
                                        if sel {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 13))
                                                .foregroundColor(.white)
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(maxWidth: .infinity, minHeight: 38)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(sel ? AnyShapeStyle(NovaTheme.primaryGradient) : AnyShapeStyle(NovaTheme.pillBg(dark: dark)))
                                    )
                                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(8)
                        .liquidGlassCard(cornerRadius: 18, isSubCard: true)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .padding(.bottom, 14)

                // Live Feeds Content
                if store.onlineHosts.isEmpty {
                    Button { store.selectedTab = 0 } label: {
                        VStack(spacing: 10) {
                            Image(systemName: "square.grid.2x2")
                                .font(.system(size: 28, weight: .semibold))
                                .foregroundColor(NovaTheme.eyebrow(dark: dark).opacity(0.8))
                            Text("暂未检测到在线电脑画面\n下拉刷新或前往「设备」页扫码配对电脑")
                                .font(.system(size: 13))
                                .foregroundColor(NovaTheme.textSecondary(dark: dark))
                                .multilineTextAlignment(.center)
                                .lineSpacing(4)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 42)
                        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .liquidGlassCard(cornerRadius: 22, interactive: true)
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
            .novaTabScrollBottomPadding()
        }
        .novaSoftScrollEdges()
        .refreshable {
            await store.scanLan()
            store.retryScreenWall()
        }
    }

    private func badgeState(for feed: ScreenWallFeedState?) -> (text: String, dot: Color) {
        if store.wallPaused { return ("已暂停", NovaTheme.amber) }
        guard let f = feed else { return ("连接中...", NovaTheme.sky) }
        if f.isLive {
            let route = f.routeHint == "P2P" ? " · P2P" : ""
            return ("LIVE \(max(1, f.fps))fps · \(f.resTag)\(route)", NovaTheme.emerald)
        }
        if f.authRequired || f.forbidden {
            return (f.statusText, NovaTheme.crimson)
        }
        return (f.statusText.isEmpty ? "连接中..." : f.statusText, NovaTheme.amber)
    }

    // Single 1-Column Cinema Tile (224pt)
    private func singleWallCard(_ ep: HostEndpoint, feed: ScreenWallFeedState?) -> some View {
        let img = feed?.image ?? CoverImageStore.loadCover(for: ep.stableKey)
        let st = badgeState(for: feed)
        let badge = (!store.wallPaused && feed?.isLive == true && (feed?.kbps ?? 0) > 0)
            ? "\(st.text) · \(feed!.throughputText)"
            : st.text

        return ZStack {
            Win11WallpaperView(muted: false)
            if let img = img {
                GeometryReader { g in
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: g.size.width, height: g.size.height)
                        .clipped()
                }
                .allowsHitTesting(false)
            }
            VStack {
                HStack {
                    HStack(spacing: 5) {
                        Circle().fill(st.dot).frame(width: 7, height: 7)
                        Text(badge).font(.system(size: 10.5, weight: .bold)).foregroundColor(.white).lineLimit(1)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .liquidGlassCapsule(forceDark: true, tint: Color.black.opacity(0.45), clearStyle: true)

                    Spacer()

                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) { store.detailHost = ep }
                    } label: {
                        Text("详情 ⋮")
                            .font(.system(size: 10.8, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 11).padding(.vertical, 5)
                            .contentShape(Capsule())
                            .liquidGlassCapsule(interactive: true, forceDark: true, tint: Color.black.opacity(0.38), clearStyle: true)
                    }
                    .buttonStyle(.plain)
                }
                .padding(11)

                Spacer()

                HStack(alignment: .bottom, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ep.displayTitle).font(.system(size: 17.5, weight: .bold)).foregroundColor(.white).lineLimit(1)
                        Text(feed?.authRequired == true ? "点击「详情 ⋮」重新输入访问密码" : "点击画面即可秒连 2K 120Hz 远控")
                            .font(.system(size: 10.8))
                            .foregroundColor(Color.white.opacity(0.80))
                            .lineLimit(1)
                    }
                    Spacer()
                    Button { store.connect(to: ep) } label: {
                        Text("⚡ 连接")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(Capsule().fill(NovaTheme.primaryGradient))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.32), lineWidth: 0.8))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 15).padding(.top, 24).padding(.bottom, 14)
                .background(
                    LinearGradient(
                        colors: [.clear, Color(red: 0.024, green: 0.043, blue: 0.094).opacity(0.72), Color(red: 0.024, green: 0.043, blue: 0.094).opacity(0.92)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)
                )
            }
        }
        .frame(height: 224)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.26), lineWidth: 0.9)
                .allowsHitTesting(false)
        )
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onTapGesture {
            if feed?.authRequired == true {
                withAnimation { store.detailHost = ep }
            } else {
                store.connect(to: ep)
            }
        }
    }

    // 2-Column Grid Tile (Default)
    private func grid2WallCard(_ ep: HostEndpoint, feed: ScreenWallFeedState?) -> some View {
        let dark = (scheme == .dark)
        let img = feed?.image ?? CoverImageStore.loadCover(for: ep.stableKey)
        let st = badgeState(for: feed)

        return VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Win11WallpaperView(muted: false)
                if let img = img {
                    GeometryReader { g in
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: g.size.width, height: g.size.height)
                            .clipped()
                    }
                    .allowsHitTesting(false)
                }
                HStack(spacing: 4) {
                    Circle().fill(st.dot).frame(width: 5.5, height: 5.5)
                    Text(st.text).font(.system(size: 9.2, weight: .bold)).foregroundColor(.white).lineLimit(1)
                }
                .padding(.horizontal, 7).padding(.vertical, 3.5)
                .liquidGlassCapsule(forceDark: true, tint: Color.black.opacity(0.45), clearStyle: true)
                .padding(7)
            }
            .frame(height: 116)
            .frame(maxWidth: .infinity)
            .clipped()
            .contentShape(Rectangle())

            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ep.displayTitle)
                        .font(.system(size: 13.2, weight: .bold))
                        .foregroundColor(NovaTheme.textPrimary(dark: dark))
                        .lineLimit(1)
                    Text(feed?.authRequired == true ? "点击修改密码" : (ep.liveRouteTag.isEmpty ? "局域网" : ep.liveRouteTag))
                        .font(.system(size: 10.2))
                        .foregroundColor(feed?.authRequired == true ? NovaTheme.crimson : NovaTheme.eyebrow(dark: dark))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) { store.detailHost = ep }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(NovaTheme.textSecondary(dark: dark))
                        .rotationEffect(.degrees(90))
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(ep.displayTitle) 详情")
            }
            .padding(.leading, 10).padding(.trailing, 4).padding(.vertical, 6)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .liquidGlassCard(cornerRadius: 18)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onTapGesture {
            if feed?.authRequired == true {
                withAnimation { store.detailHost = ep }
            } else {
                store.connect(to: ep)
            }
        }
    }

    // Compact List Tile (88pt)
    private func listWallCard(_ ep: HostEndpoint, feed: ScreenWallFeedState?) -> some View {
        let dark = (scheme == .dark)
        let img = feed?.image ?? CoverImageStore.loadCover(for: ep.stableKey)
        let st = badgeState(for: feed)
        let sub = (!store.wallPaused && feed?.isLive == true && (feed?.kbps ?? 0) > 0)
            ? "\(st.text) · \(feed!.throughputText)"
            : st.text

        return HStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Win11WallpaperView(muted: false)
                if let img = img {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 122, height: 68)
                        .clipped()
                        .allowsHitTesting(false)
                }
                Circle().fill(st.dot).frame(width: 7, height: 7).padding(6)
            }
            .frame(width: 122, height: 68)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(ep.displayTitle)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(NovaTheme.textPrimary(dark: dark))
                    .lineLimit(1)
                Text(sub)
                    .font(.system(size: 11.2, weight: .bold))
                    .foregroundColor(feed?.authRequired == true ? NovaTheme.crimson : NovaTheme.eyebrow(dark: dark))
                    .lineLimit(1)
            }
            .padding(.leading, 12).padding(.trailing, 8)
            Spacer(minLength: 4)
            Button { store.connect(to: ep) } label: {
                Text("连接")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(NovaTheme.primaryGradient))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.30), lineWidth: 0.7))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 10).padding(.trailing, 12).padding(.vertical, 10)
        .frame(height: 88)
        .liquidGlassCard(cornerRadius: 18)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onTapGesture {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) { store.detailHost = ep }
        }
    }
}
