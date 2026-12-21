import SwiftUI

// MARK: - Brand Logo Mark (Horizontal line + 3 teardrop nodes, 2pt stroke)

public struct CrewlineLogoMark: View {
    var width: CGFloat = 64
    var color: Color = CrewColor.primary

    public init(width: CGFloat = 64, color: Color = CrewColor.primary) {
        self.width = max(24, width)
        self.color = color
    }

    public var body: some View {
        Canvas { context, size in
            let lineY = size.height * 0.68
            var linePath = Path()
            linePath.move(to: CGPoint(x: 4, y: lineY))
            linePath.addLine(to: CGPoint(x: size.width - 4, y: lineY))
            context.stroke(linePath, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round))

            let xs: [CGFloat] = [size.width * 0.22, size.width * 0.50, size.width * 0.78]
            let radius = max(4, size.width * 0.085)
            for cx in xs {
                var drop = Path()
                let tipY = lineY - radius * 0.55
                let topY = tipY - radius * 2.1
                drop.move(to: CGPoint(x: cx, y: tipY))
                drop.addCurve(
                    to: CGPoint(x: cx, y: topY),
                    control1: CGPoint(x: cx - radius * 1.25, y: tipY - radius * 0.8),
                    control2: CGPoint(x: cx - radius * 0.9, y: topY)
                )
                drop.addCurve(
                    to: CGPoint(x: cx, y: tipY),
                    control1: CGPoint(x: cx + radius * 0.9, y: topY),
                    control2: CGPoint(x: cx + radius * 1.25, y: tipY - radius * 0.8)
                )
                context.stroke(drop, with: .color(color), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
            }
        }
        .frame(width: width, height: width * 0.48)
        .accessibilityLabel("Crewline logo")
    }
}

// MARK: - Button Styles (Design System §5.1)

public enum CrewButtonVariant {
    case primary
    case secondary
    case danger
    case success
    case text
    case small
    case outline
}

public struct CrewButtonStyle: ButtonStyle {
    let variant: CrewButtonVariant
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    public init(_ variant: CrewButtonVariant = .primary) {
        self.variant = variant
    }

    public func makeBody(configuration: Configuration) -> some View {
        let scale: CGFloat = (configuration.isPressed && !reduceMotion) ? 0.96 : 1.0
        styledLabel(configuration.label)
            .opacity(isEnabled ? 1.0 : 0.45)
            .scaleEffect(scale)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: configuration.isPressed)
    }

    @ViewBuilder
    private func styledLabel(_ label: Configuration.Label) -> some View {
        switch variant {
        case .primary:
            label
                .crewTypography(.headline)
                .frame(maxWidth: .infinity, minHeight: 48)
                .padding(.horizontal, CrewLayout.insetML)
                .foregroundStyle(Color.white)
                .background(CrewColor.primary)
                .clipShape(RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusMd, style: .continuous))
                .crewShadow(.level2)
        case .secondary:
            label
                .crewTypography(.body)
                .frame(minHeight: CrewLayout.minTouchTarget)
                .padding(.horizontal, CrewLayout.insetL)
                .foregroundStyle(CrewColor.textPrimary)
                .background(Color.clear)
        case .danger:
            label
                .crewTypography(.headline)
                .frame(maxWidth: .infinity, minHeight: 48)
                .padding(.horizontal, CrewLayout.insetML)
                .foregroundStyle(Color.white)
                .background(CrewColor.error)
                .clipShape(RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusMd, style: .continuous))
                .crewShadow(.level2)
        case .success:
            label
                .crewTypography(.headline)
                .frame(maxWidth: .infinity, minHeight: 48)
                .padding(.horizontal, CrewLayout.insetML)
                .foregroundStyle(Color.white)
                .background(CrewColor.success)
                .clipShape(RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusMd, style: .continuous))
                .crewShadow(.level2)
        case .text:
            label
                .crewTypography(.subhead)
                .frame(minHeight: 32)
                .padding(.vertical, CrewLayout.insetS)
                .foregroundStyle(CrewColor.primary)
        case .small:
            label
                .crewTypography(.footnote)
                .fontWeight(.semibold)
                .frame(minHeight: 32)
                .padding(.horizontal, CrewLayout.insetM)
                .padding(.vertical, CrewLayout.insetS)
                .foregroundStyle(CrewColor.textPrimary)
                .background(CrewColor.chip)
                .clipShape(RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusSm, style: .continuous))
        case .outline:
            label
                .crewTypography(.body)
                .frame(maxWidth: .infinity, minHeight: CrewLayout.minTouchTarget)
                .padding(.horizontal, CrewLayout.insetM)
                .foregroundStyle(CrewColor.textPrimary)
                .overlay(
                    RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusMd, style: .continuous)
                        .stroke(CrewColor.textPrimary.opacity(0.6), lineWidth: 1)
                )
        }
    }
}

