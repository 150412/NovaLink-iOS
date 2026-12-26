import SwiftUI

/// 1:1 SwiftUI port of Android MainActivity's 5-tab shell with Floating Liquid Glass Capsule Navigation Dock
/// (设备 / 屏幕墙 / 直连 / 文件 / 设置) + slide-in Device Detail Overlay + Fullscreen StreamSessionView.
public struct MainTabView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme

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
        ZStack(alignment: .bottom) {
            AmbientBackground()

            // Active Tab Content (scrolls smoothly behind the floating glass dock!)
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
            .transition(.opacity)

            // Floating Liquid-Glass Capsule Navigation Dock (1:1 Android radius 30pt)
            HStack(spacing: 2) {
                ForEach(0..<tabs.count, id: \.self) { idx in
                    let active = (store.selectedTab == idx)
                    Button {
                        withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.21)) {
                            store.selectedTab = idx
                        }
                        store.syncScreenWall()
                    } label: {
                        VStack(spacing: 2.5) {
                            ZStack {
                                if active {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(NovaTheme.primaryGradient)
                                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.32), lineWidth: 0.9))
                                        .frame(width: 38, height: 24)
                                } else {
                                    Color.clear.frame(width: 38, height: 24)
                                }
                                Image(systemName: tabs[idx].icon)
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .foregroundColor(active ? .white : NovaTheme.textSecondary(dark: dark))
                            }
                            Text(tabs[idx].title)
                                .font(.system(size: 9.8, weight: active ? .bold : .regular))
                                .foregroundColor(active ? (dark ? Color(red: 0.97, green: 0.98, blue: 0.99) : NovaTheme.accentLight) : NovaTheme.textSecondary(dark: dark))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4.5)
                        .background(
                            active
                                ? RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .fill(NovaTheme.accentSoft(dark: dark))
                                : nil
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 5.5)
            .liquidGlassCard(cornerRadius: 30, isNavBar: true)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            // Full-Screen Slide-In Device Detail Overlay (1:1 Android detailOverlay)
            if let ep = store.detailHost {
                DeviceDetailOverlayView(endpoint: ep)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                    .zIndex(20)
            }
        }
        .onDisappear {
            // Note: StreamSessionView's own onDisappear stops client; avoid double-stop here
        }
        .task {
            await store.scanLan()
        }
        .fullScreenCover(item: $store.activeStreamTarget) { target in
            StreamSessionView(endpoint: target)
                .environmentObject(store)
        }
    }
}
