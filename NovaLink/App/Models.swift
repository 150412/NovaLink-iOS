import Foundation

public enum AppConstants {
    public static let appVersion = "2.1.259a"
    public static let osName = "iOS"
    public static let defaultUdpPort: Int = 47996
    public static let defaultRelayPort: Int = 47997
    public static let defaultCoordPort: Int = 47991
    public static let discoveryPort: Int = 47992
}

public struct HostEndpoint: Identifiable, Codable, Hashable {
    public var id: String { stableKey }
    public var hostName: String = "Windows PC"
    public var deviceId: String = ""
    public var lanIp: String = ""
    public var publicIpv6: String = ""
    public var stunIpv4: String = ""
    public var macAddress: String = ""
    public var coordPort: Int = AppConstants.defaultCoordPort
    public var udpPort: Int = AppConstants.defaultUdpPort
    public var auth: String = ""
    public var customRelay: String = ""
    public var isP2p: Bool = false
    public var sunshineReady: Bool = true
    public var pinned: Bool = false
    public var lastConnectedMs: Int64 = 0

    // Transient live state (not persisted)
    public var isOnline: Bool = false
    public var liveRouteTag: String = ""
    public var liveLatencyMs: Int = -1
    public var isLocked: Bool = false

    enum CodingKeys: String, CodingKey {
        case hostName, deviceId, lanIp, publicIpv6, stunIpv4, macAddress
        case coordPort, udpPort, auth, customRelay, isP2p, sunshineReady, pinned, lastConnectedMs
    }

    public init(
        hostName: String = "Windows PC",
        deviceId: String = "",
        lanIp: String = "",
        publicIpv6: String = "",
        stunIpv4: String = "",
        macAddress: String = "",
        coordPort: Int = AppConstants.defaultCoordPort,
        udpPort: Int = AppConstants.defaultUdpPort,
        auth: String = "",
        customRelay: String = "",
        isP2p: Bool = false,
        sunshineReady: Bool = true,
        pinned: Bool = false,
        lastConnectedMs: Int64 = 0
    ) {
        self.hostName = hostName
        self.deviceId = deviceId
        self.lanIp = lanIp
        self.publicIpv6 = publicIpv6
        self.stunIpv4 = stunIpv4
        self.macAddress = macAddress
        self.coordPort = coordPort
        self.udpPort = udpPort
        self.auth = auth
        self.customRelay = customRelay
        self.isP2p = isP2p
        self.sunshineReady = sunshineReady
        self.pinned = pinned
        self.lastConnectedMs = lastConnectedMs
    }

    public var stableKey: String {
        let digits = deviceId.filter(\.isNumber)
        if digits.count == 9 { return "id_\(digits)" }
        if !lanIp.trimmingCharacters(in: .whitespaces).isEmpty { return "ip_\(lanIp.trimmingCharacters(in: .whitespaces))" }
        if !publicIpv6.trimmingCharacters(in: .whitespaces).isEmpty { return "v6_\(publicIpv6.trimmingCharacters(in: .whitespaces))" }
        return "name_\(hostName)"
    }

    public var formattedCode: String {
        let d = deviceId.filter(\.isNumber)
        if d.count == 9 {
            let i1 = d.index(d.startIndex, offsetBy: 3)
            let i2 = d.index(d.startIndex, offsetBy: 6)
            return "\(d[..<i1]) \(d[i1..<i2]) \(d[i2...])"
        }
        return !deviceId.isEmpty ? deviceId : lanIp
    }

    public var preferredHttpHost: String {
        if !lanIp.trimmingCharacters(in: .whitespaces).isEmpty { return lanIp.trimmingCharacters(in: .whitespaces) }
        if !publicIpv6.trimmingCharacters(in: .whitespaces).isEmpty { return publicIpv6.trimmingCharacters(in: .whitespaces) }
        return ""
    }
}

public struct QualityPreset: Identifiable, Hashable {
    public let id: Int
    public let title: String
    public let subtitle: String
    public let width: Int
    public let height: Int
    public let fps: Int
    public let bitrateKbps: Int

    public static let all: [QualityPreset] = [
        QualityPreset(id: 0, title: "2K 120Hz 原画高刷", subtitle: "2560×1440 · 120 FPS · 45 Mbps", width: 2560, height: 1440, fps: 120, bitrateKbps: 45_000),
        QualityPreset(id: 1, title: "2K 60Hz 极清流畅", subtitle: "2560×1440 · 60 FPS · 32 Mbps", width: 2560, height: 1440, fps: 60, bitrateKbps: 32_000),
        QualityPreset(id: 2, title: "1080P 120Hz 电竞", subtitle: "1920×1080 · 120 FPS · 28 Mbps", width: 1920, height: 1080, fps: 120, bitrateKbps: 28_000),
        QualityPreset(id: 3, title: "1080P 60Hz 均衡", subtitle: "1920×1080 · 60 FPS · 16 Mbps", width: 1920, height: 1080, fps: 60, bitrateKbps: 16_000),
        QualityPreset(id: 4, title: "720P 60Hz 5G省流", subtitle: "1280×720 · 60 FPS · 8 Mbps", width: 1280, height: 720, fps: 60, bitrateKbps: 8_000)
    ]

