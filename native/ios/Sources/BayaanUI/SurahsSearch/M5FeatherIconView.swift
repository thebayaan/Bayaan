import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Gradient Text Palette (`utils/gradientColors.ts` `GRADIENT_COLORS`)

public enum M5GradientPalette {
    public static let colorsHex: [String] = [
        "#7C3AED", "#2563EB", "#059669", "#DC2626", "#EA580C",
        "#0891B2", "#BE185D", "#4F46E5", "#B45309", "#047857",
    ]

    /// The same two colours as the bars of `PlayerNowPlayingIndicator` for that surah.
    public static func pair(for seed: Int) -> [Color] {
        let idx1 = abs(seed) % colorsHex.count
        let idx2 = abs(seed + 3) % colorsHex.count
        return [Color(bayaanHex: colorsHex[idx1]), Color(bayaanHex: colorsHex[idx2])]
    }
}

/// Renders text with a deterministic diagonal gradient matching `GradientText` on playing tracks.
public struct M5GradientText: View {
    public let text: String
    public let font: Font
    public let seed: Int
    public let lineLimit: Int

    public init(_ text: String, font: Font, seed: Int, lineLimit: Int = 1) {
        self.text = text
        self.font = font
        self.seed = seed
        self.lineLimit = lineLimit
    }

    public var body: some View {
        Text(text)
            .font(font)
            .lineLimit(lineLimit)
            .foregroundStyle(
                LinearGradient(
                    colors: M5GradientPalette.pair(for: seed),
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
    }
}

// MARK: - Crisp Circular Progress Ring (`CircularProgress.tsx` 1:1)

public struct M5CircularProgressRing: View {
    public let progress: Double
    public let size: CGFloat
    public let strokeWidth: CGFloat
    public let color: Color

    public init(
        progress: Double,
        size: CGFloat = 14,
        strokeWidth: CGFloat = 1.8,
        color: Color
    ) {
        self.progress = min(1.0, max(0.0, progress))
        self.size = size
        self.strokeWidth = strokeWidth
        self.color = color
    }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.22), lineWidth: strokeWidth)
            Circle()
                .trim(from: 0, to: max(0.06, progress))
                .stroke(
                    color,
                    style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Follow Along Badge (`FollowAlongBadge.tsx` 1:1)

public struct M5FollowAlongBadge: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public var compact: Bool

    public init(compact: Bool = false) {
        self.compact = compact
    }

    public var body: some View {
        HStack(spacing: BayaanScale.ms(3)) {
            BayaanIconView(
                .locate,
                size: BayaanScale.ms(compact ? 9 : 10),
                color: theme.textSecondary
            )
            Text(BayaanLocalizedText.t(
                nil,
                "collection:followAlongBadge",
                language: language,
                en: "Follow Along",
                ar: "المتابعة مع التلاوة"
            ))
                .font(BayaanFont.ui(
                    size: compact ? BayaanScale.ms(8) : BayaanScale.ms(8.5),
                    weight: .medium,
                    language: language
                ))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, BayaanScale.ms(compact ? 5 : 6))
        .padding(.vertical, BayaanScale.ms(2))
        .background(
            theme.text.opacity(0.06),
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(6), style: .continuous)
        )
    }
}

// MARK: - Exact Feather Vector Icons (`viewBox="0 0 24 24"`, `strokeWidth: 2`, round cap/join)

public enum M5FeatherGlyph: String, Sendable {
    case search
    case arrowUp
    case arrowDown
    case calendar
    case list
    case grid
    case moreHorizontal
    case sliders
    case bookOpen
    case music
    case clock
    case plus
    case x
    case chevronRight
    case heart
    case trash
    case share
    case mic

    var flipsForRTL: Bool {
        switch self {
        case .chevronRight, .list:
            return true
        case .search, .arrowUp, .arrowDown, .calendar, .grid, .moreHorizontal,
             .sliders, .bookOpen, .music, .clock, .plus, .x, .heart, .trash, .share, .mic:
            return false
        }
    }
}

public struct M5FeatherIconView: View {
    public let glyph: M5FeatherGlyph
    public let size: CGFloat
    public let color: Color
    public var lineWidth: CGFloat
    public var filled: Bool

    public init(
        _ glyph: M5FeatherGlyph,
        size: CGFloat = 18,
        color: Color,
        lineWidth: CGFloat = 2.0,
        filled: Bool = false
    ) {
        self.glyph = glyph
        self.size = size
        self.color = color
        self.lineWidth = lineWidth
        self.filled = filled
    }

