import SwiftUI

public struct DevicesTabView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showQrScanner = false
    @State private var detailHost: HostEndpoint? = nil
    @State private var toastMsg: String? = nil

    public init() {}

    public var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        headerRow

                        // Section 1: Online Workstations
                        HStack(spacing: 7) {
                            Circle().fill(NovaTheme.emerald).frame(width: 8, height: 8)
                            Text("在线工作站 · \(store.onlineHosts.count)")
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(.secondary)
                            Spacer()
                            if store.isScanning {
                                ProgressView().scaleEffect(0.8)
                            }
                        }

                        if store.onlineHosts.isEmpty {
                            emptyHintCard
                        } else {
                            if let hero = store.onlineHosts.first {
                                HeroHostCard(endpoint: hero) {
                                    store.connect(to: hero)
                                } onDetail: {
                                    detailHost = hero
                                }
                            }
                            ForEach(Array(store.onlineHosts.dropFirst())) { ep in
                                CompactHostCard(endpoint: ep, isOnline: true) {
                                    store.connect(to: ep)
                                } onDetail: {
                                    detailHost = ep
                                }
                            }
                        }

                        // Section 2: Offline Saved PCs
                        if !store.offlineHosts.isEmpty {
                            HStack(spacing: 7) {
                                Circle().fill(Color.gray.opacity(0.6)).frame(width: 8, height: 8)
                                Text("离线设备 · \(store.offlineHosts.count)")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundColor(.secondary)
                            }
                            .padding(.top, 6)

                            ForEach(store.offlineHosts) { ep in
                                CompactHostCard(endpoint: ep, isOnline: false) {
                                    wakeHost(ep)
                                } onDetail: {
                                    detailHost = ep
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                }
                .refreshable {
                    await store.scanLan()
                }

                if let msg = toastMsg {
                    VStack {
                        Spacer()
                        Text(msg)
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(Color.black.opacity(0.82)))
                            .padding(.bottom, 20)
                    }
                    .transition(.opacity)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showQrScanner) {
                QrScannerView { code in
                    showQrScanner = false
                    if let ep = store.parseAndConnectQr(code) {
                        store.connect(to: ep)
                    } else {
                        showToast("无法识别的 NovaLink 二维码")
                    }
                }
            }
            .sheet(item: $detailHost) { ep in
                DeviceDetailSheet(endpoint: ep)
                    .environmentObject(store)
            }
        }
    }

    private var headerRow: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("NOVALINK · ULTRALINK V7")
                    .font(.caption2.weight(.bold))
                    .tracking(1.6)
                    .foregroundColor(NovaTheme.cyan)
                Text("星驰工作台")
                    .font(.system(size: 28, weight: .bold))
            }
            Spacer()
            Button {
                Task { await store.scanLan() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .liquidGlassCard(cornerRadius: 20)
            }
            .buttonStyle(.plain)

            Button {
                showQrScanner = true
            } label: {
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(NovaTheme.cyan)
                    .frame(width: 40, height: 40)
                    .liquidGlassCard(cornerRadius: 20)
            }
            .buttonStyle(.plain)
        }
    }

    private var emptyHintCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "desktopcomputer.trianglebadge.exclamationmark")
                .font(.system(size: 34))
                .foregroundColor(NovaTheme.cyan)
            Text("暂未发现在线电脑")
                .font(.headline)
            Text("请确认电脑端已启动 NovaLink，下拉刷新局域网，或点击右上角扫码 / 前往「直连」页输入 9 位识别码。")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 18)
        .liquidGlassCard(cornerRadius: 20)
    }

    private func wakeHost(_ ep: HostEndpoint) {
        if ep.macAddress.isEmpty {
            showToast("该设备未记录网卡 MAC 地址，可在详情中补填后唤醒")
            detailHost = ep
            return
        }
        let ok = HostApiClient.sendWakeOnLan(macAddress: ep.macAddress)
        showToast(ok ? "已向 \(ep.hostName) 发送远程开机魔术包" : "MAC 地址格式无效")
    }

    private func showToast(_ msg: String) {
        withAnimation { toastMsg = msg }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
            withAnimation { if toastMsg == msg { toastMsg = nil } }
        }
    }
}

