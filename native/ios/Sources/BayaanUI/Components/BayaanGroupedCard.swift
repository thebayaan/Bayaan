import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Sentence-case section header above a 24pt grouped card (`UI_DESIGN_SPEC.md` §3.4).
public struct BayaanGroupedSectionHeader: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let title: String

    public init(_ title: String) {
        self.title = title
    }

    public var body: some View {
        Text(title)
            .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
            .foregroundStyle(theme.text.opacity(0.55))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, BayaanLayoutMetrics.groupedHorizontalMargin * 2)
            .padding(.bottom, BayaanLayoutMetrics.groupedHeaderGap)
    }
}

/// Hairline separator inset past leading icon (`53pt`) or leading artwork (`76pt`) (`UI_DESIGN_SPEC.md` §3.4).
public struct BayaanHairlineDivider: View {
    @Environment(\.bayaanTheme) private var theme

    public let leadingInset: CGFloat
    public let trailingInset: CGFloat

    public init(
        leadingInset: CGFloat = 53,
        trailingInset: CGFloat = BayaanLayoutMetrics.groupedRowHorizontalPadding
    ) {
        self.leadingInset = leadingInset
        self.trailingInset = trailingInset
    }

    public var body: some View {
        Rectangle()
            .fill(theme.groupedSeparatorColor)
            .frame(height: 0.5)
            .padding(.leading, leadingInset)
            .padding(.trailing, trailingInset)
    }
}

/// Production 24pt continuous grouped card container (`#ffffff` light / `rgba(255,255,255,0.07)` dark).
public struct BayaanGroupedCard<Content: View>: View {
    @Environment(\.bayaanTheme) private var theme

    public let horizontalMargin: CGFloat
    public let content: () -> Content

    public init(
        horizontalMargin: CGFloat = BayaanLayoutMetrics.groupedHorizontalMargin,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.horizontalMargin = horizontalMargin
        self.content = content
    }

    public var body: some View {
        VStack(spacing: 0) {
            content()
        }
        .background(
            theme.groupedCardColor,
            in: RoundedRectangle(cornerRadius: BayaanLayoutMetrics.groupedCardRadius, style: .continuous)
        )
        .clipShape(RoundedRectangle(cornerRadius: BayaanLayoutMetrics.groupedCardRadius, style: .continuous))
        .padding(.horizontal, horizontalMargin)
    }
}

/// Standard 56pt grouped row with 21pt leading icon, 16pt gap, and optional 18pt trailing chevron.
public struct BayaanGroupedRow<Trailing: View>: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.layoutDirection) private var layoutDirection

    public let icon: BayaanIcon?
    public let iconColor: Color?
    public let title: String
    public let subtitle: String?
    public let titleColor: Color?
    public let showChevron: Bool
    public let showDivider: Bool
    public let action: (() -> Void)?
    public let trailing: () -> Trailing

    public init(
        icon: BayaanIcon? = nil,
        iconColor: Color? = nil,
        title: String,
        subtitle: String? = nil,
        titleColor: Color? = nil,
        showChevron: Bool = true,
        showDivider: Bool = false,
        action: (() -> Void)? = nil,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.icon = icon
        self.iconColor = iconColor
        self.title = title
        self.subtitle = subtitle
        self.titleColor = titleColor
        self.showChevron = showChevron
        self.showDivider = showDivider
        self.action = action
        self.trailing = trailing
    }

    public var body: some View {
        VStack(spacing: 0) {
            Group {
                if let action {
                    Button(action: action) {
                        rowContent
                    }
                    .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.985))
                } else {
                    rowContent
                }
            }
            if showDivider {
                BayaanHairlineDivider(leadingInset: icon == nil ? 16 : 53)
            }
        }
    }

    private var rowContent: some View {
        HStack(spacing: BayaanLayoutMetrics.groupedRowGap) {
            if let icon {
                BayaanIconView(
                    icon,
                    size: BayaanLayoutMetrics.groupedIconSize,
                    color: iconColor ?? theme.text
                )
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(BayaanFont.ui(size: 15, weight: .semibold, language: language))
                    .foregroundStyle(titleColor ?? theme.text)
                    .lineLimit(1)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(BayaanFont.ui(size: 13, weight: .regular, language: language))
                        .foregroundStyle(theme.panelSecondaryText)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 8)

            trailing()

            if showChevron {
                BayaanIconView(
                    layoutDirection == .rightToLeft ? .chevronLeft : .chevronRight,
                    size: BayaanLayoutMetrics.groupedChevronSize,
                    color: theme.text.opacity(0.35)
                )
            }
        }
        .frame(minHeight: BayaanLayoutMetrics.groupedRowMinHeight)
        .padding(.horizontal, BayaanLayoutMetrics.groupedRowHorizontalPadding)
        .padding(.vertical, BayaanLayoutMetrics.groupedRowVerticalPadding)
        .contentShape(Rectangle())
    }
}