    public static func forIndex(_ idx: Int) -> QualityPreset {
        if idx >= 0 && idx < all.count { return all[idx] }
        return all[0]
    }
}

public enum TouchControlMode: String, Codable, CaseIterable, Identifiable {
    case trackpad = "trackpad"
    case direct = "direct"

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .trackpad: return "精密触控板模式（推荐）"
        case .direct: return "直接触控点击模式"
        }
    }
}

public struct RemoteSharedFile: Identifiable, Hashable {
    public let id: String
    public let name: String
    public let size: Int64
    public let sizeText: String
    public let timestamp: String
}

public struct QuickLaunchApp: Identifiable, Hashable {
    public let id: String
    public let name: String
    public let iconEmoji: String
}

// MARK: - Customizable Virtual Game / PC Control Buttons

public enum VirtualButtonKind: String, Codable, CaseIterable, Identifiable {
    case key = "key"
    case mouseLeft = "mouse_left"
    case mouseRight = "mouse_right"
    case joystickWASD = "joystick_wasd"
    case combo = "combo"

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .key: return "键盘按键"
        case .mouseLeft: return "鼠标左键"
        case .mouseRight: return "鼠标右键"
        case .joystickWASD: return "WASD 虚拟摇杆"
        case .combo: return "组合快捷键"
        }
    }
}

public struct VirtualButtonItem: Identifiable, Codable, Hashable {
    public var id: String = UUID().uuidString
    public var label: String
    public var kind: VirtualButtonKind
    public var vkCodes: [UInt16] // Windows VK codes
    public var normX: Double     // 0.0 ... 1.0
    public var normY: Double     // 0.0 ... 1.0
    public var size: Double      // diameter in pt (44...140)
    public var colorHex: String  // e.g. "#38BDF8"
    public var toggleMode: Bool = false

    public init(
        id: String = UUID().uuidString,
        label: String,
        kind: VirtualButtonKind,
        vkCodes: [UInt16] = [],
        normX: Double,
        normY: Double,
        size: Double = 56,
        colorHex: String = "#38BDF8",
        toggleMode: Bool = false
    ) {
        self.id = id
        self.label = label
        self.kind = kind
        self.vkCodes = vkCodes
        self.normX = normX
        self.normY = normY
        self.size = size
        self.colorHex = colorHex
        self.toggleMode = toggleMode
    }
}

public struct VirtualButtonScheme: Identifiable, Codable, Hashable {
    public var id: String
    public var name: String
    public var builtIn: Bool
    public var items: [VirtualButtonItem]

