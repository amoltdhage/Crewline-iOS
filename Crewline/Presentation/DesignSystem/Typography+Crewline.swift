import SwiftUI

/// Crewline Dynamic Type typography scale (Design System §3).
public enum CrewFont {
    public static let display1 = Font.system(.largeTitle, design: .default).weight(.semibold)
    public static let display2 = Font.system(.title, design: .default).weight(.semibold)
    public static let title1 = Font.system(.title2, design: .default).weight(.semibold)
    public static let title2 = Font.system(.title3, design: .default).weight(.semibold)
    public static let headline = Font.system(.headline, design: .default).weight(.semibold)
    public static let body = Font.system(.body, design: .default)
    public static let subhead = Font.system(.subheadline, design: .default)
    public static let callout = Font.system(.callout, design: .default)
    public static let footnote = Font.system(.footnote, design: .default)
    public static let caption1 = Font.system(.caption, design: .default)
    public static let caption2 = Font.system(.caption2, design: .default)
}

/// View modifier applying scaled custom typography with line spacing for field readability.
public struct CrewScaledTextStyle: ViewModifier {
    @ScaledMetric private var scaledSize: CGFloat
    private let weight: Font.Weight
    private let lineSpacing: CGFloat

    public init(baseSize: CGFloat, weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body, lineSpacing: CGFloat = 2) {
        self._scaledSize = ScaledMetric(wrappedValue: baseSize, relativeTo: style)
        self.weight = weight
        self.lineSpacing = lineSpacing
    }

    public func body(content: Content) -> some View {
        content
            .font(.system(size: scaledSize, weight: weight, design: .default))
            .lineSpacing(lineSpacing)
    }
}

public extension View {
    func crewTypography(_ style: CrewTextStyle) -> some View {
        modifier(style.modifier)
    }
}

public enum CrewTextStyle: Sendable {
    case display1
    case display2
    case title1
    case title2
    case headline
    case body
    case subhead
    case callout
    case footnote
    case caption1
    case caption2

    @MainActor
    var modifier: CrewScaledTextStyle {
        switch self {
        case .display1: return CrewScaledTextStyle(baseSize: 34, weight: .semibold, relativeTo: .largeTitle, lineSpacing: 4)
        case .display2: return CrewScaledTextStyle(baseSize: 28, weight: .semibold, relativeTo: .title, lineSpacing: 4)
        case .title1: return CrewScaledTextStyle(baseSize: 22, weight: .semibold, relativeTo: .title2, lineSpacing: 3)
        case .title2: return CrewScaledTextStyle(baseSize: 20, weight: .semibold, relativeTo: .title3, lineSpacing: 3)
        case .headline: return CrewScaledTextStyle(baseSize: 17, weight: .semibold, relativeTo: .headline, lineSpacing: 2)
        case .body: return CrewScaledTextStyle(baseSize: 17, weight: .regular, relativeTo: .body, lineSpacing: 2)
        case .subhead: return CrewScaledTextStyle(baseSize: 15, weight: .regular, relativeTo: .subheadline, lineSpacing: 2)
        case .callout: return CrewScaledTextStyle(baseSize: 14, weight: .regular, relativeTo: .callout, lineSpacing: 2)
        case .footnote: return CrewScaledTextStyle(baseSize: 12, weight: .regular, relativeTo: .footnote, lineSpacing: 1)
        case .caption1: return CrewScaledTextStyle(baseSize: 11, weight: .regular, relativeTo: .caption, lineSpacing: 1)
        case .caption2: return CrewScaledTextStyle(baseSize: 10, weight: .regular, relativeTo: .caption2, lineSpacing: 1)
        }
    }
}
