import SwiftUI

/// 1:1 SwiftUI port of Android Tab 4 (偏好设置 · Studio Control Center):
/// Brand Identity Banner (gold v2.2479.0081 badge + native WxH 120Hz), 2x2 Visual Bento Grid
/// (默认画质 / 默认触控 / 界面缩放 / 外观主题), Language card, and 2 grouped Liquid Glass cards.
public struct SettingsTabView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme

    @State private var showQualityDialog = false
    @State private var showTouchDialog = false
    @State private var showScaleDialog = false
    @State private var showLangDialog = false
    @State private var showWallQualityDialog = false
    @State private var showWallFpsDialog = false

    public init() {}

    private var languageLabel: String {
        switch store.appLanguage {
        case "zh-CN": return "简体中文"
        case "en": return "English"
        case "zh-TW": return "繁體中文"
        case "ja": return "日本語"
        default: return "跟随系统 (Auto)"
        }
    }

    public var body: some View {
        let dark = (scheme == .dark)
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                EditorialHeaderView(eyebrow: "NOVALINK · STUDIO", title: "偏好设置")
                    .padding(.top, 4)
                    .padding(.bottom, 16)

                // Brand Identity Banner Card
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .fill(NovaTheme.primaryGradient)
                            .frame(width: 50, height: 50)
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(Color(red: 0.05, green: 0.09, blue: 0.21))
                            .frame(width: 46, height: 46)
                        Image(systemName: "bolt.horizontal.circle.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(NovaTheme.primaryGradient)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("NovaLink")
                                .font(.system(size: 16.8, weight: .bold))
                                .foregroundColor(NovaTheme.textPrimary(dark: dark))
                            Text("v\(AppConstants.appVersion)")
                                .font(.system(size: 9.8, weight: .bold))
                                .foregroundColor(Color(red: 0.039, green: 0.059, blue: 0.102))
                                .padding(.horizontal, 6.5).padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 8).fill(NovaTheme.goldBadgeGradient))
                        }
                        Text("UltraLink v7 · 适配 \(store.phoneNativeW)×\(store.phoneNativeH) 120Hz")
                            .font(.system(size: 11.2))
                            .foregroundColor(NovaTheme.textSecondary(dark: dark))
                    }
                    Spacer()
                }
                .padding(16)
                .liquidGlassCard(cornerRadius: 22)

                // 2x2 Visual Bento Selector Grid
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    settingsBento(icon: "sparkles.tv", color: NovaTheme.accentDark, label: "默认画质", value: store.activePreset.shortTitle) {
                        showQualityDialog = true
                    }
                    settingsBento(icon: "hand.point.up.left.fill", color: NovaTheme.cyan, label: "默认触控", value: store.inputMode.shortTitle) {
                        showTouchDialog = true
                    }
                    settingsBento(icon: "ruler.fill", color: NovaTheme.violet, label: "界面缩放", value: "\(Int(round(store.uiScaleFactor * 100)))%") {
                        showScaleDialog = true
                    }
                    settingsBento(icon: dark ? "moon.stars.fill" : "sun.max.fill", color: NovaTheme.amber, label: "外观主题", value: store.darkTheme ? "深色液态玻璃" : "浅色液态玻璃") {
                        withAnimation(.easeInOut(duration: 0.22)) { store.darkTheme.toggle() }
                    }
                }
                .padding(.top, 14)

                // Prominent Language Selector Card
                Button { showLangDialog = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "globe")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(Color(red: 0.055, green: 0.647, blue: 0.914))
                            .frame(width: 34, height: 34)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color(red: 0.055, green: 0.647, blue: 0.914).opacity(0.14)))
                        Text("界面语言")
                            .font(.system(size: 14.2, weight: .bold))
                            .foregroundColor(NovaTheme.textPrimary(dark: dark))
                        Spacer()
                        Text("\(languageLabel)  ›")
                            .font(.system(size: 12.6, weight: .bold))
                            .foregroundColor(NovaTheme.eyebrow(dark: dark))
                    }
                    .padding(.leading, 16).padding(.trailing, 14).padding(.vertical, 14)
                    .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .liquidGlassCard(cornerRadius: 18, interactive: true)
                }
                .buttonStyle(.plain)
                .padding(.top, 10)

                // Group 1: 串流与网络性能
                sectionLabel("串流与网络性能")
                VStack(spacing: 0) {
                    switchRow(icon: "square.grid.2x2", title: "首页实时屏幕墙预览", isOn: $store.screenWallEnabled)
                    rowDivider
                    pickerRow(icon: "sparkles.tv", title: "屏幕墙画质", value: store.wallQuality.shortTitle) { showWallQualityDialog = true }
                    rowDivider
                    pickerRow(icon: "speedometer", title: "屏幕墙帧率", value: "\(store.wallFps) FPS") { showWallFpsDialog = true }
                    rowDivider
                    switchRow(icon: "display", title: "HEVC 硬解优先", isOn: $store.preferHevc)
                    rowDivider
                    switchRow(icon: "bolt.fill", title: "异地弱网低延迟保护", isOn: $store.p2pSmartOpt)
                    rowDivider
                    switchRow(icon: "shield.fill", title: "断线自动重连", isOn: $store.autoReconnect)
                }
                .padding(.leading, 16).padding(.trailing, 14).padding(.vertical, 4)
                .liquidGlassCard(cornerRadius: 20)

                // Group 2: 交互与影音体验
                sectionLabel("交互与影音体验")
                VStack(spacing: 0) {
                    switchRow(icon: "speaker.wave.2.fill", title: "远程高保真音频", isOn: $store.enableAudio)
                    rowDivider
                    switchRow(icon: "waveform.path.ecg", title: "性能状态浮窗", isOn: $store.showHud)
                    rowDivider
                    switchRow(icon: "gamecontroller.fill", title: "细腻触觉震动", isOn: $store.hapticEnabled)
                    rowDivider
                    switchRow(icon: "moon.fill", title: "液态玻璃深色外观", isOn: Binding(get: { store.darkTheme }, set: { v in withAnimation(.easeInOut(duration: 0.22)) { store.darkTheme = v } }))
                }
                .padding(.leading, 16).padding(.trailing, 14).padding(.vertical, 4)
                .liquidGlassCard(cornerRadius: 20)

                // About Footer
                Text("NovaLink v\(AppConstants.appVersion) · UltraLink v7 Engine")
                    .font(.system(size: 10.8))
                    .foregroundColor(NovaTheme.textSecondary(dark: dark))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 18)
                    .padding(.bottom, 6)
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .novaTabScrollBottomPadding()
        }
        .novaSoftScrollEdges()
        .confirmationDialog("默认画质", isPresented: $showQualityDialog) {
            ForEach(store.qualityPresets) { p in
                Button(p.title) { store.qualityLevel = p.id }
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("默认触控方式", isPresented: $showTouchDialog) {
            ForEach(TouchControlMode.allCases) { m in
                Button(m.title) { store.inputMode = m }
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("界面缩放比例", isPresented: $showScaleDialog) {
            Button("紧凑 90%") { store.uiScaleFactor = 0.90 }
            Button("标准 100%") { store.uiScaleFactor = 1.00 }
            Button("舒适 110%") { store.uiScaleFactor = 1.10 }
            Button("大字 120%") { store.uiScaleFactor = 1.20 }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("选择界面语言", isPresented: $showLangDialog) {
            Button("跟随系统 (Auto)") { store.appLanguage = "auto" }
            Button("简体中文") { store.appLanguage = "zh-CN" }
            Button("English") { store.appLanguage = "en" }
            Button("繁體中文") { store.appLanguage = "zh-TW" }
            Button("日本語") { store.appLanguage = "ja" }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("屏幕墙画质", isPresented: $showWallQualityDialog) {
            ForEach(WallQualityMode.allCases) { q in
                Button(q.detailTitle) { store.wallQuality = q }
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("屏幕墙帧率", isPresented: $showWallFpsDialog) {
            Button("5 FPS · 极省电巡检") { store.wallFps = 5 }
            Button("15 FPS · 节能流畅") { store.wallFps = 15 }
            Button("30 FPS · 丝滑实时") { store.wallFps = 30 }
            Button("60 FPS · 电竞高刷") { store.wallFps = 60 }
            Button("取消", role: .cancel) {}
        }
    }

    private func settingsBento(icon: String, color: Color, label: String, value: String, action: @escaping () -> Void) -> some View {
        let dark = (scheme == .dark)
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(color)
                        .frame(width: 30, height: 30)
                        .background(RoundedRectangle(cornerRadius: 10).fill(color.opacity(dark ? 0.18 : 0.12)))
                    Text(label)
                        .font(.system(size: 11.5))
                        .foregroundColor(NovaTheme.textSecondary(dark: dark))
                    Spacer()
                }
                Text(value)
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundColor(NovaTheme.textPrimary(dark: dark))
                    .lineLimit(1)
                    .padding(.top, 10)
            }
            .padding(.horizontal, 14).padding(.vertical, 13)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .liquidGlassCard(cornerRadius: 18, interactive: true)
        }
        .buttonStyle(.plain)
    }

    private func sectionLabel(_ title: String) -> some View {
        let dark = (scheme == .dark)
        return Text(title)
            .font(.system(size: 11.8, weight: .bold))
            .tracking(0.5)
            .foregroundColor(NovaTheme.textSecondary(dark: dark))
            .padding(.leading, 4).padding(.top, 18).padding(.bottom, 8)
    }

    private func switchRow(icon: String, title: String, isOn: Binding<Bool>) -> some View {
        let dark = (scheme == .dark)
        return HStack(spacing: 12) {
            iconMedallion(icon)
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(NovaTheme.textPrimary(dark: dark))
            Spacer()
            TogglePillSwitch(isOn: isOn)
        }
        .padding(.vertical, 12)
    }

    private func pickerRow(icon: String, title: String, value: String, action: @escaping () -> Void) -> some View {
        let dark = (scheme == .dark)
        return Button(action: action) {
            HStack(spacing: 12) {
                iconMedallion(icon)
                Text(title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(NovaTheme.textPrimary(dark: dark))
                Spacer()
                Text("\(value)  ›")
                    .font(.system(size: 12.6, weight: .bold))
                    .foregroundColor(NovaTheme.eyebrow(dark: dark))
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func iconMedallion(_ name: String) -> some View {
        let dark = (scheme == .dark)
        return Image(systemName: name)
            .font(.system(size: 14.5, weight: .semibold))
            .foregroundColor(dark ? Color(red: 0.376, green: 0.647, blue: 0.980) : NovaTheme.accentLight)
            .frame(width: 32, height: 32)
            .background(RoundedRectangle(cornerRadius: 10).fill(NovaTheme.accentSoft(dark: dark)))
    }

    private var rowDivider: some View {
        let dark = (scheme == .dark)
        return Rectangle()
            .fill(NovaTheme.borderColor(dark: dark).opacity(0.65))
            .frame(height: 0.65)
            .padding(.leading, 44)
    }
}