    public static func defaultSchemes() -> [VirtualButtonScheme] {
        [
            VirtualButtonScheme(
                id: "preset_fps",
                name: "FPS 端游键鼠（WASD + 射击）",
                builtIn: true,
                items: [
                    VirtualButtonItem(label: "WASD", kind: .joystickWASD, vkCodes: [0x57, 0x41, 0x53, 0x44], normX: 0.14, normY: 0.72, size: 128, colorHex: "#38BDF8"),
                    VirtualButtonItem(label: "开火", kind: .mouseLeft, vkCodes: [], normX: 0.87, normY: 0.68, size: 70, colorHex: "#EF4444"),
                    VirtualButtonItem(label: "开镜", kind: .mouseRight, vkCodes: [], normX: 0.89, normY: 0.44, size: 58, colorHex: "#F59E0B"),
                    VirtualButtonItem(label: "跳", kind: .key, vkCodes: [0x20], normX: 0.76, normY: 0.79, size: 56, colorHex: "#10B981"),
                    VirtualButtonItem(label: "蹲", kind: .key, vkCodes: [0x43], normX: 0.67, normY: 0.83, size: 52, colorHex: "#A855F7"),
                    VirtualButtonItem(label: "换弹", kind: .key, vkCodes: [0x52], normX: 0.77, normY: 0.56, size: 52, colorHex: "#38BDF8"),
                    VirtualButtonItem(label: "互动", kind: .key, vkCodes: [0x46], normX: 0.68, normY: 0.64, size: 50, colorHex: "#38BDF8"),
                    VirtualButtonItem(label: "冲刺", kind: .key, vkCodes: [0x10], normX: 0.14, normY: 0.42, size: 50, colorHex: "#10B981", toggleMode: true),
                    VirtualButtonItem(label: "背包", kind: .key, vkCodes: [0x09], normX: 0.25, normY: 0.86, size: 48, colorHex: "#94A3B8"),
                    VirtualButtonItem(label: "Esc", kind: .key, vkCodes: [0x1B], normX: 0.08, normY: 0.16, size: 46, colorHex: "#94A3B8")
                ]
            ),
            VirtualButtonScheme(
                id: "preset_rpg",
                name: "动作 RPG / 原神（WASD + 技能）",
                builtIn: true,
                items: [
                    VirtualButtonItem(label: "WASD", kind: .joystickWASD, vkCodes: [0x57, 0x41, 0x53, 0x44], normX: 0.14, normY: 0.72, size: 128, colorHex: "#38BDF8"),
                    VirtualButtonItem(label: "普攻", kind: .mouseLeft, vkCodes: [], normX: 0.87, normY: 0.72, size: 68, colorHex: "#EF4444"),
                    VirtualButtonItem(label: "闪避", kind: .mouseRight, vkCodes: [], normX: 0.77, normY: 0.83, size: 56, colorHex: "#F59E0B"),
                    VirtualButtonItem(label: "E 技", kind: .key, vkCodes: [0x45], normX: 0.76, normY: 0.62, size: 56, colorHex: "#38BDF8"),
                    VirtualButtonItem(label: "Q 大", kind: .key, vkCodes: [0x51], normX: 0.88, normY: 0.47, size: 60, colorHex: "#A855F7"),
                    VirtualButtonItem(label: "跳", kind: .key, vkCodes: [0x20], normX: 0.67, normY: 0.80, size: 52, colorHex: "#10B981"),
                    VirtualButtonItem(label: "1", kind: .key, vkCodes: [0x31], normX: 0.92, normY: 0.22, size: 44, colorHex: "#94A3B8"),
                    VirtualButtonItem(label: "2", kind: .key, vkCodes: [0x32], normX: 0.84, normY: 0.22, size: 44, colorHex: "#94A3B8"),
                    VirtualButtonItem(label: "3", kind: .key, vkCodes: [0x33], normX: 0.76, normY: 0.22, size: 44, colorHex: "#94A3B8"),
                    VirtualButtonItem(label: "F", kind: .key, vkCodes: [0x46], normX: 0.66, normY: 0.58, size: 48, colorHex: "#10B981")
                ]
            ),
            VirtualButtonScheme(
                id: "preset_office",
                name: "桌面办公快捷按钮",
                builtIn: true,
                items: [
                    VirtualButtonItem(label: "左键", kind: .mouseLeft, vkCodes: [], normX: 0.88, normY: 0.74, size: 62, colorHex: "#38BDF8"),
                    VirtualButtonItem(label: "右键", kind: .mouseRight, vkCodes: [], normX: 0.78, normY: 0.74, size: 58, colorHex: "#F59E0B"),
                    VirtualButtonItem(label: "复制", kind: .combo, vkCodes: [0x11, 0x43], normX: 0.12, normY: 0.76, size: 52, colorHex: "#10B981"),
                    VirtualButtonItem(label: "粘贴", kind: .combo, vkCodes: [0x11, 0x56], normX: 0.22, normY: 0.76, size: 52, colorHex: "#10B981"),
                    VirtualButtonItem(label: "撤销", kind: .combo, vkCodes: [0x11, 0x5A], normX: 0.12, normY: 0.60, size: 52, colorHex: "#A855F7"),
                    VirtualButtonItem(label: "切窗", kind: .combo, vkCodes: [0x12, 0x09], normX: 0.22, normY: 0.60, size: 52, colorHex: "#38BDF8"),
                    VirtualButtonItem(label: "回车", kind: .key, vkCodes: [0x0D], normX: 0.88, normY: 0.56, size: 54, colorHex: "#38BDF8"),
                    VirtualButtonItem(label: "Esc", kind: .key, vkCodes: [0x1B], normX: 0.08, normY: 0.18, size: 48, colorHex: "#94A3B8")
                ]
            )
        ]
    }
}

public enum WinVK {
    public static let commonKeys: [(name: String, code: UInt16)] = [
        ("W", 0x57), ("A", 0x41), ("S", 0x53), ("D", 0x44),
        ("Q", 0x51), ("E", 0x45), ("R", 0x52), ("F", 0x46),
        ("G", 0x47), ("C", 0x43), ("V", 0x56), ("X", 0x58),
        ("Z", 0x5A), ("B", 0x42), ("M", 0x4D), ("I", 0x49),
        ("1", 0x31), ("2", 0x32), ("3", 0x33), ("4", 0x34), ("5", 0x35),
        ("Space", 0x20), ("Shift", 0x10), ("Ctrl", 0x11), ("Alt", 0x12),
        ("Tab", 0x09), ("Enter", 0x0D), ("Esc", 0x1B), ("Back", 0x08),
        ("Win", 0x5B), ("F1", 0x70), ("F2", 0x71), ("F3", 0x72), ("F4", 0x73), ("F5", 0x74),
        ("↑", 0x26), ("↓", 0x28), ("←", 0x25), ("→", 0x27)
    ]

    public static func name(for code: UInt16) -> String {
        commonKeys.first(where: { $0.code == code })?.name ?? String(format: "0x%02X", code)
    }
}
