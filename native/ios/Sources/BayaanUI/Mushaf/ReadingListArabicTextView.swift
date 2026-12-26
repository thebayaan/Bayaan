import BayaanCoreModels
import CoreGraphics
import CoreText
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Continuous CoreText Digital Khatt Reading List Verse (`SkiaVerseText.tsx` 1:1)

struct ReadingListArabicWord: Equatable {
    let text: String
    let isKaraoke: Bool
    let tajweedSpans: [LineTajweedSpanModel]
    let allahSpans: [AllahNameSpanModel]
    var rewayahMark: ReadingListRewayahMark? = nil
}

struct ReadingListArabicTextView: View {
    let words: [ReadingListArabicWord]
    let ayahMedallionText: String?
    let fontFilename: String
    let fontSize: CGFloat
    let availableWidth: CGFloat
    let isCentered: Bool
    let textColor: Color
    let karaokeFillColor: Color
    let divineNameColor: Color
    let isDark: Bool
    let tajweedEnabled: Bool
    let highlightDivineNames: Bool
    let arabicTextWeight: MushafTextWeight
    /// VoiceOver's name for what a long press does.
    var accessibilityActionName: String? = nil
    let onTap: () -> Void
    let onLongPress: (() -> Void)?

    var body: some View {
        #if os(iOS)
        let model = ReadingListArabicRenderModel(
            words: words,
            ayahMedallionText: ayahMedallionText,
            fontFilename: fontFilename,
            fontSize: fontSize,
            availableWidth: max(80, availableWidth),
            isCentered: isCentered,
            textColor: UIColor(textColor),
            karaokeFillColor: UIColor(karaokeFillColor),
            divineNameColor: UIColor(divineNameColor),
            isDark: isDark,
            tajweedEnabled: tajweedEnabled,
            highlightDivineNames: highlightDivineNames,
            arabicTextWeight: arabicTextWeight
        )
        let measuredH = ReadingListArabicLayoutEngine.measureHeight(for: model)
        ReadingListArabicCanvasRepresentable(
            model: model,
            accessibilityActionName: accessibilityActionName,
            onTap: onTap,
            onLongPress: onLongPress
        )
        .frame(width: model.availableWidth, height: measuredH)
        #else
        let joined = VerseByVerseView.joinedArabicVerseText(
            words: words.map(\.text),
            ayahMedallionText: ayahMedallionText
        )
        Text(joined)
            .font(MushafFontLoader.shared.arabicReadingFont(size: fontSize))
            .foregroundStyle(textColor)
            .multilineTextAlignment(isCentered ? .center : .trailing)
            .environment(\.layoutDirection, .rightToLeft)
            .frame(maxWidth: .infinity, alignment: isCentered ? .center : .trailing)
        #endif
    }
}

#if os(iOS)
struct ReadingListArabicRenderModel: Equatable {
    let words: [ReadingListArabicWord]
    let ayahMedallionText: String?
    let fontFilename: String
    let fontSize: CGFloat
    let availableWidth: CGFloat
    let isCentered: Bool
    let textColor: UIColor
    let karaokeFillColor: UIColor
    let divineNameColor: UIColor
    let isDark: Bool
    let tajweedEnabled: Bool
    let highlightDivineNames: Bool
    let arabicTextWeight: MushafTextWeight

    var strokeWidth: CGFloat {
        arabicTextWeight.strokeWidth(fontSize: fontSize)
    }
}

struct ReadingListArabicLayoutResult {
    let ctFont: CTFont
    let ascent: CGFloat
    let descent: CGFloat
    let lineHeight: CGFloat
    let yOffset: CGFloat
    let lines: [(line: CTLine, range: CFRange, xOrigin: CGFloat, baselineY: CGFloat)]
    let wordRanges: [(range: NSRange, word: ReadingListArabicWord)]
    let totalHeight: CGFloat
}

enum ReadingListArabicLayoutEngine {
    static func resolveFont(filename: String, size: CGFloat) -> CTFont {
        let resolver = BayaanAssetResolver.shared
        return resolver.ctFont(filename: filename, size: size)
            ?? resolver.ctFont(filename: "DigitalKhattQuranicV1.otf", size: size)
            ?? resolver.ctFont(filename: "DigitalKhattFont.otf", size: size)
            ?? CTFontCreateWithName("GeezaPro" as CFString, size, nil)
    }

