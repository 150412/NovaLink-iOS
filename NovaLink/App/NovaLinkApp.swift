import SwiftUI

@MainActor
public final class AppStore: ObservableObject {
    @Published public var lanHosts: [HostEndpoint] = []
    @Published public var savedHosts: [HostEndpoint] = []
    @Published public var wanStatuses: [String: WanHostStatus] = [:]
    @Published public var isScanning: Bool = false
    @Published public var localIPv6: String = ""

    // Settings
    @Published public var qualityIndex: Int { didSet { UserDefaults.standard.set(qualityIndex, forKey: "nl_quality") } }
    @Published public var preferHevc: Bool { didSet { UserDefaults.standard.set(preferHevc, forKey: "nl_hevc") } }
    @Published public var enableAudio: Bool { didSet { UserDefaults.standard.set(enableAudio, forKey: "nl_audio") } }
    @Published public var showHud: Bool { didSet { UserDefaults.standard.set(showHud, forKey: "nl_hud") } }
    @Published public var touchMode: TouchControlMode { didSet { UserDefaults.standard.set(touchMode.rawValue, forKey: "nl_touch_mode") } }
    @Published public var customRelay: String { didSet { UserDefaults.standard.set(customRelay, forKey: "nl_custom_relay") } }
    @Published public var darkTheme: Bool { didSet { UserDefaults.standard.set(darkTheme, forKey: "nl_dark_theme") } }

    // Virtual buttons persistence
    @Published public var buttonSchemes: [VirtualButtonScheme] = []
    @Published public var activeSchemeId: String { didSet { UserDefaults.standard.set(activeSchemeId, forKey: "nl_active_scheme") } }
    @Published public var virtualButtonsEnabled: Bool { didSet { UserDefaults.standard.set(virtualButtonsEnabled, forKey: "nl_vbtn_enabled") } }
    @Published public var virtualButtonOpacity: Double { didSet { UserDefaults.standard.set(virtualButtonOpacity, forKey: "nl_vbtn_opacity") } }

    // Active full-screen stream session target
    @Published public var activeStreamTarget: HostEndpoint? = nil
    @Published public var selectedTransferHost: HostEndpoint? = nil

    private let presenceMonitor = WanPresenceMonitor()
    private let savedHostsKey = "nl_saved_hosts_v1"
    private let buttonSchemesKey = "nl_vbtn_schemes_v1"

    public init() {
        let ud = UserDefaults.standard
        self.qualityIndex = ud.object(forKey: "nl_quality") as? Int ?? 0
        self.preferHevc = ud.object(forKey: "nl_hevc") as? Bool ?? true
        self.enableAudio = ud.object(forKey: "nl_audio") as? Bool ?? true
        self.showHud = ud.object(forKey: "nl_hud") as? Bool ?? true
        self.touchMode = TouchControlMode(rawValue: ud.string(forKey: "nl_touch_mode") ?? "") ?? .trackpad
        self.customRelay = ud.string(forKey: "nl_custom_relay") ?? ""
        self.darkTheme = ud.object(forKey: "nl_dark_theme") as? Bool ?? true
        self.activeSchemeId = ud.string(forKey: "nl_active_scheme") ?? "preset_fps"
        self.virtualButtonsEnabled = ud.object(forKey: "nl_vbtn_enabled") as? Bool ?? false
        self.virtualButtonOpacity = ud.object(forKey: "nl_vbtn_opacity") as? Double ?? 0.72

        HostApiClient.captureDeviceName()
        loadSavedHosts()
        loadButtonSchemes()
        refreshNetworkInfo()
        startPresenceMonitor()
    }

    public var activePreset: QualityPreset {
        QualityPreset.forIndex(qualityIndex)
    }

    public var activeScheme: VirtualButtonScheme {
        buttonSchemes.first(where: { $0.id == activeSchemeId }) ?? buttonSchemes.first ?? VirtualButtonScheme.defaultSchemes()[0]
    }

