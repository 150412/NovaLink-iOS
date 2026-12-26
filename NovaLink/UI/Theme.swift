import SwiftUI
import UIKit

/// Dual-tier iOS Liquid Glass Design System:
/// - iOS 26+ (Xcode 26 / Swift 6.2+): Authentic Apple Liquid Glass (`glassEffect`, `GlassEffectContainer`,
///   `UIGlassEffect`, `scrollEdgeEffectStyle`, interactive lens sheen & refraction).
/// - iOS 16–25: Real optical frosted glass (`Material.ultraThinMaterial` / `UIBlurEffect` + specular glaze + caustic rim).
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
    public static func textSecondary(dark: Bool) -> Color { dark ? Color(red: 0.620, green: 0.678, blue: 0.757) : Color(red: 0.278, green: 0.333, blue: 0.412) }
    public static func accentSoft(dark: Bool) -> Color { dark ? sky.opacity(0.22) : accentLight.opacity(0.14) }
    public static func pillBg(dark: Bool) -> Color { dark ? Color(red: 0.118, green: 0.176, blue: 0.306).opacity(0.62) : Color(red: 0.890, green: 0.933, blue: 0.988).opacity(0.72) }
    public static func inputBg(dark: Bool) -> Color { dark ? Color(red: 0.039, green: 0.071, blue: 0.141).opacity(0.56) : Color.white.opacity(0.68) }
    public static func borderColor(dark: Bool) -> Color { dark ? Color.white.opacity(0.20) : Color(red: 0.745, green: 0.800, blue: 0.878).opacity(0.72) }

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

    public static var isIOS26OrLater: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }

    /// Creates a UIKit visual effect backed by real `UIGlassEffect` on iOS 26+ or `UIBlurEffect` on iOS 16–25.
    public static func makeGlassVisualEffect(clear: Bool = false, interactive: Bool = false, dark: Bool = true, tintColor: UIColor? = nil) -> UIVisualEffect {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            let effect = UIGlassEffect(style: clear ? .clear : .regular)
            effect.isInteractive = interactive
            if let tint = tintColor {
                effect.tintColor = tint
            }
            return effect
        }
        #endif
        return UIBlurEffect(style: dark ? .systemUltraThinMaterialDark : .systemUltraThinMaterialLight)
    }

    /// Configures rounded corners using `cornerConfiguration` on iOS 26+ (preserving optical edge refraction).
    public static func applyGlassCorners(to view: UIView, radius: CGFloat, capsule: Bool = false) {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if capsule {
                view.cornerConfiguration = .capsule()
            } else {
                view.cornerConfiguration = .uniformCorners(radius: .fixed(radius))
            }
            return
        }
        #endif
        view.layer.cornerRadius = capsule ? min(view.bounds.width, view.bounds.height) * 0.5 : radius
        view.layer.cornerCurve = .continuous
        view.clipsToBounds = true
    }
}

// MARK: - 3-Orb Ambient Aurora Background (Refraction source for Liquid Glass)

public struct AmbientBackground: View {
    @Environment(\.colorScheme) private var scheme

    public init() {}

    public var body: some View {
        let dark = (scheme == .dark)
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: dark
                        ? [Color(red: 0.016, green: 0.035, blue: 0.086), Color(red: 0.027, green: 0.059, blue: 0.137), Color(red: 0.020, green: 0.039, blue: 0.090)]
                        : [Color(red: 0.878, green: 0.922, blue: 0.984), Color(red: 0.941, green: 0.961, blue: 0.996), Color(red: 0.871, green: 0.918, blue: 0.976)],
                    startPoint: .topLeading,
                    endPoint: UnitPoint(x: 0.25, y: 1.0)
                )