    static func buildAttributedString(
        for model: ReadingListArabicRenderModel,
        ctFont: CTFont
    ) -> (NSAttributedString, [(range: NSRange, word: ReadingListArabicWord)]) {
        let result = NSMutableAttributedString()
        var wordRanges: [(range: NSRange, word: ReadingListArabicWord)] = []
        wordRanges.reserveCapacity(model.words.count)

        let para = NSMutableParagraphStyle()
        para.baseWritingDirection = .rightToLeft
        para.alignment = model.isCentered ? .center : .right

        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: ctFont,
            .foregroundColor: model.textColor,
            .paragraphStyle: para,
        ]
        let spaceAttr = NSAttributedString(string: " ", attributes: baseAttrs)

        for (idx, word) in model.words.enumerated() {
            if idx > 0 {
                result.append(spaceAttr)
            }
            let startUTF16 = result.length
            let wordAttr = NSMutableAttributedString(string: word.text, attributes: baseAttrs)
            let scalars = word.text.unicodeScalars
            let totalScalars = scalars.count

            if model.tajweedEnabled && !word.tajweedSpans.isEmpty {
                for span in word.tajweedSpans {
                    let s = max(0, min(Int(span.startChar), totalScalars))
                    let e = max(s, min(Int(span.endChar), totalScalars))
                    guard e > s else { continue }
                    let sIdx = scalars.index(scalars.startIndex, offsetBy: s)
                    let eIdx = scalars.index(scalars.startIndex, offsetBy: e)
                    let nsRange = NSRange(sIdx..<eIdx, in: word.text)
                    let color = TajweedRule.fromRuleKey(span.ruleKey)?.color(isDarkMode: model.isDark)
                        ?? Color(argb: span.colorArgb)
                    wordAttr.addAttribute(.foregroundColor, value: UIColor(color), range: nsRange)
                }
            }

            if let mark = word.rewayahMark {
                let silah = UIColor(Color(argb: mark.silahArgb))
                for range in mark.silah {
                    guard let nsRange = ReadingListRewayahMarks.utf16Range(range, in: word.text) else { continue }
                    wordAttr.addAttribute(.foregroundColor, value: silah, range: nsRange)
                }
            }

            if model.highlightDivineNames && !word.allahSpans.isEmpty {
                for span in word.allahSpans {
                    let s = max(0, min(Int(span.startChar), totalScalars))
                    let e = max(s, min(Int(span.endChar), totalScalars))
                    guard e > s else { continue }
                    let sIdx = scalars.index(scalars.startIndex, offsetBy: s)
                    let eIdx = scalars.index(scalars.startIndex, offsetBy: e)
                    let nsRange = NSRange(sIdx..<eIdx, in: word.text)
                    wordAttr.addAttribute(.foregroundColor, value: model.divineNameColor, range: nsRange)
                }
            }

            result.append(wordAttr)
            let range = NSRange(location: startUTF16, length: wordAttr.length)
            wordRanges.append((range: range, word: word))
        }

        if let medallion = model.ayahMedallionText, !medallion.isEmpty {
            if result.length > 0 {
                result.append(NSAttributedString(string: VerseByVerseView.ayahMedallionJoiner, attributes: baseAttrs))
            }
            result.append(NSAttributedString(string: medallion, attributes: baseAttrs))
        }

