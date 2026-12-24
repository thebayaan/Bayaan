import CoreGraphics
import CoreText
import SwiftUI

#if os(iOS)
import UIKit
#endif

let defaultVerseModeBasmallah = "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ"

// MARK: - Calligraphic `basm=1` Reading List Basmala (`BasmalaHeader.tsx` 1:1)

/// Colour of a part of the basmala, in Unicode scalar offsets. Later ones are drawn over earlier ones.
typealias ReadingBasmalaInk = (range: Range<Int>, ink: Color)

struct ReadingBasmalaHeaderView: View {
    let text: String
    let fontFilename: String
    let fontSize: CGFloat
    let width: CGFloat
    let textColor: Color
    let inks: [ReadingBasmalaInk]
    let arabicTextWeight: MushafTextWeight
    let useBasmFeature: Bool

    private var strokeWidth: CGFloat {
        arabicTextWeight.strokeWidth(fontSize: fontSize)
    }

    private var computedHeight: CGFloat {
        #if os(iOS)
        let ctFont = ReadingListArabicLayoutEngine.resolveFont(filename: fontFilename, size: fontSize)
        return max(24, ceil(CTFontGetAscent(ctFont) + CTFontGetDescent(ctFont)))
        #else
        return max(28, fontSize * 1.6)
        #endif
    }

    var body: some View {
        #if os(iOS)
        ReadingBasmalaCanvasRepresentable(
            text: text,
            fontFilename: fontFilename,
            fontSize: fontSize,
            textColor: UIColor(textColor),
            inks: inks.map { (range: $0.range, ink: UIColor($0.ink)) },
            strokeWidth: strokeWidth,
            useBasmFeature: useBasmFeature
        )
        .frame(width: width, height: computedHeight)
        #else
        Text(text)
            .font(MushafFontLoader.shared.arabicReadingFont(size: fontSize))
            .foregroundStyle(textColor)
            .multilineTextAlignment(.center)
            .frame(width: width)
        #endif
    }
}

#if os(iOS)
private struct ReadingBasmalaCanvasRepresentable: UIViewRepresentable {
    let text: String
    let fontFilename: String
    let fontSize: CGFloat
    let textColor: UIColor
    let inks: [(range: Range<Int>, ink: UIColor)]
    let strokeWidth: CGFloat
    let useBasmFeature: Bool

    func makeUIView(context: Context) -> ReadingBasmalaCanvasUIView {
        let view = ReadingBasmalaCanvasUIView()
        view.isOpaque = false
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.contentMode = .redraw
        view.isAccessibilityElement = true
        view.accessibilityTraits = .staticText
        return view
    }

    func updateUIView(_ uiView: ReadingBasmalaCanvasUIView, context: Context) {
        uiView.accessibilityAttributedLabel = NSAttributedString(
            string: text,
            attributes: [.accessibilitySpeechLanguage: "ar"]
        )
        uiView.configure(
            text: text,
            fontFilename: fontFilename,
            fontSize: fontSize,
            textColor: textColor,
            inks: inks,
            strokeWidth: strokeWidth,
            useBasmFeature: useBasmFeature
        )
    }
}

private final class ReadingBasmalaCanvasUIView: UIView {
    private var text: String = defaultVerseModeBasmallah
    private var fontFilename: String = "DigitalKhattQuranicV1.otf"
    private var fontSize: CGFloat = 26
    private var textColor: UIColor = .label
    private var inks: [(range: Range<Int>, ink: UIColor)] = []
    private var strokeWidth: CGFloat = 0
    private var useBasmFeature: Bool = true