    public var body: some View {
        Canvas { ctx, sz in
            let s = min(sz.width, sz.height) / 24.0
            let stroke = StrokeStyle(lineWidth: lineWidth * s, lineCap: .round, lineJoin: .round)

            switch glyph {
            case .search:
                ctx.stroke(Path(ellipseIn: CGRect(x: 3 * s, y: 3 * s, width: 16 * s, height: 16 * s)), with: .color(color), style: stroke)
                var handle = Path()
                handle.move(to: CGPoint(x: 21 * s, y: 21 * s))
                handle.addLine(to: CGPoint(x: 16.65 * s, y: 16.65 * s))
                ctx.stroke(handle, with: .color(color), style: stroke)

            case .arrowUp:
                var p = Path()
                p.move(to: CGPoint(x: 12 * s, y: 19 * s))
                p.addLine(to: CGPoint(x: 12 * s, y: 5 * s))
                p.move(to: CGPoint(x: 5 * s, y: 12 * s))
                p.addLine(to: CGPoint(x: 12 * s, y: 5 * s))
                p.addLine(to: CGPoint(x: 19 * s, y: 12 * s))
                ctx.stroke(p, with: .color(color), style: stroke)

            case .arrowDown:
                var p = Path()
                p.move(to: CGPoint(x: 12 * s, y: 5 * s))
                p.addLine(to: CGPoint(x: 12 * s, y: 19 * s))
                p.move(to: CGPoint(x: 19 * s, y: 12 * s))
                p.addLine(to: CGPoint(x: 12 * s, y: 19 * s))
                p.addLine(to: CGPoint(x: 5 * s, y: 12 * s))
                ctx.stroke(p, with: .color(color), style: stroke)

            case .calendar:
                ctx.stroke(
                    Path(roundedRect: CGRect(x: 3 * s, y: 4 * s, width: 18 * s, height: 18 * s), cornerRadius: 2 * s),
                    with: .color(color),
                    style: stroke
                )
                var p = Path()
                p.move(to: CGPoint(x: 16 * s, y: 2 * s))
                p.addLine(to: CGPoint(x: 16 * s, y: 6 * s))
                p.move(to: CGPoint(x: 8 * s, y: 2 * s))
                p.addLine(to: CGPoint(x: 8 * s, y: 6 * s))
                p.move(to: CGPoint(x: 3 * s, y: 10 * s))
                p.addLine(to: CGPoint(x: 21 * s, y: 10 * s))
                ctx.stroke(p, with: .color(color), style: stroke)

            case .list:
                var p = Path()
                for y in [6.0, 12.0, 18.0] {
                    p.move(to: CGPoint(x: 8 * s, y: y * s))
                    p.addLine(to: CGPoint(x: 21 * s, y: y * s))
                    p.move(to: CGPoint(x: 3 * s, y: y * s))
                    p.addLine(to: CGPoint(x: 3.01 * s, y: y * s))
                }
                ctx.stroke(p, with: .color(color), style: stroke)

            case .grid:
                for (x, y) in [(3.0, 3.0), (14.0, 3.0), (14.0, 14.0), (3.0, 14.0)] {
                    ctx.stroke(
                        Path(roundedRect: CGRect(x: x * s, y: y * s, width: 7 * s, height: 7 * s), cornerRadius: 1 * s),
                        with: .color(color),
                        style: stroke
                    )
                }

            case .moreHorizontal:
                for cx in [5.0, 12.0, 19.0] {
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: (cx - 1.5) * s, y: 10.5 * s, width: 3 * s, height: 3 * s)),
                        with: .color(color)
                    )
                }

            case .sliders:
                var p = Path()
                p.move(to: CGPoint(x: 4 * s, y: 21 * s)); p.addLine(to: CGPoint(x: 4 * s, y: 14 * s))
                p.move(to: CGPoint(x: 4 * s, y: 10 * s)); p.addLine(to: CGPoint(x: 4 * s, y: 3 * s))
                p.move(to: CGPoint(x: 12 * s, y: 21 * s)); p.addLine(to: CGPoint(x: 12 * s, y: 12 * s))
                p.move(to: CGPoint(x: 12 * s, y: 8 * s)); p.addLine(to: CGPoint(x: 12 * s, y: 3 * s))
                p.move(to: CGPoint(x: 20 * s, y: 21 * s)); p.addLine(to: CGPoint(x: 20 * s, y: 16 * s))
                p.move(to: CGPoint(x: 20 * s, y: 12 * s)); p.addLine(to: CGPoint(x: 20 * s, y: 3 * s))
                p.move(to: CGPoint(x: 1 * s, y: 14 * s)); p.addLine(to: CGPoint(x: 7 * s, y: 14 * s))
                p.move(to: CGPoint(x: 9 * s, y: 8 * s)); p.addLine(to: CGPoint(x: 15 * s, y: 8 * s))
                p.move(to: CGPoint(x: 17 * s, y: 16 * s)); p.addLine(to: CGPoint(x: 23 * s, y: 16 * s))
                ctx.stroke(p, with: .color(color), style: stroke)

