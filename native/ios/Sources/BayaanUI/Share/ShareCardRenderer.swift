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