// MARK: - CrewCard View Container

public struct CrewCard<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        content.crewCard()
    }
}

// MARK: - CrewTextField

public struct CrewTextField: View {
    let title: String
    let placeholder: String
    @Binding var text: String
    var isMultiline: Bool = false
    var isError: Bool = false
    var isDisabled: Bool = false
    var isSecure: Bool = false
    @FocusState private var isFocused: Bool

    public init(
        title: String,
        placeholder: String = "",
        text: Binding<String>,
        isMultiline: Bool = false,
        isError: Bool = false,
        isDisabled: Bool = false,
        isSecure: Bool = false
    ) {
        self.title = title
        self.placeholder = placeholder
        self._text = text
        self.isMultiline = isMultiline
        self.isError = isError
        self.isDisabled = isDisabled
        self.isSecure = isSecure
    }

    private var borderColor: Color {
        if isError { return CrewColor.error }
        if isDisabled { return CrewColor.divider }
        if isFocused { return CrewColor.primary }
        return CrewColor.textSecondary
    }

    private var borderWidth: CGFloat {
        (isFocused || isError) ? 2 : 1
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CrewLayout.insetXS) {
            if !title.isEmpty {
                Text(title)
                    .crewTypography(.caption1)
                    .foregroundStyle(isError ? CrewColor.error : CrewColor.textSecondary)
            }
            Group {
                if isSecure {
                    SecureField(placeholder, text: $text)
                        .focused($isFocused)
                        .frame(minHeight: CrewLayout.minTouchTarget)
                } else if isMultiline {
                    ZStack(alignment: .topLeading) {
                        if text.isEmpty {
                            Text(placeholder)
                                .crewTypography(.body)
                                .foregroundStyle(CrewColor.placeholder)
                                .padding(.top, 8)
                                .padding(.leading, 4)
                        }
                        TextEditor(text: $text)
                            .focused($isFocused)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 96)
                    }
                } else {
                    TextField(placeholder, text: $text)
                        .focused($isFocused)
                        .frame(minHeight: CrewLayout.minTouchTarget)
                }
            }
            .crewTypography(.body)
            .foregroundStyle(isDisabled ? CrewColor.textTertiary : CrewColor.textPrimary)
            .padding(.horizontal, CrewLayout.insetSM)
            .background(CrewColor.surface)
            .clipShape(RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusMd, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusMd, style: .continuous)
                    .stroke(borderColor, lineWidth: borderWidth)
            )
            .disabled(isDisabled)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - CrewBadge

public enum CrewBadgeStyle {
    case primary, secondary, accent, warning, success, neutral

    var background: Color {
        switch self {
        case .primary: return CrewColor.primary.opacity(0.14)
        case .secondary: return CrewColor.secondary.opacity(0.16)
        case .accent: return CrewColor.accent.opacity(0.15)
        case .warning: return CrewColor.warning.opacity(0.20)
        case .success: return CrewColor.success.opacity(0.16)
        case .neutral: return CrewColor.badgeBackground
        }
    }

    var foreground: Color {
        switch self {
        case .primary: return CrewColor.primaryVariant
        case .secondary: return CrewColor.secondaryVariant
        case .accent: return CrewColor.accentVariant
        case .warning: return CrewColor.textPrimary
        case .success: return CrewColor.secondaryVariant
        case .neutral: return CrewColor.textPrimary
        }
    }
}

public struct CrewBadge: View {
    let text: String
    let style: CrewBadgeStyle
    var icon: String?

    public init(_ text: String, style: CrewBadgeStyle = .neutral, icon: String? = nil) {
        self.text = text
        self.style = style
        self.icon = icon
    }

    public var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.caption2.weight(.semibold))
            }
            Text(text)
                .crewTypography(.caption1)
                .fontWeight(.semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, CrewLayout.insetS)
        .padding(.vertical, CrewLayout.insetXS)
        .foregroundStyle(style.foreground)
        .background(style.background)
        .clipShape(RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusSm, style: .continuous))
        .accessibilityLabel(text)
    }
}

// MARK: - CrewChip