                // Orb 1: Top-Left Sapphire
                RadialGradient(
                    colors: [Color(red: 0.145, green: 0.388, blue: 0.922).opacity(dark ? 0.34 : 0.22), .clear],
                    center: UnitPoint(x: 0.14, y: 0.06),
                    startRadius: 0,
                    endRadius: geo.size.width * 0.95
                )
                // Orb 2: Top-Right Cyan
                RadialGradient(
                    colors: [Color(red: 0.024, green: 0.714, blue: 0.831).opacity(dark ? 0.26 : 0.18), .clear],
                    center: UnitPoint(x: 0.90, y: 0.22),
                    startRadius: 0,
                    endRadius: geo.size.width * 0.82
                )
                // Orb 3: Bottom-Center Violet
                RadialGradient(
                    colors: [Color(red: 0.486, green: 0.227, blue: 0.929).opacity(dark ? 0.22 : 0.15), .clear],
                    center: UnitPoint(x: 0.45, y: 0.84),
                    startRadius: 0,
                    endRadius: geo.size.width * 0.88
                )
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: - Glass Effect Grouping Container (Morphs & shares lighting on iOS 26+)

public struct NovaGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    public init(spacing: CGFloat = 12, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    public var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

// MARK: - Optical Liquid Glass Card & Shape Modifiers

public struct LiquidGlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let shape: S
    let isNavBar: Bool
    let isSubCard: Bool
    let interactive: Bool
    let forceDark: Bool
    let tint: Color?
    let clearStyle: Bool

    public func body(content: Content) -> some View {
        let dark = forceDark || (scheme == .dark)

        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            let effectiveTint: Color? = {
                if let tint = tint { return tint }
                if isNavBar {
                    return dark
                        ? Color(red: 0.055, green: 0.094, blue: 0.184).opacity(0.42)
                        : Color.white.opacity(0.28)
                }
                if isSubCard {
                    return dark
                        ? Color(red: 0.098, green: 0.157, blue: 0.282).opacity(0.32)
                        : Color.white.opacity(0.36)
                }
                return dark
                    ? Color(red: 0.067, green: 0.114, blue: 0.220).opacity(0.38)
                    : Color.white.opacity(0.44)
            }()

            let baseGlass: Glass = clearStyle ? .clear : .regular
            let tintedGlass: Glass = effectiveTint.map { baseGlass.tint($0) } ?? baseGlass
            let finalGlass: Glass = interactive ? tintedGlass.interactive() : tintedGlass

            return AnyView(
                content
                    .glassEffect(finalGlass, in: shape)
            )
        }
        #endif

        return AnyView(fallbackMaterialBody(content: content, dark: dark))
    }

