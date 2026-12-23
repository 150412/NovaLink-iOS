import SwiftUI

public struct DirectConnectTabView: View {
    @EnvironmentObject private var store: AppStore
    @State private var targetInput: String = ""
    @State private var authInput: String = ""
    @State private var relayInput: String = ""
    @State private var alertMessage: String? = nil

    public init() {}

    public var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("NOVALINK · ZERO-VPN P2P")
                                .font(.caption2.weight(.bold))
                                .tracking(1.5)
                                .foregroundColor(NovaTheme.cyan)
                            Text("异地直连")
                                .font(.system(size: 26, weight: .bold))
                        }

                        // Network Status Pill
                        HStack(spacing: 10) {
                            Image(systemName: store.localIPv6.isEmpty ? "network" : "bolt.shield.fill")
                                .foregroundColor(store.localIPv6.isEmpty ? NovaTheme.amber : NovaTheme.emerald)
                                .font(.title3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.localIPv6.isEmpty ? "IPv4 STUN 打洞模式" : "本机公网 IPv6 直连就绪")
                                    .font(.subheadline.weight(.bold))
                                Text(store.localIPv6.isEmpty ? "无需系统 VPN 权限 · 5G/宽带自动双向 UDP 打洞" : store.localIPv6)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                store.refreshNetworkInfo()
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.caption.weight(.bold))
                            }
                        }
                        .padding(14)
                        .liquidGlassCard(cornerRadius: 16)

                        // Direct Connect Form Card
                        VStack(alignment: .leading, spacing: 12) {
                            Text("连接远程电脑")
                                .font(.headline)
                            Text("输入电脑端显示的 9 位识别码（跨网 5G 直连）或局域网 IP 地址。")
                                .font(.caption)
                                .foregroundColor(.secondary)

                            VStack(alignment: .leading, spacing: 6) {
                                Text("9 位识别码或局域网 IP")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.secondary)
                                TextField("例如 123 456 789 或 192.168.1.10", text: $targetInput)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .keyboardType(.numbersAndPunctuation)
                                    .padding(12)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.gray.opacity(0.12)))
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("6 位连接密码（同 Wi-Fi 免密可留空）")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.secondary)
                                TextField("输入临时或固定访问密码", text: $authInput)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .padding(12)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.gray.opacity(0.12)))
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("画质与刷新率预设")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.secondary)
                                Picker("画质预设", selection: $store.qualityIndex) {
                                    ForEach(QualityPreset.all) { p in
                                        Text("\(p.title) (\(p.width)×\(p.height))").tag(p.id)
                                    }
                                }
                                .pickerStyle(.menu)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Color.gray.opacity(0.12)))
                            }

                            Button(action: startManualConnect) {
                                HStack {
                                    Image(systemName: "bolt.fill")
                                    Text("立即发起 120Hz 直连")
                                }
                                .font(.headline)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(NovaTheme.primaryGradient))
                            }
                            .padding(.top, 4)
                        }
                        .padding(16)
                        .liquidGlassCard(cornerRadius: 20)

                        // Optional Custom Stateless UDP Relay
                        VStack(alignment: .leading, spacing: 10) {
                            Text("可选：自建极速 UDP 中继（对称 NAT 兜底）")
                                .font(.subheadline.weight(.bold))
                            Text("95% 场景走免费 0 中继 P2P 直连；仅当双端均无 IPv6 且均为严格对称 NAT 时填写。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            HStack {
                                TextField("例如 relay.example.com:47997", text: $relayInput)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.gray.opacity(0.12)))
                                Button("保存") {
                                    store.customRelay = relayInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                    alertMessage = "已保存中继地址设置"
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                        .padding(16)
                        .liquidGlassCard(cornerRadius: 18)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                relayInput = store.customRelay
            }
            .alert("提示", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }

    private func startManualConnect() {
        let raw = targetInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            alertMessage = "请输入对方电脑的 9 位识别码或局域网 IP 地址"
            return
        }
        let digits = raw.filter(\.isNumber)
        let isIp = raw.contains(".") || raw.contains(":")
        var ep = HostEndpoint()
        if isIp {
            if raw.contains(":") {
                ep.publicIpv6 = raw
            } else {
                ep.lanIp = raw
            }
            ep.hostName = "电脑 \(raw)"
        } else {
            guard digits.count == 9 else {
                alertMessage = "识别码需为 9 位数字，或输入局域网 IPv4 / 公网 IPv6 地址"
                return
            }
            ep.deviceId = digits
            ep.hostName = "远程电脑 \(ep.formattedCode)"
            ep.isP2p = true
        }
        ep.auth = authInput.trimmingCharacters(in: .whitespacesAndNewlines)
        ep.customRelay = store.customRelay
        store.connect(to: ep)
    }
}