            case .bookOpen:
                var p = Path()
                p.move(to: CGPoint(x: 2 * s, y: 3 * s))
                p.addLine(to: CGPoint(x: 8 * s, y: 3 * s))
                p.addQuadCurve(to: CGPoint(x: 12 * s, y: 7 * s), control: CGPoint(x: 12 * s, y: 3 * s))
                p.addLine(to: CGPoint(x: 12 * s, y: 21 * s))
                p.addQuadCurve(to: CGPoint(x: 9 * s, y: 18 * s), control: CGPoint(x: 12 * s, y: 18 * s))
                p.addLine(to: CGPoint(x: 2 * s, y: 18 * s))
                p.closeSubpath()

                p.move(to: CGPoint(x: 22 * s, y: 3 * s))
                p.addLine(to: CGPoint(x: 16 * s, y: 3 * s))
                p.addQuadCurve(to: CGPoint(x: 12 * s, y: 7 * s), control: CGPoint(x: 12 * s, y: 3 * s))
                p.addLine(to: CGPoint(x: 12 * s, y: 21 * s))
                p.addQuadCurve(to: CGPoint(x: 15 * s, y: 18 * s), control: CGPoint(x: 12 * s, y: 18 * s))
                p.addLine(to: CGPoint(x: 22 * s, y: 18 * s))
                p.closeSubpath()
                ctx.stroke(p, with: .color(color), style: stroke)

            case .music:
                var p = Path()
                p.move(to: CGPoint(x: 9 * s, y: 18 * s))
                p.addLine(to: CGPoint(x: 9 * s, y: 5 * s))
                p.addLine(to: CGPoint(x: 21 * s, y: 3 * s))
                p.addLine(to: CGPoint(x: 21 * s, y: 16 * s))
                ctx.stroke(p, with: .color(color), style: stroke)
                ctx.stroke(Path(ellipseIn: CGRect(x: 3 * s, y: 15 * s, width: 6 * s, height: 6 * s)), with: .color(color), style: stroke)
                ctx.stroke(Path(ellipseIn: CGRect(x: 15 * s, y: 13 * s, width: 6 * s, height: 6 * s)), with: .color(color), style: stroke)

            case .clock:
                ctx.stroke(Path(ellipseIn: CGRect(x: 2 * s, y: 2 * s, width: 20 * s, height: 20 * s)), with: .color(color), style: stroke)
                var hands = Path()
                hands.move(to: CGPoint(x: 12 * s, y: 6 * s))
                hands.addLine(to: CGPoint(x: 12 * s, y: 12 * s))
                hands.addLine(to: CGPoint(x: 16 * s, y: 14 * s))
                ctx.stroke(hands, with: .color(color), style: stroke)

            case .plus:
                var p = Path()
                p.move(to: CGPoint(x: 12 * s, y: 5 * s)); p.addLine(to: CGPoint(x: 12 * s, y: 19 * s))
                p.move(to: CGPoint(x: 5 * s, y: 12 * s)); p.addLine(to: CGPoint(x: 19 * s, y: 12 * s))
                ctx.stroke(p, with: .color(color), style: stroke)

            case .x:
                var p = Path()
                p.move(to: CGPoint(x: 18 * s, y: 6 * s)); p.addLine(to: CGPoint(x: 6 * s, y: 18 * s))
                p.move(to: CGPoint(x: 6 * s, y: 6 * s)); p.addLine(to: CGPoint(x: 18 * s, y: 18 * s))
                ctx.stroke(p, with: .color(color), style: stroke)

            case .chevronRight:
                var p = Path()
                p.move(to: CGPoint(x: 9 * s, y: 18 * s))
                p.addLine(to: CGPoint(x: 15 * s, y: 12 * s))
                p.addLine(to: CGPoint(x: 9 * s, y: 6 * s))
                ctx.stroke(p, with: .color(color), style: stroke)

