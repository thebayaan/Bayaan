import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Exact Sheet Vector Icons (`Icons.tsx`, Feather, MaterialCommunityIcons)

/// Crisp 24x24 vector glyphs matching `origin/develop` custom `Icons.tsx` SVGs,
/// `Feather` outlines, and `MaterialCommunityIcons` glyphs used across M2/M3 sheets.
public enum BayaanSheetVectorGlyph: Sendable {
    // Custom Bayaan `components/Icons.tsx` SVGs
    case pageQuill
    case stackedVolumes
    case groupedLines
    case breakdown
    case mirrorWaves
    case chainLinks

    // Exact Feather 24x24 outline icons (strokeWidth 2, round cap/join)
    case featherBookmark
    case featherMinusCircle
    case featherXCircle
    case featherBookOpen
    case featherLock
    case featherDownload
    case featherInfo
    case featherMic
    case featherPause
    case featherSave
    case featherChevronLeft
    case featherSettings

    // Exact MaterialCommunityIcons 24x24 filled glyphs
    case mciTranslate
    case mciFileTreeOutline

    /// Whether this vector glyph conveys horizontal directionality (back chevron, leading-bar
    /// grouped lines, leading-trunk hierarchy tree) and should mirror automatically in RTL layouts.
    public var flipsInRTL: Bool {
        switch self {
        case .featherChevronLeft, .groupedLines, .mciFileTreeOutline:
            return true
        case .pageQuill, .stackedVolumes, .breakdown, .mirrorWaves, .chainLinks,
             .featherBookmark, .featherMinusCircle, .featherXCircle, .featherBookOpen,
             .featherLock, .featherDownload, .featherInfo, .featherMic, .featherPause,
             .featherSave, .featherSettings, .mciTranslate:
            return false
        }
    }
}

public struct BayaanSheetVectorIcon: View {
    public let glyph: BayaanSheetVectorGlyph
    public let size: CGFloat
    public let color: Color

    public init(_ glyph: BayaanSheetVectorGlyph, size: CGFloat, color: Color) {
        self.glyph = glyph
        self.size = size
        self.color = color
    }

    public var body: some View {
        Canvas { context, canvasSize in
            let scale = min(canvasSize.width, canvasSize.height) / 24.0
            let dx = (canvasSize.width - 24.0 * scale) * 0.5
            let dy = (canvasSize.height - 24.0 * scale) * 0.5
            context.translateBy(x: dx, y: dy)
            context.scaleBy(x: scale, y: scale)
            draw(glyph: glyph, in: &context)
        }
        .frame(width: size, height: size)
        .flipsForRightToLeftLayoutDirection(glyph.flipsInRTL)
        .accessibilityHidden(true)
    }

