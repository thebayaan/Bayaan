import SwiftUI

/// Exact 1:1 custom vector icons from `origin/develop/components/Icons.tsx` and Feather Icons
/// used across Settings Hub, TabletSettingsList, ThemePicker, and WhatsNewOnboarding.
public enum SettingsVectorIconKind: String, CaseIterable, Hashable, Sendable {
    // ThemePicker
    case sun
    case moon
    case autoTheme

    // Settings Hub custom SVG icons (`components/settings/settingsItems.ts`)
    case quran
    case dualPages
    case personAudio
    case selectionList
    case database
    case threeStarsReview
    case lightbulb
    case chatBubble
    case giftBox
    case infoRounded
    case medal
    case docCheck
    case shieldLock

    // Feather icons used in Settings
    case featherGlobe
    case featherGithub
    case featherBarChart2
    case featherTool
    case featherChevronRight
    case featherExternalLink
    case featherCheck
    case featherCheckCircle
    case featherArrowDown
    case featherMinusCircle
    case featherAlertCircle
    case featherUser
    case featherShuffle
    case featherSearch
    case featherBell
    case featherBellOff

    // Onboarding custom SVG icons
    case mushafi
    case breakdown
    case groupedLines
    case stackedVolumes
    case `repeat`
    case ambient
    case tasbih
    case download
    case playlist
}

/// Renders any `SettingsVectorIconKind` with exact stroke/fill/viewBox semantics matching `origin/develop`.
public struct SettingsVectorIconView: View {
    public let kind: SettingsVectorIconKind
    public let size: CGFloat
    public let color: Color
    public let flipInRTL: Bool

    @Environment(\.layoutDirection) private var layoutDirection

    public init(
        _ kind: SettingsVectorIconKind,
        size: CGFloat = 20,
        color: Color = .primary,
        flipInRTL: Bool = false
    ) {
        self.kind = kind
        self.size = size
        self.color = color
        self.flipInRTL = flipInRTL
    }

