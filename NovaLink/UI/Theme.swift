import SwiftUI

public enum NovaTheme {
    public static let accent = Color(red: 0.145, green: 0.388, blue: 0.922) // #2563EB Cosmic Sapphire
    public static let cyan = Color(red: 0.220, green: 0.741, blue: 0.973)   // #38BDF8
    public static let emerald = Color(red: 0.063, green: 0.725, blue: 0.506)
    public static let amber = Color(red: 0.961, green: 0.620, blue: 0.043)
    public static let crimson = Color(red: 0.863, green: 0.149, blue: 0.149)

    public static let primaryGradient = LinearGradient(
        colors: [Color(red: 0.145, green: 0.388, blue: 0.922), Color(red: 0.220, green: 0.741, blue: 0.973)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    public static let heroGradient = LinearGradient(
        colors: [
            Color(red: 0.051, green: 0.094, blue: 0.212),
            Color(red: 0.086, green: 0.200, blue: 0.424),
            Color(red: 0.145, green: 0.388, blue: 0.922),
            Color(red: 0.220, green: 0.741, blue: 0.973)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    public static func color(fromHex hex: String) -> Color {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        if clean.count == 6 {
            var val: UInt64 = 0
            Scanner(string: clean).scanHexInt64(&val)
            let r = Double((val >> 16) & 0xFF) / 255.0
            let g = Double((val >> 8) & 0xFF) / 255.0
            let b = Double(val & 0xFF) / 255.0
            return Color(red: r, green: g, blue: b)
        }
        return cyan
    }
}

public struct LiquidGlassCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var cornerRadius: CGFloat = 18

    public func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(scheme == .dark ? Color(red: 0.09, green: 0.12, blue: 0.19).opacity(0.88) : Color.white.opacity(0.92))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(scheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.06), lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(scheme == .dark ? 0.30 : 0.06), radius: 14, x: 0, y: 6)
            )
    }
}

public extension View {
    func liquidGlassCard(cornerRadius: CGFloat = 18) -> some View {
        modifier(LiquidGlassCardModifier(cornerRadius: cornerRadius))
    }
}

public struct AmbientBackground: View {
    @Environment(\.colorScheme) private var scheme

    public init() {}

    public var body: some View {
        ZStack {
            (scheme == .dark ? Color(red: 0.04, green: 0.06, blue: 0.11) : Color(red: 0.94, green: 0.96, blue: 0.99))
                .ignoresSafeArea()
            Circle()
                .fill(NovaTheme.accent.opacity(scheme == .dark ? 0.16 : 0.10))
                .frame(width: 340, height: 340)
                .blur(radius: 70)
                .offset(x: -120, y: -260)
            Circle()
                .fill(NovaTheme.cyan.opacity(scheme == .dark ? 0.14 : 0.09))
                .frame(width: 300, height: 300)
                .blur(radius: 70)
                .offset(x: 130, y: 240)
        }
        .allowsHitTesting(false)
    }
}