    public var onlineHosts: [HostEndpoint] {
        var result: [HostEndpoint] = []
        var seen = Set<String>()

        for var lan in lanHosts {
            if let saved = savedHosts.first(where: { $0.stableKey == lan.stableKey }) {
                if lan.auth.isEmpty { lan.auth = saved.auth }
                if lan.macAddress.isEmpty { lan.macAddress = saved.macAddress }
                lan.pinned = saved.pinned
            }
            lan.isOnline = true
            lan.liveRouteTag = "局域网"
            if seen.insert(lan.stableKey).inserted {
                result.append(lan)
            }
        }

        for saved in savedHosts {
            guard !seen.contains(saved.stableKey) else { continue }
            let cleanId = saved.deviceId.filter(\.isNumber)
            if let st = wanStatuses[cleanId] {
                var copy = saved
                if !st.hostName.isEmpty { copy.hostName = st.hostName }
                if !st.lanIp.isEmpty { copy.lanIp = st.lanIp }
                if !st.publicIpv6.isEmpty { copy.publicIpv6 = st.publicIpv6 }
                copy.udpPort = st.udpPort
                copy.isOnline = true
                copy.isLocked = st.locked
                copy.liveLatencyMs = st.rttMs
                copy.liveRouteTag = st.locked ? "异地在线 · 锁屏中" : (!copy.publicIpv6.isEmpty ? "异地在线 · IPv6" : "异地在线")
                if seen.insert(copy.stableKey).inserted {
                    result.append(copy)
                }
            }
        }
        return result
    }

    public var offlineHosts: [HostEndpoint] {
        let onKeys = Set(onlineHosts.map(\.stableKey))
        return savedHosts.filter { !onKeys.contains($0.stableKey) }
    }

