import BayaanCoreModels
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

#if canImport(UIKit)
import UIKit
#endif
#if canImport(AppKit)
import AppKit
#endif

/// Cross-platform Apple `CoreGraphics` + `CoreText` Share Card renderer backed by
/// [`ShareCardPlanning`] (live Rust `planShareCard` in production and integration tests).
///
/// Works identically on iOS and macOS so unit tests can render and inspect real PNG bytes.
public final class ShareCardRenderer: Sendable {
    public let planner: any ShareCardPlanning

    public init(planner: any ShareCardPlanning) {
        self.planner = planner
    }

    public func renderPlanAndPNG(
        content: ShareCardContent,
        options: ShareCardOptions = ShareCardOptions()
    ) -> (plan: ShareCardPlan, pngData: Data)? {
        let verseWords = Self.splitWords(content.arabicText)
        guard !verseWords.isEmpty else { return nil }

        let refSize = CGFloat(ShareCardMetrics.measureRefSize)
        let arabicMeasureFont = resolveArabicFont(size: refSize, options: options)
        let latinMeasureFont = resolveLatinFont(size: refSize, options: options)

        let verseMeasure = measureWords(verseWords, font: arabicMeasureFont, rtl: true)
        let basmallahTrimmed = content.basmallahText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let basmallahWidth = basmallahTrimmed.isEmpty
            ? Float(0)
            : measureStringWidth(basmallahTrimmed, font: arabicMeasureFont, rtl: true)

        let translationWords: [[String]] = options.showTranslations
            ? content.translations.map { Self.splitWords($0.text) }.filter { !$0.isEmpty }
            : []
        let translationMeasures = translationWords.map { measureWords($0, font: latinMeasureFont, rtl: false) }
        let surahNameWidth = measureStringWidth(
            content.surahName.trimmingCharacters(in: .whitespacesAndNewlines),
            font: latinMeasureFont,
            rtl: false
        )
        let watermarkWidth = options.showWatermark
            ? measureStringWidth(options.watermarkText, font: latinMeasureFont, rtl: false)
            : 0

        let request = ShareCardRequest(
            aspect: options.aspect,
            theme: options.theme,
            surahNumber: content.surahNumber,
            surahName: content.surahName,
            ayahStart: content.ayahStart,
            ayahEnd: content.ayahEnd,
            verse: verseMeasure,
            translations: translationMeasures,
            basmallahWidth: basmallahWidth,
            surahNameWidth: surahNameWidth,
            showWatermark: options.showWatermark,
            watermarkTextWidth: watermarkWidth
        )
        let plan = planner.planCard(request)

        guard let cgImage = renderCGImage(
            plan: plan,
            verseWords: verseWords,
            basmallahText: basmallahTrimmed,
            translationWords: translationWords,
            options: options
        ),
              let pngData = Self.encodePNG(cgImage)
        else {
            return nil
        }
        return (plan, pngData)
    }

    public func renderPNGData(
        content: ShareCardContent,
        options: ShareCardOptions = ShareCardOptions()
    ) -> Data? {
        renderPlanAndPNG(content: content, options: options)?.pngData
    }

    public func renderCGImage(
        content: ShareCardContent,
        options: ShareCardOptions = ShareCardOptions()
    ) -> CGImage? {
        let verseWords = Self.splitWords(content.arabicText)
        guard !verseWords.isEmpty else { return nil }
        let refSize = CGFloat(ShareCardMetrics.measureRefSize)
        let arabicMeasureFont = resolveArabicFont(size: refSize, options: options)
        let latinMeasureFont = resolveLatinFont(size: refSize, options: options)
        let basmallahTrimmed = content.basmallahText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let translationWords: [[String]] = options.showTranslations
            ? content.translations.map { Self.splitWords($0.text) }.filter { !$0.isEmpty }
            : []

        let request = ShareCardRequest(
            aspect: options.aspect,
            theme: options.theme,
            surahNumber: content.surahNumber,
            surahName: content.surahName,
            ayahStart: content.ayahStart,
            ayahEnd: content.ayahEnd,
            verse: measureWords(verseWords, font: arabicMeasureFont, rtl: true),
            translations: translationWords.map { measureWords($0, font: latinMeasureFont, rtl: false) },
            basmallahWidth: basmallahTrimmed.isEmpty ? 0 : measureStringWidth(basmallahTrimmed, font: arabicMeasureFont, rtl: true),
            surahNameWidth: measureStringWidth(content.surahName.trimmingCharacters(in: .whitespacesAndNewlines), font: latinMeasureFont, rtl: false),
            showWatermark: options.showWatermark,
            watermarkTextWidth: options.showWatermark ? measureStringWidth(options.watermarkText, font: latinMeasureFont, rtl: false) : 0
        )
        let plan = planner.planCard(request)
        return renderCGImage(
            plan: plan,
            verseWords: verseWords,
            basmallahText: basmallahTrimmed,
            translationWords: translationWords,
            options: options
        )
    }

    // MARK: - CoreGraphics Drawing

