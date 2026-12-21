import SwiftUI

/// 4-point base layout grid, corner radii, and elevation system (Design System §4).
public enum CrewLayout {
    public static let spacing: CGFloat = 4
    public static let insetXS: CGFloat = 4     // scale 1
    public static let insetS: CGFloat = 8      // scale 2
    public static let insetSM: CGFloat = 12    // scale 3
    public static let insetM: CGFloat = 16     // scale 4
    public static let insetML: CGFloat = 20    // scale 5
    public static let insetL: CGFloat = 24     // scale 6
    public static let insetXL: CGFloat = 32    // scale 8

    public static let cornerRadiusNone: CGFloat = 0
    public static let cornerRadiusSm: CGFloat = 4
    public static let cornerRadiusMd: CGFloat = 8
    public static let cornerRadiusLg: CGFloat = 12

    public static let minTouchTarget: CGFloat = 44
    public static let glovedMinRowHeight: CGFloat = 56
}

public enum CrewElevation: Sendable {
    case level0
    case level1
    case level2
    case level3
    case level4
    case level5

    var opacity: Double {
        switch self {
        case .level0: return 0
        case .level1: return 0.05
        case .level2: return 0.08
        case .level3: return 0.12
        case .level4: return 0.16
        case .level5: return 0.22
        }
    }

    var radius: CGFloat {
        switch self {
        case .level0: return 0
        case .level1: return 1
        case .level2: return 2
        case .level3: return 4
        case .level4: return 8
        case .level5: return 16
        }
    }

    var yOffset: CGFloat {
        switch self {
        case .level0: return 0
        case .level1: return 0.5
        case .level2: return 1
        case .level3: return 2
        case .level4: return 4
        case .level5: return 8
        }
    }
}

public struct CrewShadowModifier: ViewModifier {
    let elevation: CrewElevation

    public func body(content: Content) -> some View {
        content.shadow(
            color: Color.black.opacity(elevation.opacity),
            radius: elevation.radius,
            x: 0,
            y: elevation.yOffset
        )
    }
}

public struct CrewCardModifier: ViewModifier {
    let padding: CGFloat
    let cornerRadius: CGFloat
    let elevation: CrewElevation
    let background: Color

    public init(
        padding: CGFloat = CrewLayout.insetM,
        cornerRadius: CGFloat = CrewLayout.cornerRadiusMd,
        elevation: CrewElevation = .level2,
        background: Color = CrewColor.surfaceElevated
    ) {
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.elevation = elevation
        self.background = background
    }

    public func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .modifier(CrewShadowModifier(elevation: elevation))
    }
}

public extension View {
    func crewShadow(_ elevation: CrewElevation) -> some View {
        modifier(CrewShadowModifier(elevation: elevation))
    }

    func crewCard(
        padding: CGFloat = CrewLayout.insetM,
        cornerRadius: CGFloat = CrewLayout.cornerRadiusMd,
        elevation: CrewElevation = .level2,
        background: Color = CrewColor.surfaceElevated
    ) -> some View {
        modifier(CrewCardModifier(padding: padding, cornerRadius: cornerRadius, elevation: elevation, background: background))
    }
}