    func configure(
        text: String,
        fontFilename: String,
        fontSize: CGFloat,
        textColor: UIColor,
        inks: [(range: Range<Int>, ink: UIColor)],
        strokeWidth: CGFloat,
        useBasmFeature: Bool
    ) {
        self.text = text
        self.fontFilename = fontFilename
        self.fontSize = fontSize
        self.textColor = textColor
        self.inks = inks
        self.strokeWidth = strokeWidth
        self.useBasmFeature = useBasmFeature
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.clear(rect)

        let ctFont = ReadingListArabicLayoutEngine.resolveFont(filename: fontFilename, size: fontSize)
        let asc = CTFontGetAscent(ctFont)
        let desc = CTFontGetDescent(ctFont)
        let baselineY = max(0, (bounds.height - (asc + desc)) * 0.5) + asc
        let centerX = bounds.width * 0.5

        if useBasmFeature,
           DigitalKhattBasmalaGlyphs.isCanonicalHafsBasmala(text),
           let spec = DigitalKhattBasmalaGlyphs.table(for: fontFilename)
        {
            let naturalWidth = spec.totalAdvance * (fontSize / 1000.0)
            let maxWidth = max(1, bounds.width * 0.94)
            let effectiveFontSize = naturalWidth > maxWidth
                ? fontSize * (maxWidth / naturalWidth)
                : fontSize
            if !inks.isEmpty {
                if drawColouredGlyphs(ctx: ctx, fontSize: effectiveFontSize, centerX: centerX, baselineY: baselineY) {
                    return
                }
            } else if DigitalKhattBasmalaGlyphs.draw(
                ctx: ctx,
                fontFilename: fontFilename,
                fontSize: effectiveFontSize,
                centerX: centerX,
                baselineY: baselineY,
                color: textColor.cgColor,
                strokeWidth: strokeWidth
            ) {
                return
            }
        }

        // Clean compact centered Digital Khatt Basmala without CoreText `basm=1`
        // (used on Page 2 / Al-Baqarah matching Mushaf typography, and for non-Hafs spellings where
        // CoreText mishandles Digital Khatt's negative GPOS advances when `basm=1` is enabled).
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.baseWritingDirection = .rightToLeft
        var drawFont = ctFont
        var line = CTLineCreateWithAttributedString(attributedText(font: drawFont, paragraphStyle: para))
        let naturalLineWidth = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let maxLineWidth = max(1, bounds.width * 0.96)
        if naturalLineWidth > maxLineWidth {
            let scaledSize = fontSize * (maxLineWidth / naturalLineWidth)
            drawFont = ReadingListArabicLayoutEngine.resolveFont(filename: fontFilename, size: scaledSize)
            line = CTLineCreateWithAttributedString(attributedText(font: drawFont, paragraphStyle: para))
        }
        let penX = CGFloat(CTLineGetPenOffsetForFlush(line, 0.5, Double(bounds.width)))
        ctx.saveGState()
        ctx.translateBy(x: penX, y: baselineY)
        ctx.scaleBy(x: 1.0, y: -1.0)
        drawReadingListLine(line, in: ctx, strokeWidth: strokeWidth, textColor: textColor)
        ctx.restoreGState()
    }

    private func attributedText(font: CTFont, paragraphStyle: NSParagraphStyle) -> NSAttributedString {
        let attributed = NSMutableAttributedString(
            string: text,
            attributes: [.font: font, .foregroundColor: textColor, .paragraphStyle: paragraphStyle]
        )
        for (range, ink) in inks {
            guard let nsRange = ReadingListRewayahMarks.utf16Range(range, in: text) else { continue }
            attributed.addAttribute(.foregroundColor, value: ink, range: nsRange)
        }
        return attributed
    }

    /// The `basm=1` glyph table with each glyph in its own colour, which `DigitalKhattBasmalaGlyphs.draw`
    /// cannot do. Glyphs of one colour that follow each other are drawn together.
    private func drawColouredGlyphs(
        ctx: CGContext,
        fontSize: CGFloat,
        centerX: CGFloat,
        baselineY: CGFloat
    ) -> Bool {
        guard let spec = DigitalKhattBasmalaGlyphs.table(for: fontFilename),
              let glyphInks = ReadingListBasmala.glyphInks(fontFilename: fontFilename, spans: inks),
              glyphInks.count == spec.glyphs.count,
              let font = BayaanAssetResolver.shared.ctFont(filename: fontFilename, size: fontSize)
        else { return false }
        let scale = fontSize / 1000.0

        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.translateBy(x: centerX - spec.totalAdvance * scale * 0.5, y: baselineY)
        ctx.scaleBy(x: 1.0, y: -1.0)
        if strokeWidth > 0 {
            ctx.setLineWidth(strokeWidth)
            ctx.setLineJoin(.round)
            ctx.setTextDrawingMode(.fillStroke)
        } else {
            ctx.setTextDrawingMode(.fill)
        }
        var start = 0
        while start < spec.glyphs.count {
            var end = start + 1
            while end < spec.glyphs.count, glyphInks[end] == glyphInks[start] { end += 1 }
            var glyphs = spec.glyphs[start..<end].map(\.gid)
            var positions = spec.glyphs[start..<end].map { CGPoint(x: $0.x * scale, y: $0.y * scale) }
            let ink = (glyphInks[start] ?? textColor).cgColor
            ctx.setFillColor(ink)
            ctx.setStrokeColor(ink)
            CTFontDrawGlyphs(font, &glyphs, &positions, glyphs.count, ctx)
            start = end
        }
        ctx.restoreGState()
        return true
    }
}
#endif