            case .heart:
                var p = Path()
                p.move(to: CGPoint(x: 12 * s, y: 21.35 * s))
                p.addCurve(
                    to: CGPoint(x: 2 * s, y: 8.5 * s),
                    control1: CGPoint(x: 5.5 * s, y: 16 * s),
                    control2: CGPoint(x: 2 * s, y: 12.6 * s)
                )
                p.addCurve(
                    to: CGPoint(x: 7.5 * s, y: 3 * s),
                    control1: CGPoint(x: 2 * s, y: 5.2 * s),
                    control2: CGPoint(x: 4.5 * s, y: 3 * s)
                )
                p.addCurve(
                    to: CGPoint(x: 12 * s, y: 5.6 * s),
                    control1: CGPoint(x: 9.4 * s, y: 3 * s),
                    control2: CGPoint(x: 11 * s, y: 4 * s)
                )
                p.addCurve(
                    to: CGPoint(x: 16.5 * s, y: 3 * s),
                    control1: CGPoint(x: 13 * s, y: 4 * s),
                    control2: CGPoint(x: 14.6 * s, y: 3 * s)
                )
                p.addCurve(
                    to: CGPoint(x: 22 * s, y: 8.5 * s),
                    control1: CGPoint(x: 19.5 * s, y: 3 * s),
                    control2: CGPoint(x: 22 * s, y: 5.2 * s)
                )
                p.addCurve(
                    to: CGPoint(x: 12 * s, y: 21.35 * s),
                    control1: CGPoint(x: 22 * s, y: 12.6 * s),
                    control2: CGPoint(x: 18.5 * s, y: 16 * s)
                )
                p.closeSubpath()
                if filled {
                    ctx.fill(p, with: .color(color))
                }
                ctx.stroke(p, with: .color(color), style: stroke)

            case .trash:
                var p = Path()
                p.move(to: CGPoint(x: 3 * s, y: 6 * s)); p.addLine(to: CGPoint(x: 21 * s, y: 6 * s))
                p.move(to: CGPoint(x: 19 * s, y: 6 * s))
                p.addLine(to: CGPoint(x: 18 * s, y: 20 * s))
                p.addQuadCurve(to: CGPoint(x: 16 * s, y: 22 * s), control: CGPoint(x: 18 * s, y: 22 * s))
                p.addLine(to: CGPoint(x: 8 * s, y: 22 * s))
                p.addQuadCurve(to: CGPoint(x: 6 * s, y: 20 * s), control: CGPoint(x: 6 * s, y: 22 * s))
                p.addLine(to: CGPoint(x: 5 * s, y: 6 * s))
                p.move(to: CGPoint(x: 8 * s, y: 6 * s))
                p.addLine(to: CGPoint(x: 8 * s, y: 4 * s))
                p.addQuadCurve(to: CGPoint(x: 10 * s, y: 2 * s), control: CGPoint(x: 8 * s, y: 2 * s))
                p.addLine(to: CGPoint(x: 14 * s, y: 2 * s))
                p.addQuadCurve(to: CGPoint(x: 16 * s, y: 4 * s), control: CGPoint(x: 16 * s, y: 2 * s))
                p.addLine(to: CGPoint(x: 16 * s, y: 6 * s))
                ctx.stroke(p, with: .color(color), style: stroke)

            case .share:
                var p = Path()
                p.move(to: CGPoint(x: 4 * s, y: 12 * s))
                p.addLine(to: CGPoint(x: 4 * s, y: 20 * s))
                p.addQuadCurve(to: CGPoint(x: 6 * s, y: 22 * s), control: CGPoint(x: 4 * s, y: 22 * s))
                p.addLine(to: CGPoint(x: 18 * s, y: 22 * s))
                p.addQuadCurve(to: CGPoint(x: 20 * s, y: 20 * s), control: CGPoint(x: 20 * s, y: 22 * s))
                p.addLine(to: CGPoint(x: 20 * s, y: 12 * s))
                p.move(to: CGPoint(x: 16 * s, y: 6 * s))
                p.addLine(to: CGPoint(x: 12 * s, y: 2 * s))
                p.addLine(to: CGPoint(x: 8 * s, y: 6 * s))
                p.move(to: CGPoint(x: 12 * s, y: 2 * s))
                p.addLine(to: CGPoint(x: 12 * s, y: 15 * s))
                ctx.stroke(p, with: .color(color), style: stroke)

