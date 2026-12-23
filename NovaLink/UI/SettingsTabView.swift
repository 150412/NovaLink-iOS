import SwiftUI

public struct SettingsTabView: View {
    @EnvironmentObject private var store: AppStore

    public init() {}

    public var body: some View {
        NavigationStack {
            List {
                Section("画面与 120Hz 串流") {
                    Picker("默认画质与刷新率", selection: $store.qualityIndex) {
                        ForEach(QualityPreset.all) { preset in
                            Text("\(preset.title)").tag(preset.id)
                        }
                    }
                    Toggle("优先 HEVC (H.265) 硬件解码", isOn: $store.preferHevc)
                    Toggle("同步播放电脑声音 (48kHz 立体声)", isOn: $store.enableAudio)
                    Toggle("显示实时性能悬浮 HUD (FPS / RTT)", isOn: $store.showHud)
                }

                Section("触控与手游/端游虚拟按键") {
                    Picker("触控操作方式", selection: $store.touchMode) {
                        ForEach(TouchControlMode.allCases) { m in
                            Text(m.title).tag(m)
                        }
                    }
                    Toggle("进入远控自动显示虚拟按键", isOn: $store.virtualButtonsEnabled)
                    Picker("默认虚拟按键方案", selection: $store.activeSchemeId) {
                        ForEach(store.buttonSchemes) { scheme in
                            Text(scheme.name).tag(scheme.id)
                        }
                    }
                    VStack(alignment: .leading) {
                        HStack {
                            Text("虚拟按键透明度")
                            Spacer()
                            Text("\(Int(store.virtualButtonOpacity * 100))%")
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $store.virtualButtonOpacity, in: 0.2...1.0, step: 0.05)
                    }
                    Button("恢复内置默认虚拟按键预设") {
                        store.resetBuiltInSchemes()
                    }
                }

                Section("外观") {
                    Toggle("深色液态玻璃外观", isOn: $store.darkTheme)
                }

                Section("关于 NovaLink iOS") {
                    LabeledContent("版本号", value: "v\(AppConstants.appVersion)")
                    LabeledContent("传输协议", value: "UltraLink v7 (Zero-VPN P2P)")
                    LabeledContent("视频解码", value: "VideoToolbox 120Hz ProMotion")
                    LabeledContent("本机设备 ID", value: HostApiClient.clientDeviceId())
                }
            }
            .navigationTitle("设置")
        }
    }
}