private struct HeroHostCard: View {
    let endpoint: HostEndpoint
    let onConnect: () -> Void
    let onDetail: () -> Void

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(NovaTheme.heroGradient)

            Circle()
                .fill(Color.white.opacity(0.14))
                .frame(width: 210, height: 210)
                .blur(radius: 36)
                .offset(x: 110, y: -60)

            VStack(alignment: .leading) {
                HStack {
                    HStack(spacing: 6) {
                        Circle().fill(NovaTheme.emerald).frame(width: 7, height: 7)
                        Text("在线 · \(endpoint.liveRouteTag.isEmpty ? "局域网" : endpoint.liveRouteTag)")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(.white)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.black.opacity(0.36)))

                    Spacer()

                    Button(action: onDetail) {
                        Text("详情 ⋮")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.black.opacity(0.36)))
                    }
                }

                Spacer()

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(endpoint.hostName)
                            .font(.title2.weight(.bold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Text("2K 120Hz · HEVC · UltraLink v7")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.78))
                        if !endpoint.formattedCode.isEmpty {
                            Text(endpoint.formattedCode)
                                .font(.caption2.monospaced())
                                .foregroundColor(.white.opacity(0.66))
                        }
                    }
                    Spacer()
                    Button(action: onConnect) {
                        HStack(spacing: 5) {
                            Image(systemName: "bolt.fill")
                            Text("连接")
                        }
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 11)
                        .background(Capsule().fill(NovaTheme.primaryGradient))
                        .shadow(color: NovaTheme.accent.opacity(0.55), radius: 10, x: 0, y: 4)
                    }
                }
            }
            .padding(18)
        }
        .frame(height: 196)
        .shadow(color: NovaTheme.accent.opacity(0.28), radius: 18, x: 0, y: 8)
        .onTapGesture(perform: onDetail)
    }
}

private struct CompactHostCard: View {
    let endpoint: HostEndpoint
    let isOnline: Bool
    let onPrimary: () -> Void
    let onDetail: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isOnline ? NovaTheme.heroGradient : LinearGradient(colors: [Color.gray.opacity(0.4), Color.gray.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 54, height: 54)
                Image(systemName: "desktopcomputer")
                    .font(.system(size: 22))
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(endpoint.hostName)
                    .font(.headline)
                    .lineLimit(1)
                Text(isOnline ? (endpoint.liveRouteTag.isEmpty ? "局域网在线" : endpoint.liveRouteTag) : "已离线 · \(endpoint.formattedCode)")
                    .font(.caption)
                    .foregroundColor(isOnline ? NovaTheme.cyan : .secondary)
            }
            Spacer()
            Button(action: onPrimary) {
                Text(isOnline ? "连接" : "唤醒")
                    .font(.caption.weight(.bold))
                    .foregroundColor(isOnline ? .white : .primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(isOnline ? AnyShapeStyle(NovaTheme.primaryGradient) : AnyShapeStyle(Color.gray.opacity(0.2))))
            }
        }
        .padding(12)
        .liquidGlassCard(cornerRadius: 18)
        .onTapGesture(perform: onDetail)
    }
}