            case .mic:
                ctx.stroke(
                    Path(roundedRect: CGRect(x: 9 * s, y: 1 * s, width: 6 * s, height: 12 * s), cornerRadius: 3 * s),
                    with: .color(color),
                    style: stroke
                )
                var arc = Path()
                arc.addArc(
                    center: CGPoint(x: 12 * s, y: 10 * s),
                    radius: 7 * s,
                    startAngle: .degrees(0),
                    endAngle: .degrees(180),
                    clockwise: false
                )
                arc.move(to: CGPoint(x: 12 * s, y: 17 * s))
                arc.addLine(to: CGPoint(x: 12 * s, y: 23 * s))
                arc.move(to: CGPoint(x: 8 * s, y: 23 * s))
                arc.addLine(to: CGPoint(x: 16 * s, y: 23 * s))
                ctx.stroke(arc, with: .color(color), style: stroke)
            }
        }
        .frame(width: size, height: size)
        .flipsForRightToLeftLayoutDirection(glyph.flipsForRTL)
        .accessibilityHidden(true)
    }
}

// MARK: - Thin Native iOS Share Sheet Presenter (`UIActivityViewController` ONLY — Zero `PHPhotoLibrary`)

public enum M5ShareSheetPresenter {
    /// Turns web links into `URL`s: the share sheet treats a `String` as text, without link actions or a preview.
    static func shareItems(_ items: [Any]) -> [Any] {
        items.map { item in
            guard let text = item as? String,
                  !text.contains(where: \.isWhitespace),
                  let url = URL(string: text),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "https" || scheme == "http",
                  url.host != nil
            else { return item }
            return url
        }
    }

    @MainActor
    public static func present(items: [Any]) {
        #if os(iOS)
        guard !items.isEmpty else { return }
        present(shareItems(items), retriesLeft: 20)
        #endif
    }

    #if os(iOS)
    @MainActor
    private static func present(_ items: [Any], retriesLeft: Int) {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        guard let root = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
            ?? scene?.windows.first?.rootViewController
        else { return }
        var top = root
        while let presented = top.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        if top.presentedViewController != nil, retriesLeft > 0 {
            // UIKit drops a presentation made while the menu that asked for it is still closing.
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 50_000_000)
                present(items, retriesLeft: retriesLeft - 1)
            }
            return
        }
        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let pop = activity.popoverPresentationController {
            pop.sourceView = top.view
            pop.sourceRect = CGRect(
                x: top.view.bounds.midX,
                y: top.view.bounds.midY,
                width: 1,
                height: 1
            )
            pop.permittedArrowDirections = []
        }
        top.present(activity, animated: true)
    }
    #endif
}

// MARK: - Safe iOS 26 Liquid Glass Surface Modifier

public struct M5GlassRoundedModifier: ViewModifier {
    public let cornerRadius: CGFloat
    public let fallbackFill: Color
    public let fallbackBorder: Color
    public let fallbackBorderWidth: CGFloat
    public let tintOverlay: Color?

    public init(
        cornerRadius: CGFloat,
        fallbackFill: Color,
        fallbackBorder: Color = .clear,
        fallbackBorderWidth: CGFloat = 1,
        tintOverlay: Color? = nil
    ) {
        self.cornerRadius = cornerRadius
        self.fallbackFill = fallbackFill
        self.fallbackBorder = fallbackBorder
        self.fallbackBorderWidth = fallbackBorderWidth
        self.tintOverlay = tintOverlay
    }

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if os(iOS) && compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if let tintOverlay {
                content.glassEffect(.regular.tint(tintOverlay), in: shape)
            } else {
                content.glassEffect(.regular, in: shape)
            }
        } else {
            fallbackStyled(content, shape: shape)
        }
        #else
        fallbackStyled(content, shape: shape)
        #endif
    }

    private func fallbackStyled(_ content: Content, shape: RoundedRectangle) -> some View {
        content
            .background(fallbackFill, in: shape)
            .overlay(
                shape.stroke(fallbackBorder, lineWidth: fallbackBorderWidth)
            )
    }
}

public extension View {
    func m5GlassCard(
        cornerRadius: CGFloat,
        fallbackFill: Color,
        fallbackBorder: Color = .clear,
        fallbackBorderWidth: CGFloat = 1,
        tintOverlay: Color? = nil
    ) -> some View {
        modifier(
            M5GlassRoundedModifier(
                cornerRadius: cornerRadius,
                fallbackFill: fallbackFill,
                fallbackBorder: fallbackBorder,
                fallbackBorderWidth: fallbackBorderWidth,
                tintOverlay: tintOverlay
            )
        )
    }
}