        return (result, wordRanges)
    }

    static func layout(for model: ReadingListArabicRenderModel) -> ReadingListArabicLayoutResult {
        let ctFont = resolveFont(filename: model.fontFilename, size: model.fontSize)
        let ascent = CTFontGetAscent(ctFont)
        let descent = CTFontGetDescent(ctFont)
        let lineHeight = max(1, ascent + descent)
        let gap = CTFontGetLeading(ctFont)
        let yOffset = ceil(model.strokeWidth)

        let (attr, wordRanges) = buildAttributedString(for: model, ctFont: ctFont)
        let totalLen = attr.length
        guard totalLen > 0 else {
            return ReadingListArabicLayoutResult(
                ctFont: ctFont,
                ascent: ascent,
                descent: descent,
                lineHeight: lineHeight,
                yOffset: yOffset,
                lines: [],
                wordRanges: [],
                totalHeight: lineHeight + yOffset * 2
            )
        }

        let typesetter = CTTypesetterCreateWithAttributedString(attr)
        let maxW = Double(max(40, model.availableWidth))
        var lines: [(line: CTLine, range: CFRange, xOrigin: CGFloat, baselineY: CGFloat)] = []
        var startIdx: CFIndex = 0
        var lineIndex = 0
        let hasMedallion = model.ayahMedallionText?.isEmpty == false
        let lastWordRange = wordRanges.last?.range

        while startIdx < totalLen {
            let count = CTTypesetterSuggestLineBreak(typesetter, startIdx, maxW)
            var safeCount = max(1, count)
            // Defense-in-depth: never strand the ayah-end medallion alone on a trailing line
            // without the preceding word, even if CoreText suggests a break before `U+06DD`.
            if hasMedallion,
               let lastWordRange,
               startIdx + safeCount < totalLen,
               startIdx + safeCount >= lastWordRange.location + lastWordRange.length,
               lastWordRange.location > startIdx
            {
                safeCount = lastWordRange.location - startIdx
            }
            let range = CFRangeMake(startIdx, safeCount)
            let line = CTTypesetterCreateLine(typesetter, range)
            let xOrigin = CGFloat(CTLineGetPenOffsetForFlush(line, model.isCentered ? 0.5 : 1.0, Double(model.availableWidth)))
            let baselineY = yOffset + ReadingListLineSpacing.lineTop(lineIndex, height: lineHeight, gap: gap) + ascent
            lines.append((line: line, range: range, xOrigin: xOrigin, baselineY: baselineY))
            startIdx += safeCount
            lineIndex += 1
        }

        let totalHeight = ReadingListLineSpacing.textHeight(lines: lines.count, height: lineHeight, gap: gap) + yOffset * 2
        return ReadingListArabicLayoutResult(
            ctFont: ctFont,
            ascent: ascent,
            descent: descent,
            lineHeight: lineHeight,
            yOffset: yOffset,
            lines: lines,
            wordRanges: wordRanges,
            totalHeight: totalHeight
        )
    }

    static func measureHeight(for model: ReadingListArabicRenderModel) -> CGFloat {
        layout(for: model).totalHeight
    }
}

private struct ReadingListArabicCanvasRepresentable: UIViewRepresentable {
    let model: ReadingListArabicRenderModel
    let accessibilityActionName: String?
    let onTap: () -> Void
    let onLongPress: (() -> Void)?

    func makeUIView(context: Context) -> ReadingListArabicCanvasUIView {
        let view = ReadingListArabicCanvasUIView()
        view.isOpaque = false
        view.backgroundColor = .clear
        view.contentMode = .redraw
        view.onTap = onTap
        view.onLongPress = onLongPress
        view.accessibilityActionName = accessibilityActionName
        view.model = model
        return view
    }

    func updateUIView(_ uiView: ReadingListArabicCanvasUIView, context: Context) {
        uiView.onTap = onTap
        uiView.onLongPress = onLongPress
        uiView.accessibilityActionName = accessibilityActionName
        if uiView.model != model {
            uiView.model = model
        }
    }
}

private final class ReadingListArabicCanvasUIView: UIView {
    var model: ReadingListArabicRenderModel? {
        didSet {
            cachedLayout = nil
            setNeedsDisplay()
            describeForAccessibility()
        }
    }
    var onTap: (() -> Void)?
    var onLongPress: (() -> Void)?
    var accessibilityActionName: String? {
        didSet {
            if accessibilityActionName != oldValue { offerAccessibilityAction() }
        }
    }

    private var cachedLayout: ReadingListArabicLayoutResult?

    override init(frame: CGRect) {
        super.init(frame: frame)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.cancelsTouchesInView = false
        addGestureRecognizer(tap)

        let lp = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        lp.minimumPressDuration = 0.40
        lp.cancelsTouchesInView = true
        addGestureRecognizer(lp)

        // The glyphs are drawn, so VoiceOver has nothing to read unless the view says it.
        isAccessibilityElement = true
        accessibilityTraits = .staticText
    }

