import SwiftUI
import UIKit

/// 1:1 SwiftUI port of Android's exact Obsidian Dark & Crystal Light Liquid Glass theme system.
public enum NovaTheme {
    // Primary Brand & Semantic Tokens
    public static let accentDark = Color(red: 0.231, green: 0.510, blue: 0.965)   // #3B82F6
    public static let accentLight = Color(red: 0.145, green: 0.388, blue: 0.922)  // #2563EB
    public static let accent = Color(red: 0.145, green: 0.388, blue: 0.922)
    public static let cyan = Color(red: 0.024, green: 0.714, blue: 0.831)         // #06B6D4
    public static let sky = Color(red: 0.220, green: 0.741, blue: 0.973)          // #38BDF8
    public static let emerald = Color(red: 0.063, green: 0.725, blue: 0.506)      // #10B981
    public static let amber = Color(red: 0.961, green: 0.620, blue: 0.043)        // #F59E0B
    public static let crimson = Color(red: 0.882, green: 0.114, blue: 0.282)      // #E11D48
    public static let violet = Color(red: 0.545, green: 0.361, blue: 0.965)       // #8B5CF6

    public static func accent(dark: Bool) -> Color { dark ? accentDark : accentLight }
    public static func eyebrow(dark: Bool) -> Color { dark ? sky : accentLight }
    public static func textPrimary(dark: Bool) -> Color { dark ? Color(red: 0.973, green: 0.980, blue: 0.988) : Color(red: 0.043, green: 0.071, blue: 0.129) }
    public static func textSecondary(dark: Bool) -> Color { dark ? Color(red: 0.580, green: 0.639, blue: 0.722) : Color(red: 0.278, green: 0.333, blue: 0.412) }
    public static func accentSoft(dark: Bool) -> Color { dark ? sky.opacity(0.227) : accentLight.opacity(0.149) }
    public static func pillBg(dark: Bool) -> Color { dark ? Color(red: 0.106, green: 0.165, blue: 0.290).opacity(0.74) : Color(red: 0.890, green: 0.933, blue: 0.988).opacity(0.82) }
    public static func inputBg(dark: Bool) -> Color { dark ? Color(red: 0.039, green: 0.071, blue: 0.141).opacity(0.72) : Color.white.opacity(0.89) }
    public static func borderColor(dark: Bool) -> Color { dark ? Color.white.opacity(0.22) : Color(red: 0.796, green: 0.835, blue: 0.882).opacity(0.78) }