    private func renderCGImage(
        plan: ShareCardPlan,
        verseWords: [String],
        basmallahText: String,
        translationWords: [[String]],
        options: ShareCardOptions
    ) -> CGImage? {
        let scale = (options.outputScale.isFinite && options.outputScale > 0) ? options.outputScale : 1.0
        let pixelW = max(1, Int((Float(plan.width) * scale).rounded()))
        let pixelH = max(1, Int((Float(plan.height) * scale).rounded()))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: pixelW,
            height: pixelH,
            bitsPerComponent: 8,
            bytesPerRow: pixelW * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        // Convert to top-left origin matching ShareCardPlan coordinates.
        ctx.translateBy(x: 0, y: CGFloat(pixelH))
        ctx.scaleBy(x: CGFloat(pixelW) / CGFloat(plan.width), y: -CGFloat(pixelH) / CGFloat(plan.height))
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(false)
        ctx.setShouldSmoothFonts(false)

        let cardW = CGFloat(plan.width)
        let cardH = CGFloat(plan.height)
        drawBackground(ctx, background: plan.background, width: cardW, height: cardH, colorSpace: colorSpace)

        let starburstPath = Self.parseSVGPath(planner.starburstPathData())
        let palette = plan.palette
        let centerX = CGFloat(plan.contentRect.x + plan.contentRect.width * 0.5)

        // 1. Faint backdrop starburst
        if let starburstPath, plan.backdrop.scale > 0 {
            let alpha = min(max(CGFloat(plan.backdropAlpha), 0), 1)
            ctx.saveGState()
            ctx.setFillColor(Self.cgColor(argb: palette.secondaryARGB, alphaOverride: alpha, colorSpace: colorSpace))
            drawStarburst(ctx, path: starburstPath, placement: plan.backdrop)
            ctx.restoreGState()
        }

        // 2. Header citation + divider rule
        let citationFont = resolveLatinFont(size: CGFloat(plan.header.citationFontSize), options: options)
        let secondaryColor = Self.cgColor(argb: palette.secondaryARGB, colorSpace: colorSpace)
        drawLine(
            ctx,
            text: plan.citation,
            rect: plan.header.citationRect,
            font: citationFont,
            color: secondaryColor,
            centerX: centerX,
            rtl: false
        )

        ctx.setFillColor(Self.cgColor(argb: palette.dividerARGB, colorSpace: colorSpace))
        let rule = plan.header.ruleRect
        ctx.fill(CGRect(x: CGFloat(rule.x), y: CGFloat(rule.y), width: CGFloat(rule.width), height: CGFloat(rule.height)))

        // 3. Optional Basmallah
        let primaryTextColor = Self.cgColor(argb: palette.textARGB, colorSpace: colorSpace)
        if let b = plan.basmallah, !basmallahText.isEmpty {
            let basmallahFont = resolveArabicFont(size: CGFloat(b.fontSize), options: options)
            drawLine(
                ctx,
                text: basmallahText,
                rect: b.rect,
                font: basmallahFont,
                color: primaryTextColor,
                centerX: centerX,
                rtl: true
            )
        }

        // 4. Arabic Verse Lines (RTL)
        let verseFont = resolveArabicFont(size: CGFloat(plan.verse.fontSize), options: options)
        drawBlock(
            ctx,
            block: plan.verse,
            words: verseWords,
            font: verseFont,
            color: primaryTextColor,
            centerX: centerX,
            rtl: true
        )

        // 5. Translations
        let translationColor = Self.cgColor(argb: palette.textARGB, alphaOverride: 0.85, colorSpace: colorSpace)
        for (idx, block) in plan.translations.enumerated() {
            guard idx < translationWords.count else { continue }
            let tFont = resolveLatinFont(size: CGFloat(block.fontSize), options: options)
            drawBlock(
                ctx,
                block: block,
                words: translationWords[idx],
                font: tFont,
                color: translationColor,
                centerX: centerX,
                rtl: false
            )
        }

        // 6. Footer watermark
        if let wm = plan.watermark {
            if let starburstPath {
                ctx.saveGState()
                ctx.setFillColor(secondaryColor)
                drawStarburst(ctx, path: starburstPath, placement: wm.icon)
                ctx.restoreGState()
            }
            let wmFont = resolveLatinFont(size: CGFloat(wm.textFontSize), options: options)
            drawLeftAlignedLine(
                ctx,
                text: options.watermarkText,
                rect: wm.textRect,
                font: wmFont,
                color: secondaryColor
            )
        }

        return ctx.makeImage()
    }

