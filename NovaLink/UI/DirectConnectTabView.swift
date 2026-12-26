import SwiftUI
import UIKit

/// 1:1 SwiftUI port of Android Tab 2 (异地直连):
/// 2-Column Bento Quick Tiles (扫码秒连 + 口令直连), Hero 9-Digit Direct Connect Card with live IPv6/STUN badge,
/// 3 persisted inputs (9-digit ID, 6-digit auth, custom UDP relay), and 2-button action row.
public struct DirectConnectTabView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme

    @State private var showQrScanner = false
    @State private var showLinkDialog = false
    @State private var pasteLinkText = ""
    @State private var alertMessage: String? = nil

    public init() {}

    public var body: some View {
        let dark = (scheme == .dark)
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                EditorialHeaderView(eyebrow: "NOVALINK · ZERO-VPN", title: "异地直连")
                    .padding(.top, 4)

                // 2-Column Bento Quick Tiles (扫码秒连 + 口令直连)
                NovaGlassContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        quickBento(icon: "qrcode.viewfinder", color: NovaTheme.accentDark, title: "扫码秒连", subtitle: "扫描电脑二维码配对") {
                            showQrScanner = true
                        }
                        quickBento(icon: "link", color: NovaTheme.cyan, title: "口令直连", subtitle: "自动读取邀请链接") {
                            let clip = UIPasteboard.general.string ?? ""
                            pasteLinkText = (clip.lowercased().contains("moonshine://") || clip.lowercased().contains("/connect?")) ? clip : ""
                            showLinkDialog = true
                        }
                    }
                }

                // Hero 9-Digit Device ID Direct Connect Card
                VStack(alignment: .leading, spacing: 0) {
                    Text("9 位设备识别码直连")
                        .font(.system(size: 15.2, weight: .bold))
                        .foregroundColor(NovaTheme.textPrimary(dark: dark))
                    Text("原生 IPv6 + IPv4 STUN/ICE 穿透 · 无需系统 VPN · 最高 2K 120Hz")
                        .font(.system(size: 11.5))
                        .foregroundColor(NovaTheme.textSecondary(dark: dark))
                        .padding(.top, 3)

                    // Live IPv6 / STUN Status Badge
                    Text(store.localIPv6.isEmpty
                         ? "⚡ IPv4 STUN 打洞模式 · 零VPN直连，无需系统VPN权限"
                         : "⚡ ✅ 本机公网 IPv6 就绪 · 零VPN直连，无需系统VPN权限")
                        .font(.system(size: 11.8, weight: .bold))
                        .foregroundColor(NovaTheme.eyebrow(dark: dark))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(NovaTheme.accentSoft(dark: dark))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(NovaTheme.eyebrow(dark: dark).opacity(0.22), lineWidth: 0.8))
                        )
                        .padding(.top, 10)

                    // Input 1: 9-Digit Device ID (Monospace Bold)
                    TextField("输入电脑 9 位设备识别码（如 236 732 516）", text: $store.lastTunnelId)
                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(NovaTheme.inputBg(dark: dark)).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(NovaTheme.borderColor(dark: dark), lineWidth: 1)))
                        .padding(.top, 12)

                    // Input 2: 6-Digit Access Passcode
                    TextField("6 位访问密码（可留空使用免密）", text: $store.lastAuthCode)
                        .font(.system(size: 14))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(NovaTheme.inputBg(dark: dark)).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(NovaTheme.borderColor(dark: dark), lineWidth: 1)))
                        .padding(.top, 10)

                    // Input 3: Optional Custom UDP Relay
                    TextField("自定义 UDP 中继服务器（可选）", text: $store.customRelay)
                        .font(.system(size: 14))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(NovaTheme.inputBg(dark: dark)).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(NovaTheme.borderColor(dark: dark), lineWidth: 1)))
                        .padding(.top, 10)

                    // 2-Button Action Row
                    HStack(spacing: 10) {
                        Button {
                            store.refreshNetworkInfo()
                            alertMessage = store.localIPv6.isEmpty ? "已保存中继并刷新网络（当前 IPv4 STUN 模式）" : "已保存中继并刷新（公网 IPv6：\(store.localIPv6)）"
                        } label: {
                            Text("保存中继/刷新")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundColor(dark ? Color(red: 0.796, green: 0.835, blue: 0.882) : NovaTheme.accentLight)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .liquidGlassCard(cornerRadius: 14, isSubCard: true, interactive: true)
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)

                        Button(action: startDirectConnect) {
                            Text("⚡ 立即异地直连")
                                .font(.system(size: 14.5, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(NovaTheme.primaryGradient).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.32), lineWidth: 0.9)))
                                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.top, 14)
                }
                .padding(16)
                .liquidGlassCard(cornerRadius: 20)
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .novaTabScrollBottomPadding()
        }
        .novaSoftScrollEdges()
        .onAppear { store.refreshNetworkInfo() }
        .sheet(isPresented: $showQrScanner) {
            QrScannerView { code in
                showQrScanner = false
                if let ep = HostEndpoint.parseQrOrUrl(code) {
                    store.connect(to: ep)
                } else {
                    alertMessage = "无法识别的 NovaLink 二维码"
                }
            }
        }
        .alert("通过连接口令接入", isPresented: $showLinkDialog) {
            TextField("粘贴 moonshine://connect?... 链接", text: $pasteLinkText)
            Button("取消", role: .cancel) {}
            Button("立即连接") {
                if let ep = HostEndpoint.parseQrOrUrl(pasteLinkText) {
                    store.connect(to: ep)
                } else {
                    alertMessage = "无效的连接口令或链接"
                }
            }
        }
        .alert("提示", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private func quickBento(icon: String, color: Color, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        let dark = (scheme == .dark)
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(color)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(color.opacity(dark ? 0.18 : 0.11)))
                Text(title).font(.system(size: 14.5, weight: .bold)).foregroundColor(NovaTheme.textPrimary(dark: dark)).padding(.top, 10)
                Text(subtitle).font(.system(size: 11)).foregroundColor(NovaTheme.textSecondary(dark: dark)).padding(.top, 3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .liquidGlassCard(cornerRadius: 18, interactive: true)
        }
        .buttonStyle(.plain)
    }

    private func startDirectConnect() {
        let raw = store.lastTunnelId.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = raw.filter(\.isNumber)
        let isIp = raw.contains(".") || raw.contains(":")
        var ep = HostEndpoint()
        if isIp {
            if raw.contains(":") { ep.publicIpv6 = raw } else { ep.lanIp = raw }
            ep.hostName = "电脑 \(raw)"
        } else {
            guard digits.count == 9 else {
                alertMessage = "请输入完整的 9 位电脑设备识别码（或局域网 IP）"
                return
            }
            ep.deviceId = digits
            ep.hostName = "远程电脑 \(ep.formattedCode)"
            ep.isP2p = true
        }
        ep.auth = store.lastAuthCode.trimmingCharacters(in: .whitespacesAndNewlines)
        ep.customRelay = store.customRelay.trimmingCharacters(in: .whitespacesAndNewlines)
        store.connect(to: ep)
    }
}