    private func draw(glyph: BayaanSheetVectorGlyph, in context: inout GraphicsContext) {
        switch glyph {
        case .pageQuill:
            // Icons.tsx:920-977
            strokeRect(CGRect(x: 3, y: 2, width: 14, height: 20), rx: 1.5, width: 1.3, opacity: 1.0, in: &context)
            strokeLine(from: CGPoint(x: 6, y: 6), to: CGPoint(x: 14, y: 6), width: 0.8, opacity: 0.4, in: &context)
            strokeLine(from: CGPoint(x: 6, y: 8.5), to: CGPoint(x: 14, y: 8.5), width: 0.8, opacity: 0.4, in: &context)
            strokeLine(from: CGPoint(x: 6, y: 11), to: CGPoint(x: 12, y: 11), width: 0.8, opacity: 0.4, in: &context)
            let quillBody = SVGPathParser.parseRaw("M21 2C21 2 18 5 16 9C15 11 14.5 13 14 15L15 15.5C16.5 13.5 18 11 19.5 8C21 5 22 3 21 2Z")
            context.fill(quillBody, with: .color(color.opacity(0.15)))
            context.stroke(quillBody, with: .color(color.opacity(0.15)), style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
            let quillTip = SVGPathParser.parseRaw("M14 15L13 19L15 15.5")
            context.stroke(quillTip, with: .color(color), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))

        case .stackedVolumes:
            // Icons.tsx:885-917
            strokeRect(CGRect(x: 2, y: 4, width: 13, height: 17), rx: 1.5, width: 1.2, opacity: 0.35, in: &context)
            strokeRect(CGRect(x: 5, y: 2.5, width: 13, height: 17), rx: 1.5, width: 1.2, opacity: 0.60, in: &context)
            strokeRect(CGRect(x: 8, y: 1, width: 13, height: 17), rx: 1.5, width: 1.3, opacity: 1.0, in: &context)

        case .groupedLines:
            // Icons.tsx:1868-1925
            fillRect(CGRect(x: 3, y: 2, width: 3, height: 8), rx: 1.5, opacity: 0.15, in: &context)
            strokeLine(from: CGPoint(x: 9, y: 4), to: CGPoint(x: 20, y: 4), width: 1.5, opacity: 1.0, in: &context)
            strokeLine(from: CGPoint(x: 9, y: 8), to: CGPoint(x: 17, y: 8), width: 1.5, opacity: 1.0, in: &context)
            fillRect(CGRect(x: 3, y: 14, width: 3, height: 8), rx: 1.5, opacity: 0.15, in: &context)
            strokeLine(from: CGPoint(x: 9, y: 16), to: CGPoint(x: 20, y: 16), width: 1.5, opacity: 1.0, in: &context)
            strokeLine(from: CGPoint(x: 9, y: 20), to: CGPoint(x: 15, y: 20), width: 1.5, opacity: 1.0, in: &context)

        case .breakdown:
            // Icons.tsx:1927-2038
            strokeRect(CGRect(x: 3, y: 2, width: 18, height: 6), rx: 2, width: 1.4, opacity: 1.0, in: &context)
            strokeLine(from: CGPoint(x: 7, y: 5), to: CGPoint(x: 17, y: 5), width: 1.5, opacity: 1.0, in: &context)
            strokeLine(from: CGPoint(x: 8, y: 8), to: CGPoint(x: 8, y: 11), width: 1.2, opacity: 0.4, cap: .butt, in: &context)
            strokeLine(from: CGPoint(x: 16, y: 8), to: CGPoint(x: 16, y: 11), width: 1.2, opacity: 0.4, cap: .butt, in: &context)
            strokeLine(from: CGPoint(x: 12, y: 8), to: CGPoint(x: 12, y: 11), width: 1.2, opacity: 0.4, cap: .butt, in: &context)
            for x in [2.0, 9.25, 16.5] {
                let r = CGRect(x: x, y: 11, width: 5.5, height: 5)
                fillRect(r, rx: 1.5, opacity: 0.10, in: &context)
                strokeRect(r, rx: 1.5, width: 1.2, opacity: 0.10, in: &context)
            }
            strokeLine(from: CGPoint(x: 3, y: 19), to: CGPoint(x: 6.5, y: 19), width: 1.1, opacity: 0.4, in: &context)
            strokeLine(from: CGPoint(x: 10.25, y: 19), to: CGPoint(x: 13.75, y: 19), width: 1.1, opacity: 0.4, in: &context)
            strokeLine(from: CGPoint(x: 17.5, y: 19), to: CGPoint(x: 21, y: 19), width: 1.1, opacity: 0.4, in: &context)

        case .mirrorWaves:
            // Icons.tsx:980-997
            let left = SVGPathParser.parseRaw("M10 4L4 8L10 12L4 16L10 20")
            let right = SVGPathParser.parseRaw("M14 4L20 8L14 12L20 16L14 20")
            let style = StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round)
            context.stroke(left, with: .color(color), style: style)
            context.stroke(right, with: .color(color), style: style)

        case .chainLinks:
            // Icons.tsx:1503-1525
            strokeLine(from: CGPoint(x: 9, y: 12), to: CGPoint(x: 15, y: 12), width: 1.5, opacity: 1.0, in: &context)
            strokeRect(CGRect(x: 3, y: 8, width: 8, height: 8), rx: 4, width: 1.5, opacity: 1.0, in: &context)
            strokeRect(CGRect(x: 13, y: 8, width: 8, height: 8), rx: 4, width: 1.5, opacity: 1.0, in: &context)

        case .featherBookmark:
            let p = SVGPathParser.parseRaw("M19 21l-7-5-7 5V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2z")
            context.stroke(p, with: .color(color), style: featherStroke)

        case .featherMinusCircle:
            let c = Path(ellipseIn: CGRect(x: 2, y: 2, width: 20, height: 20))
            context.stroke(c, with: .color(color), style: featherStroke)
            strokeLine(from: CGPoint(x: 8, y: 12), to: CGPoint(x: 16, y: 12), width: 2.0, opacity: 1.0, in: &context)

        case .featherXCircle:
            let c = Path(ellipseIn: CGRect(x: 2, y: 2, width: 20, height: 20))
            context.stroke(c, with: .color(color), style: featherStroke)
            strokeLine(from: CGPoint(x: 15, y: 9), to: CGPoint(x: 9, y: 15), width: 2.0, opacity: 1.0, in: &context)
            strokeLine(from: CGPoint(x: 9, y: 9), to: CGPoint(x: 15, y: 15), width: 2.0, opacity: 1.0, in: &context)

        case .featherBookOpen:
            let p1 = SVGPathParser.parseRaw("M2 3h6a4 4 0 0 1 4 4v14a3 3 0 0 0-3-3H2z")
            let p2 = SVGPathParser.parseRaw("M22 3h-6a4 4 0 0 0-4 4v14a3 3 0 0 1 3-3h7z")
            context.stroke(p1, with: .color(color), style: featherStroke)
            context.stroke(p2, with: .color(color), style: featherStroke)

        case .featherLock:
            strokeRect(CGRect(x: 3, y: 11, width: 18, height: 11), rx: 2, width: 2.0, opacity: 1.0, in: &context)
            let shackle = SVGPathParser.parseRaw("M7 11V7a5 5 0 0 1 10 0v4")
            context.stroke(shackle, with: .color(color), style: featherStroke)

        case .featherDownload:
            let tray = SVGPathParser.parseRaw("M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4")
            let chev = SVGPathParser.parseRaw("M7 10l5 5 5-5")
            context.stroke(tray, with: .color(color), style: featherStroke)
            context.stroke(chev, with: .color(color), style: featherStroke)
            strokeLine(from: CGPoint(x: 12, y: 15), to: CGPoint(x: 12, y: 3), width: 2.0, opacity: 1.0, in: &context)

        case .featherInfo:
            let c = Path(ellipseIn: CGRect(x: 2, y: 2, width: 20, height: 20))
            context.stroke(c, with: .color(color), style: featherStroke)
            strokeLine(from: CGPoint(x: 12, y: 16), to: CGPoint(x: 12, y: 12), width: 2.0, opacity: 1.0, in: &context)
            strokeLine(from: CGPoint(x: 12, y: 8), to: CGPoint(x: 12.01, y: 8), width: 2.0, opacity: 1.0, in: &context)

        case .featherMic:
            let capsule = SVGPathParser.parseRaw("M12 1a3 3 0 0 0-3 3v8a3 3 0 0 0 6 0V4a3 3 0 0 0-3-3z")
            let arc = SVGPathParser.parseRaw("M19 10v2a7 7 0 0 1-14 0v-2")
            context.stroke(capsule, with: .color(color), style: featherStroke)
            context.stroke(arc, with: .color(color), style: featherStroke)
            strokeLine(from: CGPoint(x: 12, y: 19), to: CGPoint(x: 12, y: 23), width: 2.0, opacity: 1.0, in: &context)
            strokeLine(from: CGPoint(x: 8, y: 23), to: CGPoint(x: 16, y: 23), width: 2.0, opacity: 1.0, in: &context)

        case .featherPause:
            strokeRect(CGRect(x: 6, y: 4, width: 4, height: 16), rx: 0.5, width: 2.0, opacity: 1.0, in: &context)
            strokeRect(CGRect(x: 14, y: 4, width: 4, height: 16), rx: 0.5, width: 2.0, opacity: 1.0, in: &context)

        case .featherSave:
            let outer = SVGPathParser.parseRaw("M19 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11l5 5v11a2 2 0 0 1-2 2z")
            let bottom = SVGPathParser.parseRaw("M17 21v-8H7v8")
            let top = SVGPathParser.parseRaw("M7 3v5h8")
            context.stroke(outer, with: .color(color), style: featherStroke)
            context.stroke(bottom, with: .color(color), style: featherStroke)
            context.stroke(top, with: .color(color), style: featherStroke)

        case .featherChevronLeft:
            let p = SVGPathParser.parseRaw("M15 18l-6-6 6-6")
            context.stroke(p, with: .color(color), style: featherStroke)

        case .featherSettings:
            let c = Path(ellipseIn: CGRect(x: 9, y: 9, width: 6, height: 6))
            let gear = SVGPathParser.parseRaw("M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1 0 2.83 2 2 0 0 1-2.83 0l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-2 2 2 2 0 0 1-2-2v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83 0 2 2 0 0 1 0-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1-2-2 2 2 0 0 1 2-2h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 0-2.83 2 2 0 0 1 2.83 0l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 2-2 2 2 0 0 1 2 2v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 0 2 2 0 0 1 0 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 2 2 2 2 0 0 1-2 2h-.09a1.65 1.65 0 0 0-1.51 1z")
            context.stroke(c, with: .color(color), style: featherStroke)
            context.stroke(gear, with: .color(color), style: featherStroke)

        case .mciTranslate:
            let p = SVGPathParser.parseRaw("M12.87 15.07l-2.54-2.51.03-.03A17.52 17.52 0 0 0 14.07 6H17V4h-7V2H8v2H1v1.99h11.17C11.5 7.92 10.44 9.75 9 11.35 8.07 10.32 7.3 9.19 6.69 8h-2c.73 1.63 1.73 3.17 2.98 4.56l-5.09 5.02L4 19l5-5 3.11 3.11.76-2.04zM18.5 10h-2L12 22h2l1.12-3h4.75L21 22h2l-4.5-12zm-2.62 7l1.62-4.33L19.12 17h-3.24z")
            context.fill(p, with: .color(color), style: FillStyle(eoFill: true))

        case .mciFileTreeOutline:
            let p = SVGPathParser.parseRaw("M12 13H7v5h5v2H5V10h2v1h5v2M8 4v2H4V4h4m2-2H2v6h8V2m10 9v2h-4v-2h4m2-2h-8v6h8V9m-2 9v2h-4v-2h4m2-2h-8v6h8v-6Z")
            context.fill(p, with: .color(color), style: FillStyle(eoFill: true))
        }
    }

    private var featherStroke: StrokeStyle {
        StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
    }

    private func strokeRect(_ rect: CGRect, rx: CGFloat, width: CGFloat, opacity: Double, in context: inout GraphicsContext) {
        let p = Path(roundedRect: rect, cornerRadius: rx, style: .continuous)
        context.stroke(p, with: .color(color.opacity(opacity)), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private func fillRect(_ rect: CGRect, rx: CGFloat, opacity: Double, in context: inout GraphicsContext) {
        let p = Path(roundedRect: rect, cornerRadius: rx, style: .continuous)
        context.fill(p, with: .color(color.opacity(opacity)))
    }

    private func strokeLine(
        from: CGPoint,
        to: CGPoint,
        width: CGFloat,
        opacity: Double,
        cap: CGLineCap = .round,
        in context: inout GraphicsContext
    ) {
        var p = Path()
        p.move(to: from)
        p.addLine(to: to)
        context.stroke(p, with: .color(color.opacity(opacity)), style: StrokeStyle(lineWidth: width, lineCap: cap, lineJoin: .round))
    }
}