    public var body: some View {
        iconContent
            .environment(\.layoutDirection, .leftToRight)
            .frame(width: size, height: size)
            .scaleEffect(x: (flipInRTL && layoutDirection == .rightToLeft) ? -1 : 1, y: 1)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var iconContent: some View {
        switch kind {
        case .quran:
            BayaanIconView(.quran, size: size, color: color)
        case .dualPages:
            BayaanExtendedIconView(.dualPages, size: size, color: color)
        case .stackedVolumes:
            BayaanExtendedIconView(.stackedVolumes, size: size, color: color)
        case .repeat:
            BayaanIconView(.repeat, size: size, color: color)
        case .ambient:
            BayaanIconView(.ambient, size: size, color: color)
        case .tasbih:
            BayaanIconView(.tasbih, size: size, color: color)
        case .download:
            BayaanIconView(.download, size: size, color: color)
        case .playlist:
            BayaanIconView(.playlist, size: size, color: color)
        case .featherChevronRight:
            BayaanExtendedIconView(.featherChevronRight, size: size, color: color)
        case .featherCheck:
            BayaanExtendedIconView(.featherCheck, size: size, color: color)
        case .featherMinusCircle:
            BayaanExtendedIconView(.featherMinusCircle, size: size, color: color)
        default:
            Canvas { context, canvasSize in
                let side = min(canvasSize.width, canvasSize.height)
                let scale = side / 24.0
                let dx = (canvasSize.width - side) * 0.5
                let dy = (canvasSize.height - side) * 0.5
                context.translateBy(x: dx, y: dy)
                context.scaleBy(x: scale, y: scale)
                drawCustomIcon(kind: kind, in: &context, color: color)
            }
        }
    }

    // MARK: - Exact 24x24 Vector Drawing (`components/Icons.tsx`)

    private func strokeStyle(
        _ width: CGFloat = 1.5,
        cap: CGLineCap = .butt,
        join: CGLineJoin = .miter
    ) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: cap, lineJoin: join)
    }

    private func drawPath(
        _ d: String,
        in ctx: inout GraphicsContext,
        fill: Color? = nil,
        stroke: Color? = nil,
        lineWidth: CGFloat = 1.5,
        cap: CGLineCap = .butt,
        join: CGLineJoin = .miter,
        scale: CGFloat = 1.0
    ) {
        let parsed = SVGPathParser.parse(d, scale: scale)
        if let fill {
            ctx.fill(parsed, with: .color(fill))
        }
        if let stroke {
            ctx.stroke(parsed, with: .color(stroke), style: strokeStyle(lineWidth, cap: cap, join: join))
        }
    }

    private func drawLine(
        _ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat,
        in ctx: inout GraphicsContext,
        color: Color,
        lineWidth: CGFloat = 1.5,
        cap: CGLineCap = .round
    ) {
        var path = Path()
        path.move(to: CGPoint(x: x1, y: y1))
        path.addLine(to: CGPoint(x: x2, y: y2))
        ctx.stroke(path, with: .color(color), style: strokeStyle(lineWidth, cap: cap))
    }

    private func drawCircle(
        cx: CGFloat, cy: CGFloat, r: CGFloat,
        in ctx: inout GraphicsContext,
        fill: Color? = nil,
        stroke: Color? = nil,
        lineWidth: CGFloat = 1.5
    ) {
        let rect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
        let path = Path(ellipseIn: rect)
        if let fill { ctx.fill(path, with: .color(fill)) }
        if let stroke { ctx.stroke(path, with: .color(stroke), style: strokeStyle(lineWidth)) }
    }

    private func drawRoundedRect(
        x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, rx: CGFloat,
        in ctx: inout GraphicsContext,
        fill: Color? = nil,
        stroke: Color? = nil,
        lineWidth: CGFloat = 1.5
    ) {
        let path = Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: rx)
        if let fill { ctx.fill(path, with: .color(fill)) }
        if let stroke { ctx.stroke(path, with: .color(stroke), style: strokeStyle(lineWidth)) }
    }

    private func drawCustomIcon(kind: SettingsVectorIconKind, in ctx: inout GraphicsContext, color: Color) {
        switch kind {
        // MARK: ThemePicker Icons (`Icons.tsx:2077-2177`)
        case .sun:
            drawCircle(cx: 12, cy: 12, r: 4.5, in: &ctx, stroke: color, lineWidth: 1.5)
            drawLine(12, 2.5, 12, 5, in: &ctx, color: color)
            drawLine(12, 19, 12, 21.5, in: &ctx, color: color)
            drawLine(2.5, 12, 5, 12, in: &ctx, color: color)
            drawLine(19, 12, 21.5, 12, in: &ctx, color: color)
            drawLine(5.28, 5.28, 7.05, 7.05, in: &ctx, color: color)
            drawLine(16.95, 16.95, 18.72, 18.72, in: &ctx, color: color)
            drawLine(5.28, 18.72, 7.05, 16.95, in: &ctx, color: color)
            drawLine(16.95, 7.05, 18.72, 5.28, in: &ctx, color: color)

        case .moon:
            drawPath(
                "M20.5 12.5c-.67 4.44-4.64 7.5-9.11 7.5C6.48 20 2.5 16.48 2.5 11.5c0-4.47 3.06-8.44 7.5-9.11a8 8 0 0010.5 10.11z",
                in: &ctx, stroke: color, lineWidth: 1.5, cap: .round, join: .round
            )

        case .autoTheme:
            drawCircle(cx: 12, cy: 12, r: 8.5, in: &ctx, stroke: color, lineWidth: 1.5)
            drawPath("M12 3.5a8.5 8.5 0 010 17V3.5z", in: &ctx, fill: color.opacity(0.85))
            drawCircle(cx: 14.5, cy: 10, r: 1, in: &ctx, fill: .white.opacity(0.9))
            drawCircle(cx: 16, cy: 13.5, r: 0.6, in: &ctx, fill: .white.opacity(0.7))

        // MARK: Settings Hub Custom Icons (`Icons.tsx:1606-1844, 2179-2209`)
        case .personAudio:
            drawCircle(cx: 9, cy: 7, r: 4, in: &ctx, stroke: color, lineWidth: 1.5)
            drawPath("M2 21C2 17.134 5.13401 14 9 14C10.074 14 11.089 14.247 12 14.69", in: &ctx, stroke: color, lineWidth: 1.5, cap: .round)
            drawLine(18, 14, 18, 20, in: &ctx, color: color, lineWidth: 1.5)
            drawPath("M15.5 16C15.5 14.619 16.619 13.5 18 13.5C19.381 13.5 20.5 14.619 20.5 16V16.5C20.5 17.052 20.052 17.5 19.5 17.5H16.5C15.948 17.5 15.5 17.052 15.5 16.5V16Z", in: &ctx, stroke: color, lineWidth: 1.5)
            drawPath("M15.5 20C15.5 20.552 15.948 21 16.5 21H19.5C20.052 21 20.5 20.552 20.5 20V19.5C20.5 18.119 19.381 17 18 17C16.619 17 15.5 18.119 15.5 19.5V20Z", in: &ctx, stroke: color, lineWidth: 1.5)

        case .selectionList:
            drawRoundedRect(x: 3, y: 4, w: 18, h: 4.5, rx: 1.5, in: &ctx, stroke: color, lineWidth: 1.5)
            drawRoundedRect(x: 3, y: 10, w: 18, h: 4.5, rx: 1.5, in: &ctx, fill: color.opacity(0.15), stroke: color, lineWidth: 1.5)
            drawPath("M17 11.5L18.5 13L20.5 10.5", in: &ctx, stroke: color, lineWidth: 1.5, cap: .round, join: .round)
            drawRoundedRect(x: 3, y: 16, w: 18, h: 4.5, rx: 1.5, in: &ctx, stroke: color, lineWidth: 1.5)

        case .database:
            drawPath("M12 3C7.582 3 4 4.343 4 6C4 7.657 7.582 9 12 9C16.418 9 20 7.657 20 6C20 4.343 16.418 3 12 3Z", in: &ctx, stroke: color, lineWidth: 1.5)
            drawPath("M4 6V12C4 13.657 7.582 15 12 15C16.418 15 20 13.657 20 12V6", in: &ctx, stroke: color, lineWidth: 1.5)
            drawPath("M4 12V18C4 19.657 7.582 21 12 21C16.418 21 20 19.657 20 18V12", in: &ctx, stroke: color, lineWidth: 1.5)

        case .threeStarsReview:
            drawPath("M5 10L5.8 12.5H8.3L6.3 14L7 16.5L5 15L3 16.5L3.7 14L1.7 12.5H4.2Z", in: &ctx, stroke: color, lineWidth: 1.2, join: .round)
            drawPath("M12 4L13.2 7.5H16.7L13.8 9.5L14.8 13L12 11L9.2 13L10.2 9.5L7.3 7.5H10.8Z", in: &ctx, stroke: color, lineWidth: 1.3, join: .round)
            drawPath("M19 10L19.8 12.5H22.3L20.3 14L21 16.5L19 15L17 16.5L17.7 14L15.7 12.5H18.2Z", in: &ctx, stroke: color, lineWidth: 1.2, join: .round)
            drawLine(5, 20, 19, 20, in: &ctx, color: color, lineWidth: 1.2)

        case .lightbulb:
            drawLine(9, 21, 15, 21, in: &ctx, color: color, lineWidth: 1.5)
            drawPath("M12 3C8.134 3 5 6.134 5 10C5 12.386 6.21 14.478 8.062 15.68C8.621 16.042 9 16.669 9 17.333V18H15V17.333C15 16.669 15.379 16.042 15.938 15.68C17.79 14.478 19 12.386 19 10C19 6.134 15.866 3 12 3Z", in: &ctx, stroke: color, lineWidth: 1.5, cap: .round, join: .round)
            drawLine(9, 18, 15, 18, in: &ctx, color: color, lineWidth: 1.5)

        case .chatBubble:
            drawPath("M12 3C7.029 3 3 6.582 3 11C3 13.245 4.093 15.266 5.858 16.677C5.965 17.549 5.558 18.656 4.858 19.564C6.487 19.415 8.108 18.837 9.177 18.147C10.065 18.37 11.015 18.5 12 18.5C16.971 18.5 21 14.918 21 10.75C21 6.582 16.971 3 12 3Z", in: &ctx, stroke: color, lineWidth: 1.5, cap: .round, join: .round)
            drawCircle(cx: 8.5, cy: 11, r: 1, in: &ctx, fill: color)
            drawCircle(cx: 12, cy: 11, r: 1, in: &ctx, fill: color)
            drawCircle(cx: 15.5, cy: 11, r: 1, in: &ctx, fill: color)

        case .giftBox:
            drawRoundedRect(x: 3, y: 8, w: 18, h: 4, rx: 1, in: &ctx, stroke: color, lineWidth: 1.5)
            drawPath("M5 12V20C5 20.552 5.448 21 6 21H18C18.552 21 19 20.552 19 20V12", in: &ctx, stroke: color, lineWidth: 1.5)
            drawLine(12, 8, 12, 21, in: &ctx, color: color, lineWidth: 1.5, cap: .butt)
            drawPath("M12 8C12 8 12 5 9.5 4C7 3 7 5.5 8.5 6.5C10 7.5 12 8 12 8Z", in: &ctx, stroke: color, lineWidth: 1.5, cap: .round, join: .round)
            drawPath("M12 8C12 8 12 5 14.5 4C17 3 17 5.5 15.5 6.5C14 7.5 12 8 12 8Z", in: &ctx, stroke: color, lineWidth: 1.5, cap: .round, join: .round)

        case .infoRounded:
            drawCircle(cx: 12, cy: 12, r: 9, in: &ctx, stroke: color, lineWidth: 1.5)
            drawLine(12, 11, 12, 17, in: &ctx, color: color, lineWidth: 1.5)
            drawCircle(cx: 12, cy: 8, r: 1, in: &ctx, fill: color)

        case .medal:
            drawCircle(cx: 12, cy: 9, r: 6, in: &ctx, stroke: color, lineWidth: 1.5)
            drawCircle(cx: 12, cy: 9, r: 3, in: &ctx, stroke: color, lineWidth: 1.5)
            drawPath("M7.5 13.5L5 21L8.5 19L12 21L15.5 19L19 21L16.5 13.5", in: &ctx, stroke: color, lineWidth: 1.5, cap: .round, join: .round)

        case .docCheck:
            drawPath("M6 2C4.895 2 4 2.895 4 4V20C4 21.105 4.895 22 6 22H18C19.105 22 20 21.105 20 20V8L14 2H6Z", in: &ctx, stroke: color, lineWidth: 1.5, join: .round)
            drawPath("M14 2V8H20", in: &ctx, stroke: color, lineWidth: 1.5, join: .round)
            drawPath("M9 14L11 16L15 12", in: &ctx, stroke: color, lineWidth: 1.5, cap: .round, join: .round)

        case .shieldLock:
            drawPath("M12 3L4 7V12C4 16.418 7.582 20.5 12 21.5C16.418 20.5 20 16.418 20 12V7L12 3Z", in: &ctx, stroke: color, lineWidth: 1.5, join: .round)
            drawRoundedRect(x: 9.5, y: 11, w: 5, h: 4, rx: 1, in: &ctx, stroke: color, lineWidth: 1.5)
            drawPath("M10.5 11V9.5C10.5 8.672 11.172 8 12 8C12.828 8 13.5 8.672 13.5 9.5V11", in: &ctx, stroke: color, lineWidth: 1.5, cap: .round)

        // MARK: Feather Icons (exact 24x24 Feather paths)
        case .featherGlobe:
            drawCircle(cx: 12, cy: 12, r: 10, in: &ctx, stroke: color, lineWidth: 2)
            drawLine(2, 12, 22, 12, in: &ctx, color: color, lineWidth: 2)
            drawPath("M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10z", in: &ctx, stroke: color, lineWidth: 2, cap: .round, join: .round)

        case .featherGithub:
            drawPath("M9 19c-5 1.5-5-2.5-7-3m14 6v-3.87a3.37 3.37 0 0 0-.94-2.61c3.14-.35 6.44-1.54 6.44-7A5.44 5.44 0 0 0 20 4.77 5.07 5.07 0 0 0 19.91 1S18.73.65 16 2.48a13.38 13.38 0 0 0-7 0C6.27.65 5.09 1 5.09 1A5.07 5.07 0 0 0 5 4.77a5.44 5.44 0 0 0-1.5 3.78c0 5.42 3.3 6.61 6.44 7A3.37 3.37 0 0 0 9 18.13V22", in: &ctx, stroke: color, lineWidth: 2, cap: .round, join: .round)

        case .featherBarChart2:
            drawLine(18, 20, 18, 10, in: &ctx, color: color, lineWidth: 2)
            drawLine(12, 20, 12, 4, in: &ctx, color: color, lineWidth: 2)
            drawLine(6, 20, 6, 14, in: &ctx, color: color, lineWidth: 2)

        case .featherTool:
            drawPath("M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76z", in: &ctx, stroke: color, lineWidth: 2, cap: .round, join: .round)

        case .featherExternalLink:
            drawPath("M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6", in: &ctx, stroke: color, lineWidth: 2, cap: .round, join: .round)
            drawPath("M15 3h6v6", in: &ctx, stroke: color, lineWidth: 2, cap: .round, join: .round)
            drawLine(10, 14, 21, 3, in: &ctx, color: color, lineWidth: 2)

        case .featherCheckCircle:
            drawPath("M22 11.08V12a10 10 0 1 1-5.93-9.14", in: &ctx, stroke: color, lineWidth: 2, cap: .round, join: .round)
            drawPath("M22 4L12 14.01l-3-3", in: &ctx, stroke: color, lineWidth: 2, cap: .round, join: .round)

        case .featherArrowDown:
            drawLine(12, 5, 12, 19, in: &ctx, color: color, lineWidth: 2)
            drawPath("M19 12l-7 7-7-7", in: &ctx, stroke: color, lineWidth: 2, cap: .round, join: .round)

        case .featherAlertCircle:
            drawCircle(cx: 12, cy: 12, r: 10, in: &ctx, stroke: color, lineWidth: 2)
            drawLine(12, 8, 12, 12, in: &ctx, color: color, lineWidth: 2)
            drawCircle(cx: 12, cy: 16, r: 0.75, in: &ctx, fill: color)

        case .featherUser:
            drawPath("M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2", in: &ctx, stroke: color, lineWidth: 2, cap: .round, join: .round)
            drawCircle(cx: 12, cy: 7, r: 4, in: &ctx, stroke: color, lineWidth: 2)

        case .featherShuffle:
            drawPath("M16 3h5v5", in: &ctx, stroke: color, lineWidth: 2, cap: .round, join: .round)
            drawLine(4, 20, 21, 3, in: &ctx, color: color, lineWidth: 2)
            drawPath("M21 16v5h-5", in: &ctx, stroke: color, lineWidth: 2, cap: .round, join: .round)
            drawLine(15, 15, 21, 21, in: &ctx, color: color, lineWidth: 2)
            drawLine(4, 4, 9, 9, in: &ctx, color: color, lineWidth: 2)

        case .featherSearch:
            drawCircle(cx: 11, cy: 11, r: 8, in: &ctx, stroke: color, lineWidth: 2)
            drawLine(21, 21, 16.65, 16.65, in: &ctx, color: color, lineWidth: 2)

        case .featherBell:
            drawPath("M18 8A6 6 0 0 0 6 8c0 7-3 9-3 9h18s-3-2-3-9", in: &ctx, stroke: color, lineWidth: 2, cap: .round, join: .round)
            drawPath("M13.73 21a2 2 0 0 1-3.46 0", in: &ctx, stroke: color, lineWidth: 2, cap: .round, join: .round)

        case .featherBellOff:
            drawPath("M13.73 21a2 2 0 0 1-3.46 0", in: &ctx, stroke: color, lineWidth: 2, cap: .round, join: .round)
            drawPath("M18.63 13A17.89 17.89 0 0 1 18 8", in: &ctx, stroke: color, lineWidth: 2, cap: .round, join: .round)
            drawPath("M6.26 6.26A5.86 5.86 0 0 0 6 8c0 7-3 9-3 9h14", in: &ctx, stroke: color, lineWidth: 2, cap: .round, join: .round)
            drawPath("M18 8a6 6 0 0 0-9.33-5", in: &ctx, stroke: color, lineWidth: 2, cap: .round, join: .round)
            drawLine(1, 1, 23, 23, in: &ctx, color: color, lineWidth: 2)

        // MARK: Onboarding Custom Icons (`Icons.tsx:654-692, 1868-2038`)
        case .mushafi:
            let s: CGFloat = 24.0 / 1024.0
            drawPath(
                "M791.90 882.16C783.40 884.99 766.61 889.59 766.00 874.76Q765.68 867.00 766.02 860.75C766.36 854.64 769.87 853.69 775.66 852.35Q794.92 847.93 803.60 829.46Q808.76 818.49 807.24 805.97C805.01 787.72 791.83 773.34 774.77 766.94Q763.91 762.86 751.00 762.82Q730.43 762.76 223.02 762.77C217.38 762.77 210.29 762.63 204.91 760.36Q189.02 753.66 185.71 736.91C184.58 731.20 184.96 723.48 184.96 715.63Q184.99 431.86 184.96 135.00C184.96 128.78 185.09 123.09 187.39 117.88Q193.13 104.92 207.30 101.18Q211.94 99.96 222.38 99.99Q239.73 100.03 751.38 99.98Q778.27 99.98 782.08 100.54C812.20 105.00 837.24 129.09 843.44 159.15Q844.80 165.76 844.80 187.44Q844.78 766.00 844.77 807.75Q844.76 829.87 833.88 847.62C824.13 863.53 809.53 876.31 791.90 882.16Z",
                in: &ctx, fill: color, scale: s
            )
            drawPath(
                "M485.76 528.24C535.33 528.24 575.49 488.08 575.49 438.51C575.49 388.94 535.33 348.78 485.76 348.78C436.19 348.78 396.03 388.94 396.03 438.51C396.03 488.08 436.19 528.24 485.76 528.24Z",
                in: &ctx, fill: color, scale: s
            )
            drawPath(
                "M676.65 789.50Q701.61 789.48 729.25 789.46C733.83 789.45 737.78 790.14 740.75 793.42Q744.01 797.00 744.01 801.27Q744.09 868.01 744.13 893.25C744.13 896.95 744.03 900.75 742.56 903.75C738.83 911.34 730.78 910.88 723.74 908.00Q708.38 901.71 679.52 889.45Q678.26 888.92 676.76 888.92Q675.26 888.92 674.00 889.46Q645.16 901.78 629.82 908.10C622.78 910.99 614.73 911.47 610.99 903.89C609.51 900.89 609.40 897.09 609.40 893.39Q609.38 868.15 609.32 801.41Q609.31 797.14 612.57 793.55C615.53 790.27 619.48 789.57 624.06 789.57Q651.70 789.53 676.65 789.50Z",
                in: &ctx, fill: color, scale: s
            )
            drawPath(
                "M213.39 805.04C213.39 798.00 219.09 792.30 226.13 792.30H569.79C576.83 792.30 582.53 798.00 582.53 805.04V812.82C582.53 819.86 576.83 825.56 569.79 825.56H226.13C219.09 825.56 213.39 819.86 213.39 812.82V805.04Z",
                in: &ctx, fill: color, scale: s
            )
            drawPath(
                "M574.46 853.00A7.97 7.97 0.0 0 1 582.43 860.97L582.43 872.65A12.83 12.55 90.0 0 1 569.88 885.48L198.34 885.48A12.83 12.55 90.0 0 1 185.79 872.65L185.79 860.97A7.97 7.97 0.0 0 1 193.76 853.00L574.46 853.00Z",
                in: &ctx, fill: color, scale: s
            )

        case .groupedLines:
            drawRoundedRect(x: 3, y: 2, w: 3, h: 8, rx: 1.5, in: &ctx, fill: color.opacity(0.15))
            drawLine(9, 4, 20, 4, in: &ctx, color: color, lineWidth: 1.5)
            drawLine(9, 8, 17, 8, in: &ctx, color: color, lineWidth: 1.5)
            drawRoundedRect(x: 3, y: 14, w: 3, h: 8, rx: 1.5, in: &ctx, fill: color.opacity(0.15))
            drawLine(9, 16, 20, 16, in: &ctx, color: color, lineWidth: 1.5)
            drawLine(9, 20, 15, 20, in: &ctx, color: color, lineWidth: 1.5)

        case .breakdown:
            drawRoundedRect(x: 3, y: 2, w: 18, h: 6, rx: 2, in: &ctx, stroke: color, lineWidth: 1.4)
            drawLine(7, 5, 17, 5, in: &ctx, color: color, lineWidth: 1.5)
            drawLine(8, 8, 8, 11, in: &ctx, color: color.opacity(0.4), lineWidth: 1.2)
            drawLine(12, 8, 12, 11, in: &ctx, color: color.opacity(0.4), lineWidth: 1.2)
            drawLine(16, 8, 16, 11, in: &ctx, color: color.opacity(0.4), lineWidth: 1.2)
            drawRoundedRect(x: 2, y: 11, w: 5.5, h: 5, rx: 1.5, in: &ctx, fill: color.opacity(0.1), stroke: color, lineWidth: 1.2)
            drawRoundedRect(x: 9.25, y: 11, w: 5.5, h: 5, rx: 1.5, in: &ctx, fill: color.opacity(0.1), stroke: color, lineWidth: 1.2)
            drawRoundedRect(x: 16.5, y: 11, w: 5.5, h: 5, rx: 1.5, in: &ctx, fill: color.opacity(0.1), stroke: color, lineWidth: 1.2)
            drawLine(3, 19, 6.5, 19, in: &ctx, color: color.opacity(0.4), lineWidth: 1.1)
            drawLine(10.25, 19, 13.75, 19, in: &ctx, color: color.opacity(0.4), lineWidth: 1.1)
            drawLine(17.5, 19, 21, 19, in: &ctx, color: color.opacity(0.4), lineWidth: 1.1)

        default:
            break
        }
    }
}