    private func describeForAccessibility() {
        let text = model?.words.map(\.text).joined(separator: " ") ?? ""
        accessibilityAttributedLabel = NSAttributedString(
            string: text,
            attributes: [.accessibilitySpeechLanguage: "ar"]
        )
    }

    private func offerAccessibilityAction() {
        accessibilityCustomActions = accessibilityActionName.map { name in
            [UIAccessibilityCustomAction(name: name) { [weak self] _ in
                self?.onLongPress?()
                return self != nil
            }]
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func resolvedLayout() -> ReadingListArabicLayoutResult? {
        if let cachedLayout { return cachedLayout }
        guard let model else { return nil }
        let built = ReadingListArabicLayoutEngine.layout(for: model)
        cachedLayout = built
        return built
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        onTap?()
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        onLongPress?()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(),
              let model,
              let layout = resolvedLayout()
        else { return }

        ctx.clear(rect)

        // 1. Behind the glyphs: the words that differ from Hafs, then the karaoke active word.
        for wr in layout.wordRanges {
            guard let mark = wr.word.rewayahMark, let tint = mark.tint,
                  let inWord = ReadingListRewayahMarks.utf16Range(tint, in: wr.word.text)
            else { continue }
            let range = NSRange(location: wr.range.location + inWord.location, length: inWord.length)
            fillBehind(range, color: UIColor(Color(argb: mark.tintArgb)), layout: layout, in: ctx)
        }
        for wr in layout.wordRanges where wr.word.isKaraoke {
            fillBehind(wr.range, color: model.karaokeFillColor, layout: layout, in: ctx)
        }

        // 2. Continuous RTL Digital Khatt text lines (in Y-flipped local context)
        for entry in layout.lines {
            ctx.saveGState()
            ctx.translateBy(x: entry.xOrigin, y: entry.baselineY)
            ctx.scaleBy(x: 1.0, y: -1.0)
            drawReadingListLine(entry.line, in: ctx, strokeWidth: model.strokeWidth, textColor: model.textColor)
            ctx.restoreGState()
        }
    }

    /// A rounded band behind `range` on each line it is on.
    private func fillBehind(
        _ range: NSRange,
        color: UIColor,
        layout: ReadingListArabicLayoutResult,
        in ctx: CGContext
    ) {
        for entry in layout.lines {
            let lStart = entry.range.location
            let lEnd = entry.range.location + entry.range.length
            let interStart = max(range.location, lStart)
            let interEnd = min(range.location + range.length, lEnd)
            guard interEnd > interStart else { continue }
            let x1 = entry.xOrigin + CTLineGetOffsetForStringIndex(entry.line, interStart, nil)
            let x2 = entry.xOrigin + CTLineGetOffsetForStringIndex(entry.line, interEnd, nil)
            let bandTop = entry.baselineY - layout.ascent
            let band = CGRect(x: min(x1, x2), y: bandTop, width: max(4, abs(x2 - x1)), height: layout.lineHeight)
            ctx.saveGState()
            ctx.setFillColor(color.cgColor)
            ctx.addPath(UIBezierPath(roundedRect: band, cornerRadius: 4).cgPath)
            ctx.fillPath()
            ctx.restoreGState()
        }
    }
}

/// Draws a line at the context's origin, each run outlined in its own colour: `CTLineDraw` takes only
/// the fill from the text, and would outline every glyph in the context's stroke colour.
func drawReadingListLine(_ line: CTLine, in ctx: CGContext, strokeWidth: CGFloat, textColor: UIColor) {
    ctx.textMatrix = .identity
    guard strokeWidth > 0 else {
        ctx.setTextDrawingMode(.fill)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        return
    }
    ctx.setLineWidth(strokeWidth)
    ctx.setLineJoin(.round)
    ctx.setTextDrawingMode(.fillStroke)
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let attributes = CTRunGetAttributes(run) as NSDictionary
        let ink = attributes.object(forKey: NSAttributedString.Key.foregroundColor.rawValue) as? UIColor ?? textColor
        ctx.setFillColor(ink.cgColor)
        ctx.setStrokeColor(ink.cgColor)
        ctx.textPosition = .zero
        CTRunDraw(run, ctx, CFRange(location: 0, length: 0))
    }
}
#endif