    public func refreshNetworkInfo() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let v6 = PosixUdpSocket.detectActiveGlobalIPv6()
            DispatchQueue.main.async {
                self?.localIPv6 = v6
            }
        }
    }

    public func scanLan() async {
        guard !isScanning else { return }
        isScanning = true
        let found = await LanScanner.scan(timeoutMs: 1100)
        self.lanHosts = found
        self.isScanning = false

        for ep in found {
            upsertSavedHost(ep, updateTimestamp: false)
            Task { await HostApiClient.sendHeartbeat(to: ep, auth: ep.auth) }
        }
        if selectedTransferHost == nil {
            selectedTransferHost = onlineHosts.first ?? savedHosts.first
        }
    }

    public func startPresenceMonitor() {
        presenceMonitor.start(hosts: savedHosts) { [weak self] statuses in
            self?.wanStatuses = statuses
        }
    }

    public func upsertSavedHost(_ incoming: HostEndpoint, updateTimestamp: Bool = true) {
        if let idx = savedHosts.firstIndex(where: { $0.stableKey == incoming.stableKey }) {
            var cur = savedHosts[idx]
            if !incoming.hostName.isEmpty && !incoming.hostName.hasPrefix("远程电脑") { cur.hostName = incoming.hostName }
            if !incoming.lanIp.isEmpty { cur.lanIp = incoming.lanIp }
            if !incoming.publicIpv6.isEmpty { cur.publicIpv6 = incoming.publicIpv6 }
            if !incoming.deviceId.isEmpty { cur.deviceId = incoming.deviceId }
            if !incoming.macAddress.isEmpty { cur.macAddress = incoming.macAddress }
            if !incoming.auth.isEmpty { cur.auth = incoming.auth }
            if !incoming.customRelay.isEmpty { cur.customRelay = incoming.customRelay }
            cur.coordPort = incoming.coordPort > 0 ? incoming.coordPort : cur.coordPort
            cur.udpPort = incoming.udpPort > 0 ? incoming.udpPort : cur.udpPort
            if updateTimestamp { cur.lastConnectedMs = UltraLinkProtocol.nowEpochMs() }
            savedHosts[idx] = cur
        } else {
            var copy = incoming
            if updateTimestamp { copy.lastConnectedMs = UltraLinkProtocol.nowEpochMs() }
            savedHosts.insert(copy, at: 0)
        }
        saveSavedHosts()
        startPresenceMonitor()
    }

    public func removeSavedHost(_ ep: HostEndpoint) {
        savedHosts.removeAll { $0.stableKey == ep.stableKey }
        saveSavedHosts()
        startPresenceMonitor()
    }

    public func connect(to ep: HostEndpoint) {
        upsertSavedHost(ep, updateTimestamp: true)
        selectedTransferHost = ep
        Task { await HostApiClient.sendHeartbeat(to: ep, auth: ep.auth) }
        activeStreamTarget = ep
    }

    public func parseAndConnectQr(_ raw: String) -> HostEndpoint? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: trimmed) else { return nil }
        let items = comps.queryItems ?? []
        func q(_ name: String) -> String { items.first(where: { $0.name.lowercased() == name.lowercased() })?.value ?? "" }

        var ep = HostEndpoint()
        ep.hostName = q("name").isEmpty ? "Windows PC" : q("name")
        ep.deviceId = q("id").filter(\.isNumber)
        ep.lanIp = q("ip").isEmpty ? (comps.host ?? "") : q("ip")
        if ep.lanIp == "connect" { ep.lanIp = "" }
        ep.publicIpv6 = q("ipv6")
        ep.auth = !q("auth").isEmpty ? q("auth") : (!q("pass").isEmpty ? q("pass") : q("token"))
        ep.macAddress = q("mac")
        if let cp = Int(q("coordPort")), cp > 0 { ep.coordPort = cp }
        if let up = Int(q("udpPort")), up > 0 { ep.udpPort = up }

        guard !ep.lanIp.isEmpty || ep.deviceId.count == 9 || !ep.publicIpv6.isEmpty else { return nil }
        upsertSavedHost(ep, updateTimestamp: true)
        return ep
    }

    // MARK: - Virtual Button Scheme Management

    public func updateActiveScheme(_ scheme: VirtualButtonScheme) {
        if let idx = buttonSchemes.firstIndex(where: { $0.id == scheme.id }) {
            buttonSchemes[idx] = scheme
        } else {
            buttonSchemes.append(scheme)
        }
        saveButtonSchemes()
    }

    public func createCustomScheme(name: String) {
        let base = activeScheme
        let scheme = VirtualButtonScheme(id: "custom_\(UUID().uuidString.prefix(8))", name: name, builtIn: false, items: base.items)
        buttonSchemes.append(scheme)
        activeSchemeId = scheme.id
        saveButtonSchemes()
    }

    public func resetBuiltInSchemes() {
        let customs = buttonSchemes.filter { !$0.builtIn }
        buttonSchemes = VirtualButtonScheme.defaultSchemes() + customs
        saveButtonSchemes()
    }

    private func loadSavedHosts() {
        guard let data = UserDefaults.standard.data(forKey: savedHostsKey),
              let decoded = try? JSONDecoder().decode([HostEndpoint].self, from: data) else { return }
        savedHosts = decoded
    }

    private func saveSavedHosts() {
        if let data = try? JSONEncoder().encode(savedHosts) {
            UserDefaults.standard.set(data, forKey: savedHostsKey)
        }
    }

    private func loadButtonSchemes() {
        if let data = UserDefaults.standard.data(forKey: buttonSchemesKey),
           let decoded = try? JSONDecoder().decode([VirtualButtonScheme].self, from: data),
           !decoded.isEmpty {
            buttonSchemes = decoded
        } else {
            buttonSchemes = VirtualButtonScheme.defaultSchemes()
            saveButtonSchemes()
        }
    }

    private func saveButtonSchemes() {
        if let data = try? JSONEncoder().encode(buttonSchemes) {
            UserDefaults.standard.set(data, forKey: buttonSchemesKey)
        }
    }
}

@main
struct NovaLinkApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(store)
                .preferredColorScheme(store.darkTheme ? .dark : .light)
                .onOpenURL { url in
                    if let ep = store.parseAndConnectQr(url.absoluteString) {
                        store.connect(to: ep)
                    }
                }
        }
    }
}