/// Exact 512x512 Ionicons outline vector renderer replacing SF Symbol substitutions (`M8-14`).
/// Every icon used across `WhatsNewOnboarding` (21 pages) and `ChangelogContent` (5 releases)
/// draws authentic Ionicons outline geometry (`lineWidth: 32`, round cap/join) via `Canvas` + `SVGPathParser`.
public struct SettingsIoniconView: View {
    public let name: String
    public let size: CGFloat
    public let color: Color

    public init(name: String, size: CGFloat, color: Color) {
        self.name = name
        self.size = size
        self.color = color
    }

    public var body: some View {
        Canvas { ctx, canvasSize in
            let side = min(canvasSize.width, canvasSize.height)
            let scale = side / 512.0
            let dx = (canvasSize.width - side) * 0.5
            let dy = (canvasSize.height - side) * 0.5
            ctx.translateBy(x: dx, y: dy)
            ctx.scaleBy(x: scale, y: scale)
            Self.drawIonicon(name: name, in: &ctx, color: color)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private static func stroke(_ width: CGFloat = 32) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }

    private static func strokePath(_ d: String, in ctx: inout GraphicsContext, color: Color, width: CGFloat = 32) {
        ctx.stroke(SVGPathParser.parse(d), with: .color(color), style: stroke(width))
    }

    private static func fillPath(_ d: String, in ctx: inout GraphicsContext, color: Color) {
        ctx.fill(SVGPathParser.parse(d), with: .color(color))
    }

    private static func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, in ctx: inout GraphicsContext, color: Color, width: CGFloat = 32) {
        var p = Path()
        p.move(to: CGPoint(x: x1, y: y1))
        p.addLine(to: CGPoint(x: x2, y: y2))
        ctx.stroke(p, with: .color(color), style: stroke(width))
    }

