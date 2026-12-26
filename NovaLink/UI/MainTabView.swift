import SwiftUI

/// 5-tab NovaLink shell with comprehensive iOS Liquid Glass adaptation:
/// - iOS 26+: Native floating Liquid Glass `TabView` with optical refraction, magnifying pill drag,
///   and `.tabBarMinimizeBehavior(.onScrollDown)` — zero hit-testing dead zones and zero toolbar clipping.
/// - iOS 16–25: Real `.ultraThinMaterial` frosted floating capsule dock mounted via `.safeAreaInset(edge: .bottom)`
///   so ScrollViews never get stuck under the dock and 100% of each tab button slot is tappable.
public struct MainTabView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase

    private var tabs: [(title: String, icon: String)] {
        switch store.appLanguage {
        case "en":
            return [
                ("Devices", "macbook.and.iphone"),
                ("Wall", "square.grid.2x2"),
                ("Direct", "cloud"),
                ("Files", "folder.badge.gearshape"),
                ("Settings", "person.crop.circle.badge.checkmark")
            ]
        case "zh-TW":
            return [
                ("裝置", "macbook.and.iphone"),
                ("螢幕牆", "square.grid.2x2"),
                ("直連", "cloud"),
                ("檔案", "folder.badge.gearshape"),
                ("設定", "person.crop.circle.badge.checkmark")
            ]
        case "ja":
            return [
                ("デバイス", "macbook.and.iphone"),
                ("画面一覧", "square.grid.2x2"),
                ("直結", "cloud"),
                ("ファイル", "folder.badge.gearshape"),
                ("設定", "person.crop.circle.badge.checkmark")
            ]
        default:
            return [
                ("设备", "macbook.and.iphone"),
                ("屏幕墙", "square.grid.2x2"),
                ("直连", "cloud"),
                ("文件", "folder.badge.gearshape"),
                ("设置", "person.crop.circle.badge.checkmark")
            ]
        }
    }

    public init() {}

    public var body: some View {
        let dark = (scheme == .dark)
        ZStack {
            AmbientBackground()

            tabShell(dark: dark)

            // Full-Screen Slide-In Device Detail Overlay (sits above tab bar so chrome never clips)
            if let ep = store.detailHost {
                DeviceDetailOverlayView(endpoint: ep)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                    .zIndex(20)
            }
        }
        .onChange(of: scenePhase) { phase in
            store.appIsActive = (phase == .active)
        }
        .task {
            await store.scanLan()
        }
        .fullScreenCover(item: $store.activeStreamTarget) { target in
            StreamSessionView(endpoint: target)
                .environmentObject(store)
        }
    }

    @ViewBuilder
    private func tabShell(dark: Bool) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            TabView(selection: $store.selectedTab) {
                tabPage(DevicesTabView(), index: 0)
                tabPage(ScreenWallTabView(), index: 1)
                tabPage(DirectConnectTabView(), index: 2)
                tabPage(FileTransferTabView(), index: 3)
                tabPage(SettingsTabView(), index: 4)
            }
            .tabBarMinimizeBehavior(.onScrollDown)
            .tint(NovaTheme.accent(dark: dark))
        } else {
            legacyFloatingDockShell(dark: dark)
        }
        #else
        legacyFloatingDockShell(dark: dark)
        #endif
    }

    private func tabPage<V: View>(_ view: V, index: Int) -> some View {
        ZStack {
            AmbientBackground()
            view
        }
        .tabItem {
            Label(tabs[index].title, systemImage: tabs[index].icon)
        }
        .tag(index)
    }

    /// iOS 16–25 frosted Liquid Glass floating capsule dock using `.safeAreaInset`
    /// so every scroll view clears the dock automatically and every tab slot has full hit area.
    private func legacyFloatingDockShell(dark: Bool) -> some View {
        Group {
            switch store.selectedTab {
            case 0: DevicesTabView()
            case 1: ScreenWallTabView()
            case 2: DirectConnectTabView()
            case 3: FileTransferTabView()
            default: SettingsTabView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            floatingDockBar(dark: dark)
        }
    }

    private func floatingDockBar(dark: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(0..<tabs.count, id: \.self) { idx in
                let active = (store.selectedTab == idx)
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        store.selectedTab = idx
                    }
                } label: {
                    VStack(spacing: 2.5) {
                        ZStack {
                            if active {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(NovaTheme.primaryGradient)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.32), lineWidth: 0.8)
                                    )
                                    .frame(width: 38, height: 24)
                            } else {
                                Color.clear.frame(width: 38, height: 24)
                            }
                            Image(systemName: tabs[idx].icon)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundColor(active ? .white : NovaTheme.textSecondary(dark: dark))
                        }
                        Text(tabs[idx].title)
                            .font(.system(size: 10, weight: active ? .bold : .medium))
                            .foregroundColor(active ? (dark ? Color(red: 0.97, green: 0.98, blue: 0.99) : NovaTheme.accentLight) : NovaTheme.textSecondary(dark: dark))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .padding(.vertical, 3)
                    .background(
                        Group {
                            if active {
                                Capsule()
                                    .fill(NovaTheme.accentSoft(dark: dark))
                            }
                        }
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tabs[idx].title)
                .accessibilityAddTraits(active ? [.isButton, .isSelected] : [.isButton])
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .liquidGlassCard(cornerRadius: 30, isNavBar: true, interactive: true)
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 6)
    }
}