    public static let primaryGradient = LinearGradient(
        colors: [Color(red: 0.145, green: 0.388, blue: 0.922), Color(red: 0.024, green: 0.714, blue: 0.831)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    public static let darkPrimaryGradient = LinearGradient(
        colors: [Color(red: 0.231, green: 0.510, blue: 0.965), Color(red: 0.024, green: 0.714, blue: 0.831)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    public static let goldBadgeGradient = LinearGradient(
        colors: [Color(red: 0.992, green: 0.902, blue: 0.541), Color(red: 0.961, green: 0.620, blue: 0.043)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    public static func color(fromArgb argb: UInt32) -> Color {
        let a = Double((argb >> 24) & 0xFF) / 255.0
        let r = Double((argb >> 16) & 0xFF) / 255.0
        let g = Double((argb >> 8) & 0xFF) / 255.0
        let b = Double(argb & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b, opacity: a)
    }
}

// MARK: - 3-Orb Ambient Aurora Background (1:1 Android AmbientSurfaceDrawable)

public struct AmbientBackground: View {
    @Environment(\.colorScheme) private var scheme

    public init() {}

    public var body: some View {
        let dark = (scheme == .dark)
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: dark
                        ? [Color(red: 0.020, green: 0.039, blue: 0.094), Color(red: 0.031, green: 0.063, blue: 0.141), Color(red: 0.024, green: 0.043, blue: 0.094)]
                        : [Color(red: 0.902, green: 0.937, blue: 0.984), Color(red: 0.949, green: 0.965, blue: 0.996), Color(red: 0.894, green: 0.933, blue: 0.980)],
                    startPoint: .topLeading,
                    endPoint: UnitPoint(x: 0.25, y: 1.0)
                )

                // Orb 1: Top-Left Sapphire
                RadialGradient(
                    colors: [Color(red: 0.145, green: 0.388, blue: 0.922).opacity(dark ? 0.26 : 0.18), .clear],
                    center: UnitPoint(x: 0.14, y: 0.06),
                    startRadius: 0,
                    endRadius: geo.size.width * 0.92
                )
                // Orb 2: Top-Right Cyan
                RadialGradient(
                    colors: [Color(red: 0.024, green: 0.714, blue: 0.831).opacity(dark ? 0.21 : 0.15), .clear],
                    center: UnitPoint(x: 0.90, y: 0.22),
                    startRadius: 0,
                    endRadius: geo.size.width * 0.78
                )
                // Orb 3: Bottom-Center Violet
                RadialGradient(
                    colors: [Color(red: 0.486, green: 0.227, blue: 0.929).opacity(dark ? 0.18 : 0.125), .clear],
                    center: UnitPoint(x: 0.45, y: 0.84),
                    startRadius: 0,
                    endRadius: geo.size.width * 0.85
                )
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: - 3-Layer Caustic Liquid Glass Card (1:1 Android GlassCardDrawable, zero drop shadow)

public struct LiquidGlassCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var cornerRadius: CGFloat = 18
    var isNavBar: Bool = false
    var isSubCard: Bool = false

    public func body(content: Content) -> some View {
        let dark = (scheme == .dark)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        let topFill: Color
        let botFill: Color
        if isNavBar {
            topFill = dark ? Color(red: 0.08, green: 0.12, blue: 0.21).opacity(0.90) : Color(red: 0.98, green: 0.99, blue: 1.0).opacity(0.95)
            botFill = dark ? Color(red: 0.047, green: 0.082, blue: 0.157).opacity(0.84) : Color(red: 0.95, green: 0.97, blue: 1.0).opacity(0.88)
        } else if isSubCard {
            topFill = dark ? Color(red: 0.11, green: 0.17, blue: 0.30).opacity(0.72) : Color(red: 0.96, green: 0.98, blue: 1.0).opacity(0.84)
            botFill = dark ? Color(red: 0.08, green: 0.13, blue: 0.24).opacity(0.62) : Color(red: 0.93, green: 0.96, blue: 1.0).opacity(0.75)
        } else {
            topFill = dark ? Color(red: 0.10, green: 0.16, blue: 0.29).opacity(0.80) : Color.white.opacity(0.93)
            botFill = dark ? Color(red: 0.06, green: 0.105, blue: 0.196).opacity(0.70) : Color(red: 0.96, green: 0.98, blue: 1.0).opacity(0.84)
        }

        return content
            .background(
                ZStack {
                    shape.fill(LinearGradient(colors: [topFill, botFill], startPoint: .top, endPoint: .bottom))
                    // Upper Specular Sheen Glaze
                    VStack(spacing: 0) {
                        LinearGradient(
                            colors: [Color.white.opacity(dark ? 0.15 : 0.48), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 34)
                        Spacer(minLength: 0)
                    }
                    .clipShape(shape)
                    // Caustic Rim Border
                    shape.stroke(
                        LinearGradient(
                            colors: dark
                                ? [Color.white.opacity(0.39), Color.white.opacity(0.13), NovaTheme.sky.opacity(0.28)]
                                : [Color.white, Color(red: 0.796, green: 0.835, blue: 0.882).opacity(0.66), Color(red: 0.576, green: 0.773, blue: 0.992).opacity(0.72)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1.0
                    )
                }
            )
    }
}

public extension View {
    func liquidGlassCard(cornerRadius: CGFloat = 18, isNavBar: Bool = false, isSubCard: Bool = false) -> some View {
        modifier(LiquidGlassCardModifier(cornerRadius: cornerRadius, isNavBar: isNavBar, isSubCard: isSubCard))
    }
}

// MARK: - Procedural Win11 Wavy Hero Fallback Wallpaper (1:1 Win11WallpaperDrawable)

public struct Win11WallpaperView: View {
    let muted: Bool

    public init(muted: Bool = false) {
        self.muted = muted
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: muted
                        ? [Color(red: 0.118, green: 0.161, blue: 0.231), Color(red: 0.200, green: 0.255, blue: 0.333), Color(red: 0.278, green: 0.333, blue: 0.412)]
                        : [Color(red: 0.051, green: 0.094, blue: 0.212), Color(red: 0.086, green: 0.200, blue: 0.424), Color(red: 0.145, green: 0.388, blue: 0.922), Color(red: 0.220, green: 0.741, blue: 0.973)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [Color(red: 0.388, green: 0.400, blue: 0.945).opacity(muted ? 0.40 : 0.67), .clear],
                    center: UnitPoint(x: 0.28, y: 0.78),
                    startRadius: 0,
                    endRadius: max(geo.size.width, geo.size.height) * 0.60
                )
                RadialGradient(
                    colors: [Color(red: 0.220, green: 0.741, blue: 0.973).opacity(muted ? 0.33 : 0.73), .clear],
                    center: UnitPoint(x: 0.78, y: 0.22),
                    startRadius: 0,
                    endRadius: max(geo.size.width, geo.size.height) * 0.50
                )
            }
        }
    }
}

// MARK: - Custom 48x28pt TogglePillView (1:1 Android TogglePillView)

public struct TogglePillSwitch: View {
    @Environment(\.colorScheme) private var scheme
    @Binding var isOn: Bool

    public init(isOn: Binding<Bool>) {
        self._isOn = isOn
    }

    public var body: some View {
        let dark = (scheme == .dark)
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn
                      ? AnyShapeStyle(NovaTheme.darkPrimaryGradient)
                      : AnyShapeStyle(dark ? Color(red: 0.149, green: 0.196, blue: 0.282) : Color(red: 0.816, green: 0.851, blue: 0.910)))
                .frame(width: 48, height: 28)

            Circle()
                .fill(Color.white)
                .frame(width: 22, height: 22)
                .shadow(color: Color.black.opacity(0.19), radius: 2, x: 0, y: 1.2)
                .padding(3)
        }
        .animation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.22), value: isOn)
        .onTapGesture {
            isOn.toggle()
        }
    }
}

// MARK: - Editorial Header Helper

public struct EditorialHeaderView: View {
    @Environment(\.colorScheme) private var scheme
    let eyebrow: String
    let title: String

    public init(eyebrow: String, title: String) {
        self.eyebrow = eyebrow
        self.title = title
    }

    public var body: some View {
        let dark = (scheme == .dark)
        VStack(alignment: .leading, spacing: 2) {
            Text(eyebrow)
                .font(.system(size: 10.2, weight: .bold))
                .tracking(1.4)
                .foregroundColor(NovaTheme.eyebrow(dark: dark))
            Text(title)
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(NovaTheme.textPrimary(dark: dark))
        }
    }
}
