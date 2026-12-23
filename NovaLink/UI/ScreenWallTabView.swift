import SwiftUI

public struct ScreenWallTabView: View {
    @EnvironmentObject private var store: AppStore
    let isActiveTab: Bool

    @State private var frames: [String: UIImage] = [:]
    @State private var quality: String = "sd" // sd | hd | fhd
    @State private var targetFps: Int = 5

    public init(isActiveTab: Bool) {
        self.isActiveTab = isActiveTab
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        headerRow

                        if store.onlineHosts.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "rectangle.grid.2x2")
                                    .font(.system(size: 34))
                                    .foregroundColor(NovaTheme.cyan)
                                Text("暂无在线电脑画面")
                                    .font(.headline)
                                Text("局域网发现电脑后，将在此实时展示多台工作站桌面预览，点击画面即可秒进 120Hz 远控。")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 36)
                            .padding(.horizontal, 18)
                            .liquidGlassCard(cornerRadius: 20)
                        } else {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12)], spacing: 14) {
                                ForEach(store.onlineHosts) { ep in
                                    ScreenWallCard(
                                        endpoint: ep,
                                        image: frames[ep.stableKey],
                                        onConnect: { store.connect(to: ep) }
                                    )
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .task(id: "\(isActiveTab)-\(quality)-\(targetFps)-\(store.onlineHosts.count)") {
                guard isActiveTab, !store.onlineHosts.isEmpty else { return }
                let intervalNs = UInt64(max(66, 1000 / max(1, targetFps))) * 1_000_000
                while !Task.isCancelled && isActiveTab {
                    let hosts = store.onlineHosts
                    await withTaskGroup(of: (String, UIImage?).self) { group in
                        for ep in hosts {
                            group.addTask {
                                let img = await HostApiClient.fetchScreenWallFrame(from: ep, auth: ep.auth, quality: quality)
                                return (ep.stableKey, img)
                            }
                        }
                        for await (key, img) in group {
                            if let img = img {
                                frames[key] = img
                            }
                        }
                    }
                    try? await Task.sleep(nanoseconds: intervalNs)
                }
            }
        }
    }

    private var headerRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("NOVALINK · LIVE WALL")
                    .font(.caption2.weight(.bold))
                    .tracking(1.5)
                    .foregroundColor(NovaTheme.cyan)
                Text("实时屏幕墙")
                    .font(.system(size: 26, weight: .bold))
            }

            HStack {
                Picker("画质", selection: $quality) {
                    Text("标清").tag("sd")
                    Text("高清").tag("hd")
                    Text("超清").tag("fhd")
                }
                .pickerStyle(.segmented)

                Picker("帧率", selection: $targetFps) {
                    Text("2 FPS").tag(2)
                    Text("5 FPS").tag(5)
                    Text("15 FPS").tag(15)
                }
                .pickerStyle(.segmented)
            }
        }
    }
}

private struct ScreenWallCard: View {
    let endpoint: HostEndpoint
    let image: UIImage?
    let onConnect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                if let img = image {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(16.0 / 9.0, contentMode: .fill)
                        .clipped()
                } else {
                    Rectangle()
                        .fill(NovaTheme.heroGradient)
                        .aspectRatio(16.0 / 9.0, contentMode: .fit)
                        .overlay(
                            VStack(spacing: 6) {
                                ProgressView().tint(.white)
                                Text("正在拉取实时画面...")
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.8))
                            }
                        )
                }

                VStack {
                    HStack {
                        HStack(spacing: 5) {
                            Circle().fill(NovaTheme.emerald).frame(width: 7, height: 7)
                            Text("LIVE · \(endpoint.liveRouteTag.isEmpty ? "局域网" : endpoint.liveRouteTag)")
                                .font(.caption2.weight(.bold))
                                .foregroundColor(.white)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                        Spacer()
                    }
                    Spacer()
                }
                .padding(10)
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(endpoint.hostName)
                        .font(.headline)
                    Text(!endpoint.lanIp.isEmpty ? endpoint.lanIp : endpoint.formattedCode)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button(action: onConnect) {
                    Text("⚡ 远控")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(NovaTheme.primaryGradient))
                }
            }
            .padding(12)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .liquidGlassCard(cornerRadius: 18)
        .onTapGesture(perform: onConnect)
    }
}