    private static func circle(cx: CGFloat, cy: CGFloat, r: CGFloat, in ctx: inout GraphicsContext, fill: Color? = nil, strokeColor: Color? = nil, width: CGFloat = 32) {
        let p = Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        if let fill { ctx.fill(p, with: .color(fill)) }
        if let strokeColor { ctx.stroke(p, with: .color(strokeColor), style: stroke(width)) }
    }

    private static func roundedRect(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, rx: CGFloat, in ctx: inout GraphicsContext, color: Color, width: CGFloat = 32) {
        let p = Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: rx)
        ctx.stroke(p, with: .color(color), style: stroke(width))
    }

    private static func drawIonicon(name: String, in ctx: inout GraphicsContext, color: Color) {
        switch name {
        case "locate-outline":
            line(256, 96, 256, 56, in: &ctx, color: color, width: 48)
            line(256, 456, 256, 416, in: &ctx, color: color, width: 48)
            line(416, 256, 456, 256, in: &ctx, color: color, width: 48)
            line(56, 256, 96, 256, in: &ctx, color: color, width: 48)
            circle(cx: 256, cy: 256, r: 144, in: &ctx, strokeColor: color, width: 32)
            circle(cx: 256, cy: 256, r: 44, in: &ctx, fill: color)

        case "cloud-upload-outline":
            strokePath("M320 367.79h76c55 0 100-29.21 100-83.6s-53-81.47-96-83.6c-8.89-85.06-71-136.8-144-136.8-69 0-113.44 45.79-128 91.2-60 5.7-112 43.88-112 106.4s54 106.4 120 106.4h56", in: &ctx, color: color)
            strokePath("M320 255.79l-64-64-64 64", in: &ctx, color: color)
            line(256, 448.21, 256, 207.79, in: &ctx, color: color)

        case "bookmark-outline":
            strokePath("M352 48H160a48 48 0 00-48 48v368l144-128 144 128V96a48 48 0 00-48-48z", in: &ctx, color: color)

        case "globe-outline":
            circle(cx: 256, cy: 256, r: 208, in: &ctx, strokeColor: color)
            let meridian = Path(ellipseIn: CGRect(x: 152, y: 48, width: 208, height: 416))
            ctx.stroke(meridian, with: .color(color), style: stroke(32))
            line(48, 256, 464, 256, in: &ctx, color: color)
            strokePath("M117.33 128c38.24 29.15 86.44 48 138.67 48s100.43-18.85 138.67-48", in: &ctx, color: color)
            strokePath("M394.67 384c-38.24-29.15-86.44-48-138.67-48s-100.43 18.85-138.67 48", in: &ctx, color: color)

        case "grid-outline":
            roundedRect(x: 64, y: 64, w: 176, h: 176, rx: 20, in: &ctx, color: color)
            roundedRect(x: 272, y: 64, w: 176, h: 176, rx: 20, in: &ctx, color: color)
            roundedRect(x: 64, y: 272, w: 176, h: 176, rx: 20, in: &ctx, color: color)
            roundedRect(x: 272, y: 272, w: 176, h: 176, rx: 20, in: &ctx, color: color)

        case "car-outline":
            strokePath("M80 224l37.78-88.15C123.93 121.5 139.6 112 157.11 112h197.78c17.51 0 33.18 9.5 39.33 23.85L432 224", in: &ctx, color: color)
            strokePath("M80 224h352v144H80z", in: &ctx, color: color)
            strokePath("M112 368v32H80v-32", in: &ctx, color: color)
            strokePath("M432 368v32h-32v-32", in: &ctx, color: color)
            circle(cx: 144, cy: 288, r: 16, in: &ctx, strokeColor: color)
            circle(cx: 368, cy: 288, r: 16, in: &ctx, strokeColor: color)

        case "language-outline":
            line(48, 112, 336, 112, in: &ctx, color: color)
            line(192, 64, 192, 112, in: &ctx, color: color)
            strokePath("M272 448l96-224 96 224", in: &ctx, color: color)
            line(301.5, 384, 434.5, 384, in: &ctx, color: color)
            strokePath("M281.3 112S257 206 199 277 80 384 80 384", in: &ctx, color: color)
            strokePath("M256 336s-35-27-72-75-56-85-56-85", in: &ctx, color: color)

        case "headset-outline":
            strokePath("M83 384c-13-33-35-93.37-35-128C48 141.12 149.33 48 256 48s208 93.12 208 208c0 34.63-23 97-35 128", in: &ctx, color: color)
            strokePath("M108.39 270.13l-13.69 8h0c-30.23 17.65-31.65 72.18-3.17 121.8s76.08 75.56 106.31 57.91h0l13.69-8a16 16 0 005.61-21.92l-86.82-152.18a16 16 0 00-21.93-5.61z", in: &ctx, color: color)
            strokePath("M403.61 270.13l13.69 8h0c30.23 17.65 31.65 72.18 3.17 121.8s-76.08 75.56-106.31 57.91h0l-13.69-8a16 16 0 01-5.61-21.92l86.82-152.18a16 16 0 0121.93-5.61z", in: &ctx, color: color)

        case "search-outline":
            circle(cx: 221.09, cy: 221.09, r: 157.09, in: &ctx, strokeColor: color)
            line(338.29, 338.29, 448, 448, in: &ctx, color: color)

        case "book-outline":
            strokePath("M256 160c16-63.16 76.43-95.41 208-96a15.94 15.94 0 0116 16v288a16 16 0 01-16 16c-128 0-177.45 25.81-208 64-30.37-38-80-64-208-64-9.88 0-16-8.05-16-17.93V80a15.99 15.99 0 0116-16c131.57.59 192 32.84 208 96z", in: &ctx, color: color)
            line(256, 160, 256, 448, in: &ctx, color: color)

        case "repeat-outline":
            strokePath("M320 120l48 48-48 48", in: &ctx, color: color)
            strokePath("M352 168H144a80.24 80.24 0 00-80 80v16", in: &ctx, color: color)
            strokePath("M192 392l-48-48 48-48", in: &ctx, color: color)
            strokePath("M160 344h208a80.24 80.24 0 0080-80v-16", in: &ctx, color: color)

        case "leaf-outline":
            strokePath("M321.89 171.42C233 114 141 155.22 56 65.22c-19.8-21-8.3 235.5 98.1 332.7 77.79 71 197.9 63.08 238.4-5.92s18.28-163.17-70.61-220.58z", in: &ctx, color: color)
            strokePath("M173 253c86 81 175 129 292 147", in: &ctx, color: color)

        case "flower-outline":
            circle(cx: 256, cy: 256, r: 64, in: &ctx, strokeColor: color)
            strokePath("M256 192c0-70-48-112-80-112s-64 32-64 64 42 80 112 80", in: &ctx, color: color)
            strokePath("M256 192c0-70 48-112 80-112s64 32 64 64-42 80-112 80", in: &ctx, color: color)
            strokePath("M256 320c0 70-48 112-80 112s-64-32-64-64 42-80 112-80", in: &ctx, color: color)
            strokePath("M256 320c0 70 48 112 80 112s64-32 64-64-42-80-112-80", in: &ctx, color: color)
            strokePath("M192 256c-70 0-112-48-112-80", in: &ctx, color: color)
            strokePath("M320 256c70 0 112 48 112 80", in: &ctx, color: color)

        case "text-outline":
            strokePath("M32 415.5l120-320 120 320", in: &ctx, color: color)
            line(230, 303.5, 74, 303.5, in: &ctx, color: color)
            strokePath("M326 239.5c12.19-28.69 41-48 74-48h0c46 0 80 32 80 80v144", in: &ctx, color: color)
            strokePath("M320 358.5c0 36 26.86 58 60 58 54 0 100-27 100-106v-15c-20 0-58 1-92 5-32.77 3.86-68 19-68 58z", in: &ctx, color: color)

        case "color-palette-outline":
            strokePath("M430.11 347.9c-6.6-6.1-16.3-7.6-24.6-9-11.5-1.9-15.9-4-22.6-10-14.3-12.7-14.3-31.1 0-43.8l30.3-26.9c46.4-41 46.4-108.2 0-149.2-34.2-30.1-80.1-45-127.8-45-55.7 0-113.9 20.3-158.8 60.1-83.5 73.8-83.5 194.7 0 268.5 41.5 36.7 97.5 55 152.9 55.4h1.7c55.4 0 110-17.9 148.8-52.4 14.4-12.7 11.99-36.6.1-47.7z", in: &ctx, color: color)
            circle(cx: 144, cy: 208, r: 26, in: &ctx, fill: color)
            circle(cx: 152, cy: 311, r: 26, in: &ctx, fill: color)
            circle(cx: 224, cy: 144, r: 26, in: &ctx, fill: color)
            circle(cx: 256, cy: 367, r: 34, in: &ctx, fill: color)
            circle(cx: 328, cy: 144, r: 26, in: &ctx, fill: color)

        case "tablet-landscape-outline":
            roundedRect(x: 16, y: 80, w: 480, h: 352, rx: 48, in: &ctx, color: color)

        case "download-outline":
            strokePath("M336 176h40a40 40 0 0140 40v208a40 40 0 01-40 40H136a40 40 0 01-40-40V216a40 40 0 0140-40h40", in: &ctx, color: color)
            strokePath("M176 272l80 80 80-80", in: &ctx, color: color)
            line(256, 48, 256, 336, in: &ctx, color: color)

        case "list-outline":
            line(160, 144, 448, 144, in: &ctx, color: color)
            line(160, 256, 448, 256, in: &ctx, color: color)
            line(160, 368, 448, 368, in: &ctx, color: color)
            circle(cx: 80, cy: 144, r: 16, in: &ctx, strokeColor: color)
            circle(cx: 80, cy: 256, r: 16, in: &ctx, strokeColor: color)
            circle(cx: 80, cy: 368, r: 16, in: &ctx, strokeColor: color)

        case "layers-outline":
            strokePath("M434.8 137.65l-149.36-68.1c-16.19-7.4-42.69-7.4-58.88 0L77.3 137.65c-17.6 8-17.6 21.09 0 29.09l148 67.5c16.89 7.7 44.69 7.7 61.58 0l148-67.5c17.52-8 17.52-21.1-.08-29.09z", in: &ctx, color: color)
            strokePath("M160 308.52l-82.7 37.11c-17.6 8-17.6 21.1 0 29.1l148 67.5c16.89 7.69 44.69 7.69 61.58 0l148-67.5c17.6-8 17.6-21.1 0-29.1l-79.94-38.47", in: &ctx, color: color)
            strokePath("M160 204.48l-82.8 37.16c-17.6 8-17.6 21.1 0 29.1l148 67.49c16.89 7.7 44.69 7.7 61.58 0l148-67.49c17.7-8 17.7-21.1.1-29.1L352 204.48", in: &ctx, color: color)

        case "logo-github":
            fillPath("M256 32C132.3 32 32 134.9 32 261.7c0 101.5 64.2 187.5 153.2 217.9a17.56 17.56 0 003.8.4c8.3 0 11.5-6.1 11.5-11.4 0-5.5-.2-19.9-.3-39.1a102.4 102.4 0 01-22.6 2.7c-43.1 0-52.9-33.5-52.9-33.5-10.2-26.5-24.9-33.6-24.9-33.6-19.5-13.7-.1-14.1 1.4-14.1h.1c22.5 2 34.3 23.8 34.3 23.8 11.2 19.6 26.2 25.1 39.6 25.1a63 63 0 0025.6-6c2-14.8 7.8-24.9 14.2-30.7-49.7-5.8-102-25.5-102-113.5 0-25.1 8.7-45.6 23-61.6-2.3-5.8-10-29.2 2.2-60.8a18.64 18.64 0 015-.5c8.1 0 26.4 3.1 56.6 24.1a208.28 208.28 0 01112.2 0c30.2-21 48.5-24.1 56.6-24.1a18.64 18.64 0 015 .5c12.2 31.6 4.5 55 2.2 60.8 14.3 16.1 23 36.6 23 61.6 0 88.2-52.4 107.6-102.3 113.3 8 7.1 15.2 21.1 15.2 42.5 0 30.7-.3 55.5-.3 63 0 5.4 3.1 11.5 11.4 11.5a19.35 19.35 0 004-.4C415.9 449.2 480 363.1 480 261.7 480 134.9 379.7 32 256 32z", in: &ctx, color: color)

        case "refresh-outline":
            strokePath("M320 146s24.36-12-64-12a160 160 0 10160 160", in: &ctx, color: color)
            strokePath("M256 58l80 80-80 80", in: &ctx, color: color)

        case "share-outline", "share-social-outline":
            strokePath("M336 192h40a40 40 0 0140 40v192a40 40 0 01-40 40H136a40 40 0 01-40-40V232a40 40 0 0140-40h40", in: &ctx, color: color)
            strokePath("M336 128l-80-80-80 80", in: &ctx, color: color)
            line(256, 321, 256, 48, in: &ctx, color: color)

        case "musical-notes-outline", "musical-notes":
            strokePath("M192 218v-6c0-14.84 10-27 24.24-30.59l174.59-46.68A20 20 0 01416 154v22", in: &ctx, color: color)
            strokePath("M416 295.94v80c0 13.91-8.93 25.59-22 30l-22 8c-25.9 8.72-52-10.42-52-38h0a33.37 33.37 0 0123-32l51-18.15c13.07-4.4 22-15.94 22-29.85V58a10 10 0 00-12.6-9.61L204 102a16.48 16.48 0 00-12 16v226c0 13.91-8.93 25.6-22 30l-52 18c-13.88 4.68-22 17.22-22 32h0c0 27.58 26.52 46.55 52 38l22-8c13.07-4.4 22-16.08 22-30v-80", in: &ctx, color: color)

        case "mic-outline", "mic":
            strokePath("M192 448h128M384 208v32c0 70.4-57.6 128-128 128h0c-70.4 0-128-57.6-128-128v-32M256 368v80", in: &ctx, color: color)
            roundedRect(x: 192, y: 64, w: 128, h: 240, rx: 64, in: &ctx, color: color)

        case "heart-outline", "heart":
            strokePath("M352.92 80C288 80 256 144 256 144s-32-64-96.92-64c-52.76 0-94.54 44.14-95.08 96.81-1.1 109.33 86.73 187.08 183 252.42a16 16 0 0018 0c96.26-65.34 184.09-143.09 183-252.42-.54-52.67-42.32-96.81-95.08-96.81z", in: &ctx, color: color)

        case "timer-outline", "timer":
            strokePath("M112.91 128A191.85 191.85 0 0064 254c-1.18 106.35 85.65 193.8 192 194 106.2.2 192-85.83 192-192 0-104.54-83.55-189.61-187.5-192a4.36 4.36 0 00-4.5 4.37V152", in: &ctx, color: color)
            fillPath("M233.38 278.63l-79-113a8.13 8.13 0 0111.32-11.32l113 79a32.5 32.5 0 01-37.25 53.26 33.21 33.21 0 01-8.07-7.94z", in: &ctx, color: color)

        case "speedometer-outline":
            strokePath("M326.1 231.9l-47.5 75.5a31 31 0 01-7 7 30.11 30.11 0 01-35-49l75.5-47.5a10.23 10.23 0 0111.7 0 10.06 10.06 0 012.3 14z", in: &ctx, color: color)
            strokePath("M256 64C132.3 64 32 164.2 32 287.9A223.18 223.18 0 0088.3 436.4c1.1 1.2 2.1 2.4 3.2 3.5a25.19 25.19 0 0037.1-.1 173.13 173.13 0 01254.8 0 25.19 25.19 0 0037.1.1l3.2-3.5A223.18 223.18 0 00480 287.9C480 164.2 379.7 64 256 64z", in: &ctx, color: color)
            line(256, 128, 256, 160, in: &ctx, color: color)
            line(416, 288, 384, 288, in: &ctx, color: color)
            line(128, 288, 96, 288, in: &ctx, color: color)

        case "moon-outline":
            strokePath("M160 136c0-30.62 4.51-61.61 16-88C99.57 81.27 48 159.32 48 248c0 119.29 96.71 216 216 216 88.68 0 166.73-51.57 200-128-26.39 11.49-57.38 16-88 16-119.29 0-216-96.71-216-216z", in: &ctx, color: color)

        case "sunny-outline":
            circle(cx: 256, cy: 256, r: 80, in: &ctx, strokeColor: color)
            line(256, 48, 256, 96, in: &ctx, color: color)
            line(256, 416, 256, 464, in: &ctx, color: color)
            line(403.08, 108.92, 369.14, 142.86, in: &ctx, color: color)
            line(142.86, 369.14, 108.92, 403.08, in: &ctx, color: color)
            line(464, 256, 416, 256, in: &ctx, color: color)
            line(96, 256, 48, 256, in: &ctx, color: color)
            line(403.08, 403.08, 369.14, 369.14, in: &ctx, color: color)
            line(142.86, 142.86, 108.92, 108.92, in: &ctx, color: color)

        case "rocket-outline":
            strokePath("M461.81 53.81a4.4 4.4 0 00-3.3-3.39c-54.38-13.3-180 34.09-248.13 102.17a294.9 294.9 0 00-33.09 39.08c-21-1.9-42-.3-59.88 7.5-50.49 22.2-65.18 80.18-69.28 105.07a9 9 0 009.8 10.4l81.07-8.9a180.29 180.29 0 001.1 18.3 18.15 18.15 0 005.3 11.09l31.39 31.39a18.15 18.15 0 0011.1 5.3 179.91 179.91 0 0018.19 1.1l-8.89 81a9 9 0 0010.39 9.79c24.9-4 83-18.69 105.07-69.17 7.8-17.9 9.4-38.79 7.6-59.69a293.91 293.91 0 0039.19-33.09c68.38-68 115.47-190.86 102.37-247.95z", in: &ctx, color: color)
            circle(cx: 336, cy: 176, r: 24, in: &ctx, fill: color)

        case "shield-checkmark-outline":
            strokePath("M463.1 112.37C373.68 96.33 336.71 84.45 256 48c-80.71 36.45-117.68 48.33-207.1 64.37C32.7 369.13 240.58 457.79 256 464c15.42-6.21 223.3-94.87 207.1-351.63z", in: &ctx, color: color)
            strokePath("M336 176L225.2 304 176 255.8", in: &ctx, color: color)

        case "phone-portrait-outline":
            roundedRect(x: 128, y: 16, w: 256, h: 480, rx: 48, in: &ctx, color: color)
            strokePath("M176 16h24a8 8 0 018 8h0a16 16 0 0016 16h64a16 16 0 0016-16h0a8 8 0 018-8h24", in: &ctx, color: color)

        case "options-outline":
            line(368, 128, 448, 128, in: &ctx, color: color)
            line(64, 128, 304, 128, in: &ctx, color: color)
            line(368, 384, 448, 384, in: &ctx, color: color)
            line(64, 384, 304, 384, in: &ctx, color: color)
            line(208, 256, 448, 256, in: &ctx, color: color)
            line(64, 256, 144, 256, in: &ctx, color: color)
            circle(cx: 336, cy: 128, r: 32, in: &ctx, strokeColor: color)
            circle(cx: 176, cy: 256, r: 32, in: &ctx, strokeColor: color)
            circle(cx: 336, cy: 384, r: 32, in: &ctx, strokeColor: color)

        case "flash-outline":
            strokePath("M315.27 33L96 304h128l-31.51 173.23a2.36 2.36 0 002.33 2.77h0a2.36 2.36 0 001.89-.95L416 208H288l31.66-173.25a2.45 2.45 0 00-2.44-2.75h0a2.42 2.42 0 00-1.95 1z", in: &ctx, color: color)

        case "checkmark-circle-outline":
            circle(cx: 256, cy: 256, r: 192, in: &ctx, strokeColor: color)
            strokePath("M352 176L217.6 336 160 272", in: &ctx, color: color)

        default: // "sparkles-outline", "sparkles", fallback
            strokePath("M259.92 262.91L216.4 149.77a9 9 0 00-16.8 0l-43.52 113.14a9 9 0 01-5.17 5.17L37.77 311.6a9 9 0 000 16.8l113.14 43.52a9 9 0 015.17 5.17l43.52 113.14a9 9 0 0016.8 0l43.52-113.14a9 9 0 015.17-5.17l113.14-43.52a9 9 0 000-16.8l-113.14-43.52a9 9 0 01-5.17-5.17z", in: &ctx, color: color)
            strokePath("M108 68L88 16 68 68 16 88l52 20 20 52 20-52 52-20-52-20z", in: &ctx, color: color, width: 28)
            strokePath("M426.67 117.33L400 48l-26.67 69.33L304 144l69.33 26.67L400 240l26.67-69.33L496 144l-69.33-26.67z", in: &ctx, color: color, width: 28)
        }
    }
}