private struct DeviceDetailSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let endpoint: HostEndpoint

    @State private var quickApps: [QuickLaunchApp] = []
    @State private var actionFeedback: String = ""
    @State private var terminalCmd: String = "hostname; Get-Date"
    @State private var terminalOut: String = ""
    @State private var showTerminal = false

    var body: some View {
        NavigationStack {
            List {
                Section("设备信息") {
                    LabeledContent("名称", value: endpoint.hostName)
                    if !endpoint.deviceId.isEmpty { LabeledContent("9 位识别码", value: endpoint.formattedCode) }
                    if !endpoint.lanIp.isEmpty { LabeledContent("局域网 IP", value: endpoint.lanIp) }
                    if !endpoint.publicIpv6.isEmpty { LabeledContent("公网 IPv6", value: endpoint.publicIpv6) }
                    if !endpoint.macAddress.isEmpty { LabeledContent("网卡 MAC", value: endpoint.macAddress) }
                }

                Section("远程控制") {
                    Button {
                        dismiss()
                        store.connect(to: endpoint)
                    } label: {
                        Label("立即发起 2K 120Hz 远控", systemImage: "bolt.fill")
                            .font(.headline)
                            .foregroundColor(NovaTheme.accent)
                    }
                }

                Section("远程电源与快捷指令") {
                    HStack(spacing: 10) {
                        quickActionBtn("锁屏", icon: "lock.fill", action: "lock")
                        quickActionBtn("休眠", icon: "moon.fill", action: "sleep")
                        quickActionBtn("重启", icon: "arrow.triangle.2.circlepath", action: "reboot")
                        quickActionBtn("关机", icon: "power", action: "shutdown")
                    }
                    .buttonStyle(.borderless)

                    if !endpoint.macAddress.isEmpty {
                        Button {
                            let ok = HostApiClient.sendWakeOnLan(macAddress: endpoint.macAddress)
                            actionFeedback = ok ? "已发送 WOL 魔术包 -> \(endpoint.macAddress)" : "MAC 地址无效"
                        } label: {
                            Label("发送 Wake-on-LAN 远程开机", systemImage: "sunrise.fill")
                        }
                    }

                    Button {
                        showTerminal.toggle()
                    } label: {
                        Label("远程 PowerShell 终端", systemImage: "terminal")
                    }

                    if !actionFeedback.isEmpty {
                        Text(actionFeedback)
                            .font(.caption)
                            .foregroundColor(NovaTheme.cyan)
                    }
                }

                if showTerminal {
                    Section("远程终端执行") {
                        TextField("输入 PowerShell 命令", text: $terminalCmd)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("执行命令") {
                            Task {
                                terminalOut = "执行中..."
                                terminalOut = await HostApiClient.execRemoteCommand(on: endpoint, auth: endpoint.auth, command: terminalCmd)
                            }
                        }
                        if !terminalOut.isEmpty {
                            Text(terminalOut)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                }

                if !quickApps.isEmpty {
                    Section("快速启动（来自电脑端同步）") {
                        ForEach(quickApps) { app in
                            Button {
                                Task {
                                    let ok = await HostApiClient.runQuickLaunchApp(on: endpoint, auth: endpoint.auth, appId: app.id)
                                    actionFeedback = ok ? "已在电脑启动「\(app.name)」" : "启动失败"
                                }
                            } label: {
                                HStack {
                                    Text(app.iconEmoji)
                                    Text(app.name)
                                    Spacer()
                                    Text("启动").font(.caption).foregroundColor(NovaTheme.accent)
                                }
                            }
                        }
                    }
                }

                Section {
                    Button(role: .destructive) {
                        store.removeSavedHost(endpoint)
                        dismiss()
                    } label: {
                        Label("移除该设备记录", systemImage: "trash")
                    }
                }
            }
            .navigationTitle(endpoint.hostName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .task {
                quickApps = await HostApiClient.fetchQuickLaunchApps(from: endpoint, auth: endpoint.auth)
            }
        }
    }

    private func quickActionBtn(_ title: String, icon: String, action: String) -> some View {
        Button {
            Task {
                let res = await HostApiClient.sendRemoteAction(to: endpoint, auth: endpoint.auth, action: action)
                actionFeedback = res.message
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 16))
                Text(title).font(.caption2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.gray.opacity(0.14)))
        }
    }
}
