import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Top + Left + Right Hairline Sheet Border (`AdaptiveActionSheet.tsx`)

/// Strokes ONLY the top, top-rounded corners, and left/right edges (open flush bottom).
struct BayaanSheetTopSideBorderShape: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = min(radius, min(rect.width, rect.height) * 0.5)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + r, y: rect.minY),
            control: CGPoint(x: rect.minX, y: rect.minY)
        )
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + r),
            control: CGPoint(x: rect.maxX, y: rect.minY)
        )
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return p
    }
}

// MARK: - Non-Greedy Max-Height Capping Layout (`[SYS-R2-01]`)

/// Caps a view's height to `maxHeight` while strictly hugging its intrinsic content height.
/// Unlike `.frame(maxHeight:)` (which greedily expands `_FlexFrameLayout` to `maxHeight` before
/// `.background(...)` paints), this layout proposes `maxHeight` to its child and adopts
/// `min(childSize.height, maxHeight)` verbatim so compact sheets hug their content cleanly.
/// A container that offers less than `maxHeight` lowers the cap, so the child never overflows it.
///
/// An optional second subview is a probe: it gets the height the first would take under `maxHeight`
/// alone. Its size does not depend on the container, so a sheet can be resized to it without feedback.
internal struct BayaanMaxHeightCapLayout: Layout {
    let maxHeight: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let measured = cappedSize(
            of: child,
            width: proposal.width,
            cap: Self.cap(maxHeight: maxHeight, proposedHeight: proposal.height)
        )
        return CGSize(width: proposal.width ?? measured.width, height: measured.height)
    }

    static func cap(maxHeight: CGFloat, proposedHeight: CGFloat?) -> CGFloat {
        max(0, min(maxHeight, proposedHeight ?? .infinity))
    }

    private func cappedSize(of child: LayoutSubview, width: CGFloat?, cap: CGFloat) -> CGSize {
        let measured = child.sizeThatFits(ProposedViewSize(width: width, height: cap))
        return CGSize(width: measured.width, height: min(measured.height, cap))
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard let child = subviews.first else { return }
        child.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )

        guard subviews.count > 1 else { return }
        let natural = cappedSize(
            of: child,
            width: bounds.width,
            cap: Self.cap(maxHeight: maxHeight, proposedHeight: nil)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: natural.height)
        )
    }
}

// MARK: - Standard Titled Modal Sheet (`BayaanModalSheet`, Backward-Compatible)

/// Production modal bottom sheet container (`@ms(20)` top radius, `theme.background`, `8%` hairline edge,
/// `@ms(40) x 2.5pt` handle, `1px alpha(0.06)` header bottom divider).
public struct BayaanModalSheet<Content: View>: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let title: String
    public let subtitle: String?
    public let showDragIndicator: Bool
    public let content: () -> Content

    public init(
        title: String,
        subtitle: String? = nil,
        showDragIndicator: Bool = true,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.showDragIndicator = showDragIndicator
        self.content = content
    }

    public var body: some View {
        let topRadius = BayaanScale.ms(20)
        VStack(spacing: 0) {
            if showDragIndicator {
                Capsule()
                    .fill(theme.text.opacity(0.30))
                    .frame(
                        width: BayaanScale.ms(40),
                        height: BayaanLayoutMetrics.sheetHandleHeight
                    )
                    .padding(.top, BayaanScale.ms(8) + 6)
                    .padding(.bottom, 6)
            }

            VStack(spacing: BayaanScale.ms(4)) {
                Text(title)
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, BayaanScale.ms(14))
            .padding(.horizontal, BayaanScale.ms(20))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(theme.text.opacity(0.06))
                    .frame(height: 1)
            }

            content()
        }
        .frame(maxWidth: .infinity)
        .background(theme.background)
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: topRadius,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: topRadius,
                style: .continuous
            )
        )
        .overlay(
            BayaanSheetTopSideBorderShape(radius: topRadius)
                .stroke(theme.text.opacity(0.08), lineWidth: 0.5)
        )
        .presentationDragIndicator(.hidden)
        #if os(iOS)
        .presentationBackground(theme.background)
        .presentationCornerRadius(topRadius)
        #endif
    }
}