/// Legacy compatibility symbol mapper preserved for existing callers; UI renders `SettingsIoniconView`.
public enum SettingsIoniconsMapper {
    public static func sfSymbolName(for ionicon: String) -> String {
        switch ionicon {
        case "locate-outline": return "scope"
        case "cloud-upload-outline": return "icloud.and.arrow.up"
        case "bookmark-outline": return "bookmark"
        case "globe-outline": return "globe"
        case "grid-outline": return "square.grid.2x2"
        case "car-outline": return "car"
        case "language-outline": return "character.bubble"
        case "headset-outline": return "headphones"
        case "search-outline": return "magnifyingglass"
        case "book-outline": return "book"
        case "repeat-outline": return "repeat"
        case "leaf-outline": return "leaf"
        case "flower-outline": return "sparkles"
        case "text-outline": return "text.alignleft"
        case "color-palette-outline": return "paintpalette"
        case "tablet-landscape-outline": return "ipad.landscape"
        case "download-outline": return "arrow.down.circle"
        case "list-outline": return "list.bullet"
        case "sparkles-outline", "sparkles": return "sparkles"
        case "musical-notes-outline", "musical-notes": return "music.note.list"
        case "mic-outline", "mic": return "mic"
        case "heart-outline", "heart": return "heart"
        case "timer-outline", "timer": return "timer"
        case "speedometer-outline": return "speedometer"
        case "share-outline", "share-social-outline": return "square.and.arrow.up"
        case "moon-outline": return "moon"
        case "sunny-outline": return "sun.max"
        case "layers-outline": return "square.3.layers.3d"
        case "rocket-outline": return "paperplane"
        case "shield-checkmark-outline": return "checkmark.shield"
        case "phone-portrait-outline": return "iphone"
        case "options-outline": return "slider.horizontal.3"
        case "flash-outline": return "bolt"
        case "checkmark-circle-outline": return "checkmark.circle"
        default: return "sparkles"
        }
    }
}