/// Artwork panel row matching `CollectionPanel` (`48pt` art / `8pt` concentric radius / `12pt` gap / `8pt` vertical padding).
public struct BayaanPanelArtRow<Artwork: View, Trailing: View>: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.layoutDirection) private var layoutDirection

    public let isFirst: Bool
    public let isLast: Bool
    public let artWidth: CGFloat
    public let showChevron: Bool
    public let action: (() -> Void)?
    public let artwork: () -> Artwork
    public let content: () -> AnyView
    public let trailing: () -> Trailing

    public init<BodyContent: View>(
        isFirst: Bool = true,
        isLast: Bool = true,
        artWidth: CGFloat = BayaanLayoutMetrics.panelArtSize,
        showChevron: Bool = true,
        action: (() -> Void)? = nil,
        @ViewBuilder artwork: @escaping () -> Artwork,
        @ViewBuilder content: @escaping () -> BodyContent,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.isFirst = isFirst
        self.isLast = isLast
        self.artWidth = artWidth
        self.showChevron = showChevron
        self.action = action
        self.artwork = artwork
        self.content = { AnyView(content()) }
        self.trailing = trailing
    }

    public var body: some View {
        VStack(spacing: 0) {
            Group {
                if let action {
                    Button(action: action) {
                        rowBody
                    }
                    .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.98))
                } else {
                    rowBody
                }
            }
            if !isLast {
                BayaanHairlineDivider(
                    leadingInset: BayaanLayoutMetrics.groupedRowHorizontalPadding + artWidth + BayaanLayoutMetrics.panelArtGap
                )
            }
        }
    }

    private var rowBody: some View {
        HStack(spacing: BayaanLayoutMetrics.panelArtGap) {
            artwork()
            content()
            Spacer(minLength: 6)
            trailing()
            if showChevron {
                BayaanIconView(
                    layoutDirection == .rightToLeft ? .chevronLeft : .chevronRight,
                    size: 13,
                    color: theme.panelSecondaryText
                )
            }
        }
        .padding(.horizontal, BayaanLayoutMetrics.groupedRowHorizontalPadding)
        .padding(.top, BayaanLayoutMetrics.panelRowVerticalPadding + (isFirst ? 8 : 0))
        .padding(.bottom, BayaanLayoutMetrics.panelRowVerticalPadding + (isLast ? 8 : 0))
        .contentShape(Rectangle())
    }
}

private struct BayaanLanguageEnvironmentKey: EnvironmentKey {
    static let defaultValue: LanguageCode = .en
}

public extension EnvironmentValues {
    var bayaanLanguage: LanguageCode {
        get { self[BayaanLanguageEnvironmentKey.self] }
        set { self[BayaanLanguageEnvironmentKey.self] = newValue }
    }
}

// MARK: - Sheet Grouped Card (`MushafSettingsContent.tsx:1875-1925` & `VerseActionsSheet.tsx:1607-1619`)

/// Sheet grouped card matching `origin/develop`:
/// `background: Color(text).alpha(0.04)` (both light & dark), `1pt border Color(text).alpha(0.06)`,
/// continuous corner radius `@ms(14)` (settings) or `@ms(12)` (verse actions).
public struct BayaanSheetGroupedCard<Content: View>: View {
    public let textColor: Color
    public let cornerRadius: CGFloat
    public let content: Content

    @MainActor
    public init(
        textColor: Color,
        cornerRadius: CGFloat? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.textColor = textColor
        self.cornerRadius = cornerRadius ?? BayaanScale.ms(14)
        self.content = content()
    }

    public var body: some View {
        VStack(spacing: 0) {
            content
        }
        .padding(1)
        .background(
            textColor.opacity(0.04),
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(textColor.opacity(0.06), lineWidth: 1)
        )
    }
}

/// Inner divider for `BayaanSheetGroupedCard` (`Color(text).alpha(0.06)`).
/// Pass `hairline: true` to match React Native `StyleSheet.hairlineWidth` (`1 / displayScale` = `1px @3x`)
/// used in `MushafSettingsContent.tsx:1923`; defaults to `1pt` matching `VerseActionsSheet.tsx:1615`.
public struct BayaanSheetCardDivider: View {
    @Environment(\.displayScale) private var displayScale
    public let textColor: Color
    public let horizontalInset: CGFloat
    public let hairline: Bool

    @MainActor
    public init(textColor: Color, horizontalInset: CGFloat? = nil, hairline: Bool = false) {
        self.textColor = textColor
        self.horizontalInset = horizontalInset ?? BayaanScale.ms(14)
        self.hairline = hairline
    }

    public var body: some View {
        Rectangle()
            .fill(textColor.opacity(0.06))
            .frame(height: hairline ? (1.0 / max(displayScale, 1.0)) : 1)
            .padding(.horizontal, horizontalInset)
    }
}

// MARK: - Pooled Main-Thread Haptics (Zero Per-Tap XPC Allocation Stall)

#if os(iOS)
@MainActor
public enum BayaanHaptics {
    private static let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private static let mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    private static let notificationGenerator = UINotificationFeedbackGenerator()

    public static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        switch style {
        case .light, .soft:
            lightGenerator.impactOccurred()
        default:
            mediumGenerator.impactOccurred()
        }
    }

    public static func success() {
        notificationGenerator.notificationOccurred(.success)
    }
}
#endif