    private func fallbackMaterialBody(content: Content, dark: Bool) -> some View {
        let topFill: Color
        let botFill: Color
        if let tint = tint {
            topFill = tint.opacity(dark ? 0.56 : 0.42)
            botFill = tint.opacity(dark ? 0.42 : 0.30)
        } else if isNavBar {
            topFill = dark ? Color(red: 0.067, green: 0.106, blue: 0.196).opacity(0.62) : Color.white.opacity(0.62)
            botFill = dark ? Color(red: 0.043, green: 0.075, blue: 0.145).opacity(0.56) : Color(red: 0.94, green: 0.96, blue: 1.0).opacity(0.54)
        } else if isSubCard {
            topFill = dark ? Color(red: 0.106, green: 0.165, blue: 0.290).opacity(0.44) : Color.white.opacity(0.52)
            botFill = dark ? Color(red: 0.075, green: 0.122, blue: 0.227).opacity(0.36) : Color(red: 0.93, green: 0.96, blue: 1.0).opacity(0.44)
        } else {
            topFill = dark ? Color(red: 0.090, green: 0.145, blue: 0.267).opacity(0.52) : Color.white.opacity(0.62)
            botFill = dark ? Color(red: 0.055, green: 0.098, blue: 0.188).opacity(0.44) : Color(red: 0.95, green: 0.97, blue: 1.0).opacity(0.52)
        }

        return content
            .background(
                ZStack {
                    shape.fill(isNavBar ? .thinMaterial : .ultraThinMaterial)
                    shape.fill(LinearGradient(colors: [topFill, botFill], startPoint: .top, endPoint: .bottom))
                    // Upper Specular Sheen Glaze
                    LinearGradient(
                        colors: [Color.white.opacity(dark ? 0.16 : 0.48), Color.white.opacity(dark ? 0.03 : 0.08), .clear],
                        startPoint: .top,
                        endPoint: .center
                    )
                    .clipShape(shape)
                    // Caustic Rim Border
                    shape.strokeBorder(
                        LinearGradient(
                            colors: dark
                                ? [Color.white.opacity(0.36), Color.white.opacity(0.11), NovaTheme.sky.opacity(0.26)]
                                : [Color.white.opacity(0.95), Color(red: 0.76, green: 0.82, blue: 0.90).opacity(0.55), Color(red: 0.54, green: 0.74, blue: 0.98).opacity(0.65)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                }
                .allowsHitTesting(false)
            )
            .clipShape(shape)
    }
}

public extension View {
    func liquidGlassCard(
        cornerRadius: CGFloat = 18,
        isNavBar: Bool = false,
        isSubCard: Bool = false,
        interactive: Bool = false,
        forceDark: Bool = false,
        tint: Color? = nil,
        clearStyle: Bool = false
    ) -> some View {
        modifier(LiquidGlassSurfaceModifier(
            shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            isNavBar: isNavBar,
            isSubCard: isSubCard,
            interactive: interactive,
            forceDark: forceDark,
            tint: tint,
            clearStyle: clearStyle
        ))
    }

    func liquidGlassCapsule(
        interactive: Bool = false,
        forceDark: Bool = false,
        tint: Color? = nil,
        clearStyle: Bool = false
    ) -> some View {
        modifier(LiquidGlassSurfaceModifier(
            shape: Capsule(),
            isNavBar: false,
            isSubCard: false,
            interactive: interactive,
            forceDark: forceDark,
            tint: tint,
            clearStyle: clearStyle
        ))
    }

    func liquidGlassCircle(
        interactive: Bool = false,
        forceDark: Bool = false,
        tint: Color? = nil,
        clearStyle: Bool = false
    ) -> some View {
        modifier(LiquidGlassSurfaceModifier(
            shape: Circle(),
            isNavBar: false,
            isSubCard: false,
            interactive: interactive,
            forceDark: forceDark,
            tint: tint,
            clearStyle: clearStyle
        ))
    }

    /// Applies soft optical scroll-edge fade under Liquid Glass toolbars on iOS 26+.
    @ViewBuilder
    func novaSoftScrollEdges(_ edges: Edge.Set = .all) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.scrollEdgeEffectStyle(.soft, for: edges)
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// Bottom breathing room so scrollable content always clears the tab bar cleanly.
    @ViewBuilder
    func novaTabScrollBottomPadding() -> some View {
        if #available(iOS 26.0, *) {
            self.padding(.bottom, 28)
        } else {
            self.padding(.bottom, 20)
        }
    }
}

// MARK: - Procedural Win11 Wavy Hero Fallback Wallpaper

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
        .allowsHitTesting(false)
    }
}

// MARK: - Accessible Liquid Glass Toggle Switch (Full-capsule Button hit area)

public struct TogglePillSwitch: View {
    @Environment(\.colorScheme) private var scheme
    @Binding var isOn: Bool

    public init(isOn: Binding<Bool>) {
        self._isOn = isOn
    }

    public var body: some View {
        let dark = (scheme == .dark)
        Button {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.80)) {
                isOn.toggle()
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn
                          ? AnyShapeStyle(NovaTheme.darkPrimaryGradient)
                          : AnyShapeStyle(dark ? Color.white.opacity(0.16) : Color(red: 0.74, green: 0.79, blue: 0.87).opacity(0.75)))
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.white.opacity(isOn ? 0.35 : (dark ? 0.20 : 0.55)), lineWidth: 0.8)
                    )
                    .frame(width: 50, height: 30)

                Capsule()
                    .fill(Color.white)
                    .frame(width: 26, height: 24)
                    .shadow(color: Color.black.opacity(0.20), radius: 2.5, x: 0, y: 1.2)
                    .padding(3)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : [.isButton])
        .accessibilityValue(isOn ? "开" : "关")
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
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(title)
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(NovaTheme.textPrimary(dark: dark))
                .lineLimit(1)
                .minimumScaleFactor(0.78)
        }
    }
}
