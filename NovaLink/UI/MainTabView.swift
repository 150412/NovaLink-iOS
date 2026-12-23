import SwiftUI

public struct MainTabView: View {
    @EnvironmentObject private var store: AppStore
    @State private var selectedTab: Int = 0

    public init() {}

    public var body: some View {
        TabView(selection: $selectedTab) {
            DevicesTabView()
                .tabItem {
                    Label("设备", systemImage: "desktopcomputer")
                }
                .tag(0)

            ScreenWallTabView(isActiveTab: selectedTab == 1)
                .tabItem {
                    Label("屏幕墙", systemImage: "square.grid.2x2")
                }
                .tag(1)

            DirectConnectTabView()
                .tabItem {
                    Label("直连", systemImage: "bolt.horizontal.circle")
                }
                .tag(2)

            FileTransferTabView()
                .tabItem {
                    Label("文件", systemImage: "folder.badge.gearshape")
                }
                .tag(3)

            SettingsTabView()
                .tabItem {
                    Label("设置", systemImage: "gearshape")
                }
                .tag(4)
        }
        .tint(NovaTheme.accent)
        .task {
            await store.scanLan()
        }
        .fullScreenCover(item: $store.activeStreamTarget) { target in
            StreamSessionView(endpoint: target)
                .environmentObject(store)
        }
    }
}