    private func drawBackground(
        _ ctx: CGContext,
        background: ShareCardBackground,
        width: CGFloat,
        height: CGFloat,
        colorSpace: CGColorSpace
    ) {
        switch background {
        case let .solid(argb):
            ctx.setFillColor(Self.cgColor(argb: argb, colorSpace: colorSpace))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        case let .linear(fromARGB, toARGB, angleDeg):
            let rad = Double(angleDeg) * .pi / 180.0
            let dx = CGFloat(cos(rad))
            let dy = CGFloat(sin(rad))
            let half = (abs(width * dx) + abs(height * dy)) * 0.5
            let cx = width * 0.5
            let cy = height * 0.5
            let colors = [
                Self.cgColor(argb: fromARGB, colorSpace: colorSpace),
                Self.cgColor(argb: toARGB, colorSpace: colorSpace),
            ] as CFArray
            if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
                ctx.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: cx - dx * half, y: cy - dy * half),
                    end: CGPoint(x: cx + dx * half, y: cy + dy * half),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            } else {
                ctx.setFillColor(Self.cgColor(argb: fromARGB, colorSpace: colorSpace))
                ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            }
        }
    }

    private func drawStarburst(_ ctx: CGContext, path: CGPath, placement: ShareStarburstPlacement) {
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(placement.x), y: CGFloat(placement.y))
        ctx.scaleBy(x: CGFloat(placement.scale), y: CGFloat(placement.scale))
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()
    }

    private func drawBlock(
        _ ctx: CGContext,
        block: ShareTextBlockPlan,
        words: [String],
        font: CTFont,
        color: CGColor,
        centerX: CGFloat,
        rtl: Bool
    ) {
        for (idx, lineBreak) in block.lines.enumerated() {
            let from = max(0, min(lineBreak.start, words.count))
            let to = max(from, min(lineBreak.end, words.count))
            guard to > from else { continue }
            let text = words[from..<to].joined(separator: " ")
            let lineRect = ShareRect(
                x: block.rect.x,
                y: block.rect.y + Float(idx) * block.lineHeight,
                width: block.rect.width,
                height: block.lineHeight
            )
            drawLine(ctx, text: text, rect: lineRect, font: font, color: color, centerX: centerX, rtl: rtl)
        }
    }

    private func drawLine(
        _ ctx: CGContext,
        text: String,
        rect: ShareRect,
        font: CTFont,
        color: CGColor,
        centerX: CGFloat,
        rtl: Bool
    ) {
        let ctLine = makeCTLine(text: text, font: font, color: color, rtl: rtl)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(ctLine, &ascent, &descent, &leading))
        let baselineY = CGFloat(rect.y) + (CGFloat(rect.height) - (ascent + descent)) * 0.5 + ascent
        let drawX = centerX - width * 0.5
        drawCTLine(ctx, line: ctLine, x: drawX, baselineY: baselineY)
    }

    private func drawLeftAlignedLine(
        _ ctx: CGContext,
        text: String,
        rect: ShareRect,
        font: CTFont,
        color: CGColor
    ) {
        let ctLine = makeCTLine(text: text, font: font, color: color, rtl: false)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        _ = CTLineGetTypographicBounds(ctLine, &ascent, &descent, &leading)
        let baselineY = CGFloat(rect.y) + (CGFloat(rect.height) - (ascent + descent)) * 0.5 + ascent
        drawCTLine(ctx, line: ctLine, x: CGFloat(rect.x), baselineY: baselineY)
    }

    private func drawCTLine(_ ctx: CGContext, line: CTLine, x: CGFloat, baselineY: CGFloat) {
        ctx.saveGState()
        // Flip locally around baseline so CoreText glyphs render upright in top-left Y-down context.
        ctx.translateBy(x: x, y: baselineY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    // MARK: - CoreText Measurement & Fonts

    private func makeCTLine(text: String, font: CTFont, color: CGColor?, rtl: Bool) -> CTLine {
        var attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(rawValue: kCTFontAttributeName as String): font,
        ]
        if let color {
            attrs[NSAttributedString.Key(rawValue: kCTForegroundColorAttributeName as String)] = color
        }
        if rtl {
            let dir = NSNumber(value: CTWritingDirection.rightToLeft.rawValue)
            attrs[NSAttributedString.Key(rawValue: kCTWritingDirectionAttributeName as String)] = [dir]
        }
        let attr = NSAttributedString(string: text, attributes: attrs)
        return CTLineCreateWithAttributedString(attr)
    }

    private func measureStringWidth(_ text: String, font: CTFont, rtl: Bool) -> Float {
        guard !text.isEmpty else { return 0 }
        let line = makeCTLine(text: text, font: font, color: nil, rtl: rtl)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
        return Float(max(0, width))
    }

    private func measureWords(_ words: [String], font: CTFont, rtl: Bool) -> ShareTextMeasure {
        let widths = words.map { measureStringWidth($0, font: font, rtl: rtl) }
        let spaceWidth = max(4.0, measureStringWidth(" ", font: font, rtl: rtl))
        return ShareTextMeasure(wordWidths: widths, spaceWidth: spaceWidth)
    }

    private func resolveArabicFont(size: CGFloat, options: ShareCardOptions) -> CTFont {
        if let url = options.arabicFontURL,
           let provider = CGDataProvider(url: url as CFURL),
           let cgFont = CGFont(provider) {
            return CTFontCreateWithGraphicsFont(cgFont, size, nil, nil)
        }
        if let name = options.arabicFontName, !name.isEmpty {
            return CTFontCreateWithName(name as CFString, size, nil)
        }
        return CTFontCreateWithName("GeezaPro" as CFString, size, nil)
    }

    private func resolveLatinFont(size: CGFloat, options: ShareCardOptions) -> CTFont {
        if let name = options.latinFontName, !name.isEmpty {
            return CTFontCreateWithName(name as CFString, size, nil)
        }
        return CTFontCreateUIFontForLanguage(.system, size, nil)
            ?? CTFontCreateWithName("HelveticaNeue" as CFString, size, nil)
    }

    // MARK: - Helpers

    public static func splitWords(_ text: String) -> [String] {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    public static func encodePNG(_ image: CGImage) -> Data? {
        guard let mutable = CFDataCreateMutable(nil, 0),
              let dest = CGImageDestinationCreateWithData(mutable, UTType.png.identifier as CFString, 1, nil)
        else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutable as Data
    }

    public static func cgColor(
        argb: UInt32,
        alphaOverride: CGFloat? = nil,
        colorSpace: CGColorSpace = CGColorSpaceCreateDeviceRGB()
    ) -> CGColor {
        let a = alphaOverride ?? (CGFloat((argb >> 24) & 0xFF) / 255.0)
        let r = CGFloat((argb >> 16) & 0xFF) / 255.0
        let g = CGFloat((argb >> 8) & 0xFF) / 255.0
        let b = CGFloat(argb & 0xFF) / 255.0
        return CGColor(colorSpace: colorSpace, components: [r, g, b, a])
            ?? CGColor(red: r, green: g, blue: b, alpha: a)
    }

    /// Parses SVG path `d` supporting `M`, `H`, `V`, `L`, `Z` commands (used for Bayaan starburst).
    public static func parseSVGPath(_ data: String) -> CGPath? {
        let trimmed = data.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let path = CGMutablePath()
        var current = CGPoint.zero
        var startPoint = CGPoint.zero
        var command: Character = "M"

        let tokens = tokenizeSVG(trimmed)
        var idx = 0

        func nextFloat() -> CGFloat? {
            guard idx < tokens.count, let v = Double(tokens[idx]) else { return nil }
            idx += 1
            return CGFloat(v)
        }

        while idx < tokens.count {
            let token = tokens[idx]
            if token.count == 1, let ch = token.first, ch.isLetter {
                command = ch
                idx += 1
                if command == "Z" || command == "z" {
                    path.closeSubpath()
                    current = startPoint
                }
                continue
            }

            switch command {
            case "M":
                guard let x = nextFloat(), let y = nextFloat() else { return path }
                current = CGPoint(x: x, y: y)
                startPoint = current
                path.move(to: current)
                command = "L"
            case "L":
                guard let x = nextFloat(), let y = nextFloat() else { return path }
                current = CGPoint(x: x, y: y)
                path.addLine(to: current)
            case "H":
                guard let x = nextFloat() else { return path }
                current = CGPoint(x: x, y: current.y)
                path.addLine(to: current)
            case "V":
                guard let y = nextFloat() else { return path }
                current = CGPoint(x: current.x, y: y)
                path.addLine(to: current)
            default:
                idx += 1
            }
        }
        return path
    }

    private static func tokenizeSVG(_ data: String) -> [String] {
        var tokens: [String] = []
        var numberBuffer = ""

        func flushNumber() {
            if !numberBuffer.isEmpty {
                tokens.append(numberBuffer)
                numberBuffer.removeAll(keepingCapacity: true)
            }
        }

        for ch in data {
            if ch.isLetter {
                flushNumber()
                tokens.append(String(ch))
            } else if ch == "," || ch.isWhitespace {
                flushNumber()
            } else if ch == "-" && !numberBuffer.isEmpty {
                flushNumber()
                numberBuffer.append(ch)
            } else {
                numberBuffer.append(ch)
            }
        }
        flushNumber()
        return tokens
    }
}

// MARK: - Inline Share Card Studio Renderer (2-Theme `#f4f3ec`/`#050b10` Dynamic-Height 1080px)

/// Production 1:1 `origin/develop` Share Card Studio renderer (`ShareCardPreview.tsx` +
/// `buildShareCardParagraphs.ts` + Rust `crates/bayaan-hifz/src/share/studio.rs`):
/// - Fixed `1080px` export width (`padding = 60`, `contentWidth = 960`) with dynamic vertical height
/// - Strictly 2 themes matching app light/dark (`#f4f3ec` light / `#050b10` dark), ZERO backdrop starburst
/// - Multi-surah grouped sections with `QuranCommon` (`U+E000`) divider + `SurahNameQCF` (`0.4x`, `.sourceIn` recolor)
/// - Rewayah-aware Basmallah (`basm = 1`, excluded on Surahs 1 & 9)
/// - DigitalKhatt RTL verse runs with `U+06DD` dedup & ayah-adjacent space widening (`100 * (verseFontSize / 1000)`)
/// - Centered non-Hafs rewayah disclosure label above centered Bayaan starburst watermark
/// - Strictly ZERO `PHPhotoLibrary` usage — writes PNG to `<Caches>/bayaan-share.png` for `UIActivityViewController`
public final class StudioShareCardRenderer: Sendable {
    public let engine: any BayaanEngineProtocol

    public init(engine: any BayaanEngineProtocol) {
        self.engine = engine
    }

    public func renderPlanAndCGImage(
        input: StudioShareCardInput,
        options: StudioShareCardRenderOptions
    ) -> (plan: StudioShareCardPlanModel, image: CGImage)? {
        guard !input.verses.isEmpty else { return nil }

        let canvasWidth = (options.canvasWidth.isFinite && options.canvasWidth > 0)
            ? options.canvasWidth
            : StudioShareCardRenderOptions.exportCanvasWidth
        let padding = (60.0 / 1080.0) * canvasWidth
        let contentWidth = max(1, canvasWidth - padding * 2.0)
        let scale = contentWidth / 960.0
        let verseFontSize = max(8, 48.0 * scale)
        let basmFontSize = verseFontSize * 0.85
        let labelFontSize = max(6, 22.0 * scale)

        let resolver = BayaanAssetResolver.shared

        // 1. Measure `quran-common.ttf` U+E000 at 100pt so Rust scales `dividerFontSize` to span exact `contentWidth`
        var dividerGlyphWidthAt100: Float = 0
        if let refDivFont = resolver.ctFont(filename: "quran-common.ttf", size: 100) {
            var ch: UniChar = 0xE000
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(refDivFont, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(refDivFont, .horizontal, &gid, &adv, 1)
                if adv.width > 1 {
                    dividerGlyphWidthAt100 = Float(adv.width)
                }
            }
        }
        let estimatedDividerFontSize: Float = dividerGlyphWidthAt100 > 0
            ? (contentWidth / dividerGlyphWidthAt100) * 100.0
            : verseFontSize * 1.8
        let estimatedNameFontSize = estimatedDividerFontSize * 0.4

        let dividerHeight: Float = {
            if let divFont = resolver.ctFont(filename: "quran-common.ttf", size: CGFloat(estimatedDividerFontSize)) {
                return Float(CTFontGetAscent(divFont) + CTFontGetDescent(divFont))
            }
            return estimatedDividerFontSize
        }()

        let nameHeight: Float = {
            if let qcfFont = resolver.ctFont(filename: "surah-name-qcf.ttf", size: CGFloat(estimatedNameFontSize)) {
                return Float(CTFontGetAscent(qcfFont) + CTFontGetDescent(qcfFont))
            }
            return estimatedNameFontSize
        }()

        let dkFont = resolveDigitalKhattFont(size: CGFloat(verseFontSize), options: options, resolver: resolver)
        let basmBaseFont = resolveDigitalKhattFont(size: CGFloat(basmFontSize), options: options, resolver: resolver)
        let basmFont = Self.fontWithBasmFeature(basmBaseFont)
        let uiLabelFont = resolveUILabelFont(size: CGFloat(labelFontSize), text: options.watermarkText, resolver: resolver)

        // 2. First pass: plan with empty section heights so Rust groups verses & builds exact `verseRuns` and Basmallah text
        let initialMetrics = StudioHostMetricsModel(
            dividerGlyphWidthAt100: dividerGlyphWidthAt100,
            dividerHeight: dividerHeight,
            nameHeight: nameHeight
        )
        let baseRequest = StudioShareCardRequestModel(
            verses: input.verses,
            canvasWidth: canvasWidth,
            isDarkMode: options.isDarkMode,
            showWatermark: options.showWatermark,
            showBasmallah: options.showBasmallah,
            rewayahSlug: input.rewayah.rawValue,
            rewayahShortLabel: input.rewayahShortLabel,
            watermarkText: options.watermarkText,
            metrics: initialMetrics
        )
        let prePlan = planCard(rewayah: input.rewayah, request: baseRequest)

        // 3. Measure exact CoreText paragraph heights for every Rust-grouped section
        let dkAsc = CTFontGetAscent(dkFont)
        let dkDesc = CTFontGetDescent(dkFont)
        let dkLead = CTFontGetLeading(dkFont)
        let resolvedVerseLineHeight = max(CGFloat(verseFontSize) * 1.8, dkAsc + dkDesc + dkLead)
        let basmMeasuredHeight = Float(CTFontGetAscent(basmFont) + CTFontGetDescent(basmFont) + CTFontGetLeading(basmFont))

        var sectionBasmHeights: [Float] = []
        var sectionVerseHeights: [Float] = []
        for section in prePlan.sections {
            sectionBasmHeights.append(section.basmallah != nil ? basmMeasuredHeight : 0)
            let attr = Self.makeVerseAttributedString(
                runs: section.verseRuns,
                fallbackText: section.verseText,
                font: dkFont,
                color: nil
            )
            let lines = Self.typesetLines(attributed: attr, maxWidth: CGFloat(contentWidth))
            let totalH = CGFloat(max(1, lines.count)) * resolvedVerseLineHeight
            sectionVerseHeights.append(Float(totalH))
        }

        let rewayahLabelHeight: Float = {
            guard let labelText = prePlan.rewayahLabel?.text, !labelText.isEmpty else { return 0 }
            let font = resolveUILabelFont(size: CGFloat(labelFontSize), text: labelText, resolver: resolver)
            return Float(CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font) + CGFloat(10 * scale))
        }()

        let (wmWidth, wmHeight): (Float, Float) = {
            guard options.showWatermark else { return (0, 0) }
            let wmText = prePlan.watermark?.text ?? options.watermarkText
            let font = resolveUILabelFont(size: CGFloat(labelFontSize), text: wmText, resolver: resolver)
            let line = Self.makeSingleCTLine(text: wmText, font: font, color: nil, rtl: Self.containsArabic(wmText))
            var a: CGFloat = 0
            var d: CGFloat = 0
            var l: CGFloat = 0
            let w = CGFloat(CTLineGetTypographicBounds(line, &a, &d, &l))
            return (Float(max(0, w)), Float(a + d + l))
        }()

        // 4. Final Rust layout plan using exact CoreText metrics
        var finalRequest = baseRequest
        finalRequest.metrics = StudioHostMetricsModel(
            dividerGlyphWidthAt100: dividerGlyphWidthAt100,
            dividerHeight: dividerHeight,
            nameHeight: nameHeight,
            sectionBasmallahHeights: sectionBasmHeights,
            sectionVerseHeights: sectionVerseHeights,
            sectionVerseMeasures: [],
            rewayahLabelHeight: rewayahLabelHeight,
            watermarkTextWidth: wmWidth,
            watermarkTextHeight: wmHeight
        )
        let plan = planCard(rewayah: input.rewayah, request: finalRequest)

        guard let cgImage = drawStudioPlan(
            plan: plan,
            options: options,
            dkFont: dkFont,
            basmFont: basmFont,
            uiLabelFont: uiLabelFont,
            resolvedVerseLineHeight: resolvedVerseLineHeight,
            resolver: resolver
        ) else {
            return nil
        }
        return (plan, cgImage)
    }

    public func renderPNGData(
        input: StudioShareCardInput,
        options: StudioShareCardRenderOptions
    ) -> Data? {
        guard let result = renderPlanAndCGImage(input: input, options: options) else { return nil }
        return ShareCardRenderer.encodePNG(result.image)
    }

    /// Writes PNG bytes to a unique per-export temporary URL (`bayaan-share-<uuid>.png`)
    /// so repeated/concurrent shares never collide and write failures never return a stale file.
    public static func writePNGToUniqueTempURL(_ pngData: Data) -> URL? {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("bayaan-share-cards", isDirectory: true)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            if let existing = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: .skipsHiddenFiles
            ) {
                let cutoff = Date().addingTimeInterval(-3600)
                for file in existing {
                    let modDate = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                        ?? .distantPast
                    if modDate < cutoff {
                        try? fm.removeItem(at: file)
                    }
                }
            }
            let outputURL = dir.appendingPathComponent("bayaan-share-\(UUID().uuidString.lowercased()).png")
            try pngData.write(to: outputURL, options: .atomic)
            return outputURL
        } catch {
            return nil
        }
    }

    /// Exports an exact `1080px`-wide PNG into a unique per-render temporary file URL for
    /// `UIActivityViewController` sharing. Returns `nil` on render or write failure (zero `PHPhotoLibrary`).
    public func writeExportPNGToCache(
        input: StudioShareCardInput,
        isDarkMode: Bool,
        showBasmallah: Bool,
        showWatermark: Bool,
        watermarkText: String = "made with Bayaan",
        digitalKhattFontFilename: String = "DigitalKhattFont.otf",
        arabicFontURL: URL? = nil
    ) -> URL? {
        let exportOptions = StudioShareCardRenderOptions(
            canvasWidth: StudioShareCardRenderOptions.exportCanvasWidth,
            isDarkMode: isDarkMode,
            showBasmallah: showBasmallah,
            showWatermark: showWatermark,
            watermarkText: watermarkText,
            digitalKhattFontFilename: digitalKhattFontFilename,
            arabicFontURL: arabicFontURL
        )
        guard let pngData = renderPNGData(input: input, options: exportOptions) else { return nil }
        return Self.writePNGToUniqueTempURL(pngData)
    }

    // MARK: - Rust Planner Delegation

    private func planCard(
        rewayah: RewayahId,
        request: StudioShareCardRequestModel
    ) -> StudioShareCardPlanModel {
        engine.planStudioShareCardForRewayah(rewayah: rewayah, request: request)
    }

    // MARK: - CoreGraphics Drawing (1:1 `ShareCardPreview.tsx`)

    private func drawStudioPlan(
        plan: StudioShareCardPlanModel,
        options: StudioShareCardRenderOptions,
        dkFont: CTFont,
        basmFont: CTFont,
        uiLabelFont: CTFont,
        resolvedVerseLineHeight: CGFloat,
        resolver: BayaanAssetResolver
    ) -> CGImage? {
        let pixelW = max(1, Int(plan.width.rounded()))
        let pixelH = max(1, Int(plan.totalHeight.rounded()))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: pixelW,
            height: pixelH,
            bitsPerComponent: 8,
            bytesPerRow: pixelW * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        // Top-left origin matching `StudioShareCardPlanModel` coordinates.
        ctx.translateBy(x: 0, y: CGFloat(pixelH))
        ctx.scaleBy(x: CGFloat(pixelW) / CGFloat(plan.width), y: -CGFloat(pixelH) / CGFloat(plan.totalHeight))
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(false)
        ctx.setShouldSmoothFonts(false)

        let bgColor = ShareCardRenderer.cgColor(argb: plan.colors.background, colorSpace: colorSpace)
        let textColor = ShareCardRenderer.cgColor(argb: plan.colors.text, colorSpace: colorSpace)
        let secondaryColor = ShareCardRenderer.cgColor(argb: plan.colors.secondary, colorSpace: colorSpace)
        let dividerColor = ShareCardRenderer.cgColor(argb: plan.colors.divider, colorSpace: colorSpace)

        // 1. Solid 2-theme background (`#f4f3ec` light / `#050b10` dark — NO backdrop starburst)
        ctx.setFillColor(bgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: CGFloat(plan.width), height: CGFloat(plan.totalHeight)))

        let dkAsc = CTFontGetAscent(dkFont)
        let dkDesc = CTFontGetDescent(dkFont)
        let verseHalfLeading = max(0, (resolvedVerseLineHeight - (dkAsc + dkDesc)) * 0.5)
        let verseBaselineOffset = (dkAsc + verseHalfLeading).rounded()

        // 2. Grouped Surah Sections
        for section in plan.sections {
            let divRect = section.dividerRect
            let centerX = CGFloat(divRect.x + divRect.width * 0.5)
            let divCenterY = CGFloat(divRect.y + divRect.height * 0.5)

            // 2a. Ornamental `QuranCommon` U+E000 divider
            if let divFont = resolver.ctFont(filename: "quran-common.ttf", size: CGFloat(section.dividerFontSize)) {
                var ch: UniChar = 0xE000
                var gid: CGGlyph = 0
                if CTFontGetGlyphsForCharacters(divFont, &ch, &gid, 1), gid != 0 {
                    var adv = CGSize.zero
                    CTFontGetAdvancesForGlyphs(divFont, .horizontal, &gid, &adv, 1)
                    let baselineY = CGFloat(divRect.y) + CTFontGetAscent(divFont)
                    let drawX = CGFloat(divRect.x) + (CGFloat(divRect.width) - adv.width) * 0.5
                    ctx.saveGState()
                    ctx.textMatrix = .identity
                    ctx.setFillColor(dividerColor)
                    ctx.translateBy(x: 0, y: baselineY)
                    ctx.scaleBy(x: 1, y: -1)
                    var g = gid
                    var p = CGPoint(x: drawX, y: 0)
                    CTFontDrawGlyphs(divFont, &g, &p, 1, ctx)
                    ctx.restoreGState()
                }
            } else {
                // Clean hairline fallback when `quran-common.ttf` is not yet extracted (e.g., headless SwiftPM tests)
                ctx.setFillColor(dividerColor)
                ctx.fill(CGRect(x: CGFloat(divRect.x), y: divCenterY - 1, width: CGFloat(divRect.width), height: 2))
            }

            // 2b. `SurahNameQCF` calligraphy glyph centered inside divider, recolored via `.sourceIn`
            if let qcfScalar = section.qcfSurahChar.unicodeScalars.first ?? BayaanSurahHeaderGlyphs.qcfScalar(for: section.surahNumber),
               let nameFont = resolver.ctFont(filename: "surah-name-qcf.ttf", size: CGFloat(section.nameFontSize))
            {
                var ch = UniChar(qcfScalar.value)
                var gid: CGGlyph = 0
                if CTFontGetGlyphsForCharacters(nameFont, &ch, &gid, 1), gid != 0 {
                    var adv = CGSize.zero
                    CTFontGetAdvancesForGlyphs(nameFont, .horizontal, &gid, &adv, 1)
                    let qAsc = CTFontGetAscent(nameFont)
                    let qDesc = CTFontGetDescent(nameFont)
                    let layerRect = CGRect(
                        x: CGFloat(divRect.x),
                        y: CGFloat(divRect.y),
                        width: CGFloat(divRect.width),
                        height: CGFloat(divRect.height)
                    )
                    ctx.saveGState()
                    ctx.beginTransparencyLayer(in: layerRect, auxiliaryInfo: nil)
                    ctx.saveGState()
                    ctx.textMatrix = .identity
                    ctx.translateBy(x: centerX, y: divCenterY)
                    ctx.scaleBy(x: 1, y: -1)
                    var g = gid
                    var p = CGPoint(x: -adv.width * 0.5, y: -(qAsc - qDesc) * 0.5)
                    CTFontDrawGlyphs(nameFont, &g, &p, 1, ctx)
                    ctx.restoreGState()
                    if section.nameRecolorSrcIn {
                        ctx.setBlendMode(.sourceIn)
                        ctx.setFillColor(textColor)
                        ctx.fill(layerRect)
                    }
                    ctx.endTransparencyLayer()
                    ctx.restoreGState()
                }
            } else if let surahName = (try? engine.surah(number: section.surahNumber))?.nameArabic {
                let fallbackFont = CTFontCreateWithName("GeezaPro-Bold" as CFString, CGFloat(section.nameFontSize * 0.65), nil)
                let line = Self.makeSingleCTLine(text: surahName, font: fallbackFont, color: textColor, rtl: true)
                Self.drawCenteredCTLine(ctx, line: line, centerX: centerX, rectY: CGFloat(divRect.y), rectH: CGFloat(divRect.height))
            }

            // 2c. Optional Basmallah (`basm = 1`, excluded on Surahs 1 & 9 by Rust planner)
            if let basm = section.basmallah, !basm.text.isEmpty {
                let basmAsc = CTFontGetAscent(basmFont)
                let basmBaselineY = CGFloat(basm.rect.y) + ceil(basmAsc)
                let drewHarfBuzzBasm = DigitalKhattBasmalaGlyphs.isCanonicalHafsBasmala(basm.text)
                    && Self.drawHarfBuzzBasmala(
                        ctx: ctx,
                        fontFilename: options.digitalKhattFontFilename,
                        fontSize: CGFloat(basm.fontSize),
                        centerX: centerX,
                        baselineY: basmBaselineY,
                        color: textColor,
                        resolver: resolver
                    )
                if !drewHarfBuzzBasm {
                    let line = Self.makeSingleCTLine(text: basm.text, font: basmFont, color: textColor, rtl: true)
                    Self.drawCenteredCTLine(
                        ctx,
                        line: line,
                        centerX: centerX,
                        rectY: CGFloat(basm.rect.y),
                        rectH: CGFloat(basm.rect.height)
                    )
                }
            }

            // 2d. DigitalKhatt RTL verse runs with exact ayah-adjacent space widening
            let verseAttr = Self.makeVerseAttributedString(
                runs: section.verseRuns,
                fallbackText: section.verseText,
                font: dkFont,
                color: textColor
            )
            let verseLines = Self.typesetLines(attributed: verseAttr, maxWidth: CGFloat(section.verseRect.width))
            for (lineIdx, line) in verseLines.enumerated() {
                let penX = CGFloat(section.verseRect.x) + CGFloat(CTLineGetPenOffsetForFlush(line, 0.5, Double(section.verseRect.width)))
                let baselineY = CGFloat(section.verseRect.y) + CGFloat(lineIdx) * resolvedVerseLineHeight + verseBaselineOffset
                Self.drawCTLineAt(ctx, line: line, x: penX, baselineY: baselineY)
            }
        }

        // 3. Non-Hafs Rewayah Disclosure Label (centered directly above watermark)
        if let rewayahPlan = plan.rewayahLabel, !rewayahPlan.text.isEmpty {
            let labelFont = resolveUILabelFont(
                size: CGFloat(rewayahPlan.fontSize),
                text: rewayahPlan.text,
                resolver: resolver
            )
            let isRTL = Self.containsArabic(rewayahPlan.text)
            let line = Self.makeSingleCTLine(text: rewayahPlan.text, font: labelFont, color: secondaryColor, rtl: isRTL)
            Self.drawCenteredCTLine(
                ctx,
                line: line,
                centerX: CGFloat(rewayahPlan.rect.x + rewayahPlan.rect.width * 0.5),
                rectY: CGFloat(rewayahPlan.rect.y),
                rectH: CGFloat(rewayahPlan.rect.height)
            )
        }

        // 4. Centered Bayaan Starburst + "made with Bayaan" Watermark
        if let wm = plan.watermark {
            let svgData = engine.shareStarburstPathData()
            let resolvedPathData = svgData.isEmpty ? ShareCardMetrics.starburstPathData : svgData
            if let starburstPath = ShareCardRenderer.parseSVGPath(resolvedPathData), wm.icon.scale > 0 {
                ctx.saveGState()
                ctx.setFillColor(secondaryColor)
                ctx.translateBy(x: CGFloat(wm.icon.x), y: CGFloat(wm.icon.y))
                ctx.scaleBy(x: CGFloat(wm.icon.scale), y: CGFloat(wm.icon.scale))
                ctx.addPath(starburstPath)
                ctx.fillPath()
                ctx.restoreGState()
            }

            let wmFont = resolveUILabelFont(size: CGFloat(wm.textFontSize), text: wm.text, resolver: resolver)
            let isRTL = Self.containsArabic(wm.text)
            let line = Self.makeSingleCTLine(text: wm.text, font: wmFont, color: secondaryColor, rtl: isRTL)
            var a: CGFloat = 0
            var d: CGFloat = 0
            var l: CGFloat = 0
            _ = CTLineGetTypographicBounds(line, &a, &d, &l)
            let baselineY = CGFloat(wm.textRect.y) + (CGFloat(wm.textRect.height) - (a + d)) * 0.5 + a
            Self.drawCTLineAt(ctx, line: line, x: CGFloat(wm.textRect.x), baselineY: baselineY)
        }

        return ctx.makeImage()
    }

    // MARK: - CoreText Helpers

    private func resolveDigitalKhattFont(
        size: CGFloat,
        options: StudioShareCardRenderOptions,
        resolver: BayaanAssetResolver
    ) -> CTFont {
        if let url = options.arabicFontURL,
           let provider = CGDataProvider(url: url as CFURL),
           let cgFont = CGFont(provider)
        {
            return CTFontCreateWithGraphicsFont(cgFont, size, nil, nil)
        }
        return resolver.ctFont(filename: options.digitalKhattFontFilename, size: size)
            ?? resolver.ctFont(filename: "DigitalKhattFont.otf", size: size)
            ?? resolver.ctFont(filename: "DigitalKhattQuranicV1.otf", size: size)
            ?? CTFontCreateWithName("GeezaPro" as CFString, size, nil)
    }

    private func resolveUILabelFont(
        size: CGFloat,
        text: String,
        resolver: BayaanAssetResolver
    ) -> CTFont {
        if Self.containsArabic(text) {
            return resolver.ctFont(filename: "IBMPlexSansArabic-SemiBold.ttf", size: size)
                ?? CTFontCreateWithName("IBMPlexSansArabic-SemiBold" as CFString, size, nil)
        }
        return resolver.ctFont(filename: "Manrope-SemiBold.ttf", size: size)
            ?? CTFontCreateUIFontForLanguage(.system, size, nil)
            ?? CTFontCreateWithName("HelveticaNeue-Medium" as CFString, size, nil)
    }

    private static func fontWithBasmFeature(_ base: CTFont) -> CTFont {
        let feature: [CFString: Any] = [
            kCTFontOpenTypeFeatureTag: "basm" as CFString,
            kCTFontOpenTypeFeatureValue: NSNumber(value: 1),
        ]
        let desc = CTFontDescriptorCreateWithAttributes(
            [kCTFontFeatureSettingsAttribute: [feature]] as CFDictionary
        )
        return CTFontCreateCopyWithAttributes(base, CTFontGetSize(base), nil, desc)
    }

    private static func drawHarfBuzzBasmala(
        ctx: CGContext,
        fontFilename: String,
        fontSize: CGFloat,
        centerX: CGFloat,
        baselineY: CGFloat,
        color: CGColor,
        resolver: BayaanAssetResolver
    ) -> Bool {
        guard let spec = DigitalKhattBasmalaGlyphs.table(for: fontFilename),
              let ctFont = resolver.ctFont(filename: fontFilename, size: fontSize)
        else {
            return false
        }
        let scale = fontSize / 1000.0
        let totalWidth = spec.totalAdvance * scale
        let startX = centerX - totalWidth * 0.5
        var glyphs = spec.glyphs.map(\.gid)
        var positions = spec.glyphs.map { CGPoint(x: $0.x * scale, y: $0.y * scale) }

        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.translateBy(x: startX, y: baselineY)
        ctx.scaleBy(x: 1.0, y: -1.0)
        ctx.setFillColor(color)
        ctx.setTextDrawingMode(.fill)
        CTFontDrawGlyphs(ctFont, &glyphs, &positions, glyphs.count, ctx)
        ctx.restoreGState()
        return true
    }

    private static func makeVerseAttributedString(
        runs: [StudioVerseTextRunModel],
        fallbackText: String,
        font: CTFont,
        color: CGColor?
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let baseDir = NSNumber(value: CTWritingDirection.rightToLeft.rawValue)

        if runs.isEmpty {
            var attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(rawValue: kCTFontAttributeName as String): font,
                NSAttributedString.Key(rawValue: kCTWritingDirectionAttributeName as String): [baseDir],
            ]
            if let color {
                attrs[NSAttributedString.Key(rawValue: kCTForegroundColorAttributeName as String)] = color
            }
            result.append(NSAttributedString(string: fallbackText, attributes: attrs))
            return result
        }

        for run in runs {
            var attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(rawValue: kCTFontAttributeName as String): font,
                NSAttributedString.Key(rawValue: kCTWritingDirectionAttributeName as String): [baseDir],
            ]
            if let color {
                attrs[NSAttributedString.Key(rawValue: kCTForegroundColorAttributeName as String)] = color
            }
            if run.isAyahSpace && run.letterSpacing > 0 {
                attrs[NSAttributedString.Key(rawValue: kCTKernAttributeName as String)] = NSNumber(value: run.letterSpacing)
            }
            result.append(NSAttributedString(string: run.text, attributes: attrs))
        }
        return result
    }

    private static func typesetLines(attributed: NSAttributedString, maxWidth: CGFloat) -> [CTLine] {
        guard attributed.length > 0 else { return [] }
        let typesetter = CTTypesetterCreateWithAttributedString(attributed)
        var lines: [CTLine] = []
        var idx: CFIndex = 0
        let width = max(40.0, Double(maxWidth))
        while idx < attributed.length {
            let count = max(1, CTTypesetterSuggestLineBreak(typesetter, idx, width))
            lines.append(CTTypesetterCreateLine(typesetter, CFRangeMake(idx, count)))
            idx += count
        }
        return lines
    }

    private static func makeSingleCTLine(text: String, font: CTFont, color: CGColor?, rtl: Bool) -> CTLine {
        var attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(rawValue: kCTFontAttributeName as String): font,
        ]
        if let color {
            attrs[NSAttributedString.Key(rawValue: kCTForegroundColorAttributeName as String)] = color
        }
        if rtl {
            let dir = NSNumber(value: CTWritingDirection.rightToLeft.rawValue)
            attrs[NSAttributedString.Key(rawValue: kCTWritingDirectionAttributeName as String)] = [dir]
        }
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
    }

    private static func drawCenteredCTLine(
        _ ctx: CGContext,
        line: CTLine,
        centerX: CGFloat,
        rectY: CGFloat,
        rectH: CGFloat
    ) {
        var a: CGFloat = 0
        var d: CGFloat = 0
        var l: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &a, &d, &l))
        let baselineY = rectY + (rectH - (a + d)) * 0.5 + a
        drawCTLineAt(ctx, line: line, x: centerX - width * 0.5, baselineY: baselineY)
    }

    private static func drawCTLineAt(_ ctx: CGContext, line: CTLine, x: CGFloat, baselineY: CGFloat) {
        ctx.saveGState()
        ctx.translateBy(x: x, y: baselineY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private static func containsArabic(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x0600 ... 0x06FF).contains($0.value) }
    }
}
