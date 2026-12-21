import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

public extension Color {
    /// Initializes a `Color` from a 6-digit (`#RRGGBB` or `RRGGBB`) or 8-digit (`#AARRGGBB`) hex string.
    init(hex: String) {
        let cleaned = hex
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b, a) = (int >> 16, int >> 8 & 0xFF, int & 0xFF, 255)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (r, g, b, a) = (0, 0, 0, 255)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: Double(a) / 255.0
        )
    }

    /// Creates a dynamic light/dark adaptive `Color` from two hex codes.
    static func adaptive(light: String, dark: String) -> Color {
        #if canImport(UIKit)
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(Color(hex: dark))
                : UIColor(Color(hex: light))
        })
        #else
        return Color(hex: light)
        #endif
    }
}

/// Complete Crewline 32-token light/dark color system (Design System §2).
public enum CrewColor {
    // Brand & Semantic
    public static let primary = Color.adaptive(light: "#1A73E8", dark: "#3BB3FF")
    public static let primaryVariant = Color.adaptive(light: "#155CB1", dark: "#2A9DDC")
    public static let secondary = Color.adaptive(light: "#34C759", dark: "#5AC8FA")
    public static let secondaryVariant = Color.adaptive(light: "#2E7D32", dark: "#4A99D6")
    public static let accent = Color.adaptive(light: "#EA4335", dark: "#FF6B6B")
    public static let accentVariant = Color.adaptive(light: "#B72E2B", dark: "#E64B41")
    public static let success = Color.adaptive(light: "#34A853", dark: "#50C873")
    public static let warning = Color.adaptive(light: "#FBBC05", dark: "#FFCC00")
    public static let error = Color.adaptive(light: "#EA4335", dark: "#FF6B6B")

    // Backgrounds & Surfaces
    public static let background = Color.adaptive(light: "#FAFAFA", dark: "#1F1F1F")
    public static let surface = Color.adaptive(light: "#FFFFFF", dark: "#2D2D2D")
    public static let surfaceElevated = Color.adaptive(light: "#FFFFFF", dark: "#3A3A3A")
    public static let surfaceHigh = Color.adaptive(light: "#F5F5F5", dark: "#272727")
    public static let surfaceDarkBase = Color.adaptive(light: "#F5F5F5", dark: "#222222")
    public static let surfaceDarkElevated = Color.adaptive(light: "#FFFFFF", dark: "#2A2A2A")

    // Text
    public static let textPrimary = Color.adaptive(light: "#202020", dark: "#E8E8E8")
    public static let textSecondary = Color.adaptive(light: "#5F5F5F", dark: "#A0A0A0")
    public static let textTertiary = Color.adaptive(light: "#888888", dark: "#666666")

    // Chrome & Controls
    public static let divider = Color.adaptive(light: "#E0E0E0", dark: "#3A3A3A")
    public static let placeholder = Color.adaptive(light: "#B0B0B0", dark: "#5A5A5A")
    public static let badgeBackground = Color.adaptive(light: "#E8E8E8", dark: "#3A3A3A")
    public static let chip = Color.adaptive(light: "#E8E8E8", dark: "#3A3A3A")
    public static let loadingIndicator = Color.adaptive(light: "#1A73E8", dark: "#3BB3FF")
}