public struct CrewChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    public init(_ title: String, isSelected: Bool, action: @escaping () -> Void) {
        self.title = title
        self.isSelected = isSelected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Text(title)
                .crewTypography(.footnote)
                .fontWeight(isSelected ? .semibold : .regular)
                .padding(.horizontal, CrewLayout.insetSM)
                .padding(.vertical, CrewLayout.insetS)
                .frame(minHeight: 34)
                .foregroundStyle(isSelected ? Color.white : CrewColor.textPrimary)
                .background(isSelected ? CrewColor.primary : CrewColor.chip)
                .clipShape(RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusSm, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - CrewSkeleton

public struct CrewSkeleton: View {
    var height: CGFloat = 72
    @State private var phase: CGFloat = -0.6
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(height: CGFloat = 72) {
        self.height = height
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusMd, style: .continuous)
            .fill(CrewColor.badgeBackground)
            .frame(height: height)
            .overlay(
                GeometryReader { proxy in
                    LinearGradient(
                        colors: [.clear, Color.white.opacity(0.35), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: proxy.size.width * 0.6)
                    .offset(x: phase * proxy.size.width)
                }
                .clipped()
            )
            .onAppear {
                let duration = reduceMotion ? 2.4 : 1.2
                withAnimation(.linear(duration: duration).repeatForever(autoreverses: false)) {
                    phase = 1.4
                }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - CrewLoadingIndicator

public struct CrewLoadingIndicator: View {
    var label: String = "Loading…"

    public init(label: String = "Loading…") {
        self.label = label
    }

    public var body: some View {
        HStack(spacing: CrewLayout.insetS) {
            ProgressView()
                .tint(CrewColor.loadingIndicator)
            Text(label)
                .crewTypography(.subhead)
                .foregroundStyle(CrewColor.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - CrewEmptyState

public struct CrewEmptyState: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    public init(
        icon: String = "checklist",
        title: String,
        message: String,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.icon = icon
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        VStack(spacing: CrewLayout.insetM) {
            Image(systemName: icon)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(CrewColor.primary)
                .accessibilityHidden(true)

            VStack(spacing: CrewLayout.insetXS) {
                Text(title)
                    .crewTypography(.title2)
                    .foregroundStyle(CrewColor.textPrimary)
                    .multilineTextAlignment(.center)
                Text(message)
                    .crewTypography(.subhead)
                    .foregroundStyle(CrewColor.textSecondary)
                    .multilineTextAlignment(.center)
            }

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(CrewButtonStyle(.primary))
                    .frame(maxWidth: 240)
            }
        }
        .padding(CrewLayout.insetL)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - CrewErrorBanner

public struct CrewErrorBanner: View {
    let title: String
    let message: String
    var icon: String = "exclamationmark.triangle.fill"
    var isWarningOnly: Bool = false
    var retryTitle: String?
    var onRetry: (() -> Void)?

    public init(
        title: String,
        message: String,
        icon: String = "exclamationmark.triangle.fill",
        isWarningOnly: Bool = false,
        retryTitle: String? = nil,
        onRetry: (() -> Void)? = nil
    ) {
        self.title = title
        self.message = message
        self.icon = icon
        self.isWarningOnly = isWarningOnly
        self.retryTitle = retryTitle
        self.onRetry = onRetry
    }

    public var body: some View {
        let tint = isWarningOnly ? CrewColor.warning : CrewColor.error
        HStack(alignment: .top, spacing: CrewLayout.insetSM) {
            Image(systemName: icon)
                .foregroundStyle(tint)
                .font(.title3)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .crewTypography(.headline)
                    .foregroundStyle(CrewColor.textPrimary)
                Text(message)
                    .crewTypography(.footnote)
                    .foregroundStyle(CrewColor.textSecondary)
            }

            Spacer(minLength: CrewLayout.insetS)

            if let retryTitle, let onRetry {
                Button(retryTitle, action: onRetry)
                    .buttonStyle(CrewButtonStyle(.small))
            }
        }
        .padding(CrewLayout.insetSM)
        .background(tint.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusMd, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusMd, style: .continuous)
                .stroke(tint.opacity(0.35), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }
}

// MARK: - CrewProgressPill (Sync Status Indicator)

public struct CrewProgressPill: View {
    let text: String
    let isSyncing: Bool
    let isOffline: Bool
    let pendingCount: Int
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(text: String, isSyncing: Bool, isOffline: Bool, pendingCount: Int) {
        self.text = text
        self.isSyncing = isSyncing
        self.isOffline = isOffline
        self.pendingCount = pendingCount
    }

    private var pillColor: Color {
        if isOffline { return CrewColor.warning }
        if isSyncing { return CrewColor.primary }
        if pendingCount > 0 { return CrewColor.primaryVariant }
        return CrewColor.success
    }

    public var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(pillColor)
                .frame(width: 8, height: 8)
                .opacity((isSyncing && !reduceMotion && pulse) ? 0.35 : 0.95)
            Text(text)
                .crewTypography(.caption1)
                .fontWeight(.semibold)
                .foregroundStyle(CrewColor.textPrimary)
        }
        .padding(.horizontal, CrewLayout.insetSM)
        .padding(.vertical, 6)
        .background(CrewColor.surfaceElevated)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(CrewColor.divider, lineWidth: 1))
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .accessibilityLabel("Sync status: \(text)")
    }
}
