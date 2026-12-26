import BayaanCoreModels
import CoreGraphics
import CoreText
import Foundation
import SwiftUI

#if os(iOS)
import UIKit

extension DKMushafCanvasUIView {
    func drawSurahHeader(
        ctx: CGContext,
        pageNumber: UInt16,
        surahNumber: UInt16,
        yTop: CGFloat,
        yPosRelativeToContentTop: CGFloat,
        lineHeight: CGFloat,
        xOrigin: CGFloat,
        lineWidth: CGFloat,
        dividerColor: CGColor,
        nameColor: CGColor,
        resolver: BayaanAssetResolver
    ) {
        let topInset: CGFloat = yPosRelativeToContentTop < 1.0 ? 0 : lineHeight * 0.08
        let contentH = lineHeight - topInset
        let centerX = xOrigin + lineWidth * 0.5
        let centerY = yTop + topInset + contentH * 0.5

        var scaledSize: CGFloat = lineHeight * 1.05

        // 1. Ornamental divider frame (`quran-common.ttf`, glyph U+E000) spanning exact `lineWidth`
        if let probeFont = cachedCTFont(filename: "quran-common.ttf", size: 100, resolver: resolver) {
            var ch = BayaanSurahHeaderGlyphs.dividerChar
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(probeFont, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(probeFont, .horizontal, &gid, &adv, 1)
                if adv.width > 1 {
                    scaledSize = 100.0 * (lineWidth / adv.width)
                }
                if let dividerFont = cachedCTFont(filename: "quran-common.ttf", size: scaledSize, resolver: resolver) {
                    var scaledAdv = CGSize.zero
                    CTFontGetAdvancesForGlyphs(dividerFont, .horizontal, &gid, &scaledAdv, 1)
                    let divAsc = CTFontGetAscent(dividerFont)
                    let divDesc = CTFontGetDescent(dividerFont)
                    let divGlyphH = divAsc + divDesc
                    let verticalOffset = topInset + max(0, (contentH - divGlyphH) * 0.5)
                    let baselineY = yTop + verticalOffset + divAsc
                    let drawX = xOrigin + (lineWidth - scaledAdv.width) * 0.5

                    ctx.saveGState()
                    ctx.textMatrix = .identity
                    // Match Skia centered-page Yoga pixel rounding on opening pages 1-2 (`-1/3 pt`);
                    // full 15-line pages (`pageNumber > 2`) start at integer `padTop` with zero ornament shift (`[R4-03]`).
                    let ornamentYOffset: CGFloat = pageNumber <= 2 ? -(1.0 / 3.0) : 0
                    ctx.translateBy(x: centerX, y: centerY + ornamentYOffset)
                    ctx.scaleBy(x: 1.0, y: 0.85) // Exact `scaleY = 0.85` from SkiaSurahHeader.tsx
                    ctx.translateBy(x: -centerX, y: -centerY)
                    ctx.translateBy(x: 0, y: baselineY)
                    ctx.scaleBy(x: 1.0, y: -1.0)
                    ctx.setFillColor(dividerColor)
                    var pos = CGPoint(x: drawX, y: 0)
                    CTFontDrawGlyphs(dividerFont, &gid, &pos, 1, ctx)
                    ctx.restoreGState()
                }
            }
        }

        // 2. Calligraphic Surah Name (`surah-name-qcf.ttf`) at exact `scaledSize * 0.40`,
        //    centered via SkParagraph font-metrics (`SkiaSurahHeader.tsx:104-112`, ascent=3940, descent=-2520)
        //    rather than glyph ink bbox.
        let nameSize = scaledSize * 0.40
        if let scalar = BayaanSurahHeaderGlyphs.qcfScalar(for: surahNumber),
           let qcfFont = cachedCTFont(filename: "surah-name-qcf.ttf", size: nameSize, resolver: resolver) {
            var ch = UniChar(scalar.value)
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(qcfFont, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(qcfFont, .horizontal, &gid, &adv, 1)
                let qAsc = CTFontGetAscent(qcfFont)
                let qDesc = CTFontGetDescent(qcfFont)
                let x = -adv.width * 0.5
                let yOff = -(qAsc - qDesc) * 0.5
                let layerRect = MushafPageGeometry.surahNameLayerRect(
                    xOrigin: xOrigin,
                    yTop: yTop,
                    lineWidth: lineWidth,
                    lineHeight: lineHeight,
                    centerY: centerY,
                    ascent: qAsc,
                    descent: qDesc
                )

                ctx.saveGState()
                ctx.beginTransparencyLayer(in: layerRect, auxiliaryInfo: nil)
                ctx.saveGState()
                ctx.textMatrix = .identity
                // Match Skia `SkParagraph` centering rounding (`+1px @3x` = `+1/3 pt` down in screen Y).
                ctx.translateBy(x: centerX, y: centerY + (1.0 / 3.0))
                ctx.scaleBy(x: 1.0, y: -1.0)
                ctx.setFillColor(nameColor)
                var pos = CGPoint(x: x, y: yOff)
                CTFontDrawGlyphs(qcfFont, &gid, &pos, 1, ctx)
                ctx.restoreGState()
                ctx.setBlendMode(.sourceIn)
                ctx.setFillColor(nameColor)
                ctx.fill(layerRect)
                ctx.endTransparencyLayer()
                ctx.restoreGState()
            }
        }
    }

    func drawShapedLineGlyphs(
        ctx: CGContext,
        slot: LineSlot,
        model: DKMushafRenderModel,
        fontFilename: String,
        defaultColor: CGColor,
        tajweedEnabled: Bool,
        silahSpans: [RewayahSilahSpanModel],
        allahLineSpans: LineAllahNameSpansModel?,
        marksByWordKey: [String: RecitationMistakeSelection],
        resolver: BayaanAssetResolver
    ) {
        let line = slot.line
        guard !line.glyphs.isEmpty || !line.fallbackGlyphs.isEmpty else { return }

        let fontSize = CGFloat(max(10, line.effectiveFontSize))
        guard let ctFont = cachedCTFont(filename: fontFilename, size: fontSize, resolver: resolver) else {
            return
        }

        // Exact `SkiaLine.tsx:55-58,158` (`TextHeightBehavior.DisableAll`, zero half-leading) +
        // SkParagraph `InternalLineMetrics::round()` (rounds `ascent` to whole points) &
        // SkCanvas pixel-snapped `adjustedYTop` (eliminates period-5 fractional drift & `m2_02 L3` baseline offset).
        let ascent = CTFontGetAscent(ctFont)
        let descent = CTFontGetDescent(ctFont)
        let lineBlockH = ascent + descent
        let adjustedYTop: CGFloat = (line.lineType == .basmallah && model.shapedPage.pageNumber > 2)
            ? slot.yTop + max(0, (slot.slotHeight - lineBlockH) * 0.5)
            : slot.yTop
        let screenScale = max(1.0, traitCollection.displayScale > 0 ? traitCollection.displayScale : contentScaleFactor)
        let snappedYTop = (adjustedYTop * screenScale).rounded() / screenScale
        let baselineY = snappedYTop + ascent.rounded()

        // Build per-cluster foreground color lookup (order: Tajweed -> Silah -> Allah/Rabb)
        var clusterColorMap: [UInt32: CGColor] = [:]
        if tajweedEnabled && !line.tajweedSpans.isEmpty {
            for span in line.tajweedSpans where span.startChar < span.endChar {
                let color = Self.cgColor(argb: span.colorArgb)
                for c in span.startChar..<span.endChar {
                    clusterColorMap[c] = color
                }
            }
        }
        if !silahSpans.isEmpty {
            for span in silahSpans where span.startChar < span.endChar {
                let color = Self.cgColor(argb: span.colorArgb)
                for c in span.startChar..<span.endChar {
                    clusterColorMap[c] = color
                }
            }
        }
        if let allahLine = allahLineSpans, !allahLine.spans.isEmpty {
            let allahColor = Self.cgColor(hex: allahLine.colorHex)
            for span in allahLine.spans where span.startChar < span.endChar {
                for c in span.startChar..<span.endChar {
                    clusterColorMap[c] = allahColor
                }
            }
        }

        // Build per-wordId override lookup for hidden recitation words and active mistake marks.
        // Exact `useRecitationMarkColors.ts:35` (`m.status === 'mistake' && m.kind !== 'added'`):
        // ONLY active `.mistake` words get red glyph foreground; once `.corrected`, glyphs revert
        // to default text color while staying visible and keeping ONLY the dotted underline.
        var hiddenWordIds: Set<UInt32> = []
        var mistakeWordColors: [UInt32: CGColor] = [:]
        if model.effectiveRecitationHideText || !marksByWordKey.isEmpty {
            let unifiedMistakeColor = Self.mistakeCGColor(isDark: model.themeSpec.isDark)
            for word in line.words where !word.isAyahEnd {
                let key = "\(word.verseKey.surah):\(word.verseKey.ayah):\(word.position)"
                let mark = marksByWordKey[key]
                if let mark, mark.status == .mistake {
                    mistakeWordColors[word.wordId] = unifiedMistakeColor
                } else if mark == nil && model.effectiveRecitationHideText && !isWordRevealedDuringRecitation(word, model: model) {
                    hiddenWordIds.insert(word.wordId)
                }
            }
        }

        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.translateBy(x: slot.xShift, y: baselineY)
        ctx.scaleBy(x: 1.0, y: -1.0)

        let strokeWidth = model.arabicTextWeight.strokeWidth(fontSize: fontSize)
        if strokeWidth > 0 {
            ctx.setLineWidth(strokeWidth)
            ctx.setLineJoin(.round)
            ctx.setTextDrawingMode(.fillStroke)
        } else {
            ctx.setTextDrawingMode(.fill)
        }

        // Batch consecutive glyphs sharing the same CGColor for 120 Hz speed
        var batchGlyphs: [CGGlyph] = []
        var batchPositions: [CGPoint] = []
        batchGlyphs.reserveCapacity(line.glyphs.count)
        batchPositions.reserveCapacity(line.glyphs.count)
        var currentColor: CGColor = defaultColor

        func flushBatch(_ font: CTFont) {
            guard !batchGlyphs.isEmpty else { return }
            ctx.setFillColor(currentColor)
            if strokeWidth > 0 {
                ctx.setStrokeColor(currentColor)
            }
            CTFontDrawGlyphs(font, &batchGlyphs, &batchPositions, batchGlyphs.count, ctx)
            batchGlyphs.removeAll(keepingCapacity: true)
            batchPositions.removeAll(keepingCapacity: true)
        }

        // Glyph 0 means the font lacks the character; the IndoPak font draws it as a question mark.
        func paint(_ glyphs: [PositionedGlyphModel], with font: CTFont) {
            for g in glyphs where g.glyphId != 0 {
                if let wid = g.wordId, hiddenWordIds.contains(wid) {
                    continue
                }
                let color: CGColor
                if let wid = g.wordId, let mistakeColor = mistakeWordColors[wid] {
                    color = mistakeColor
                } else {
                    color = clusterColorMap[g.cluster] ?? defaultColor
                }
                if color != currentColor {
                    flushBatch(font)
                    currentColor = color
                }
                batchGlyphs.append(CGGlyph(g.glyphId))
                batchPositions.append(CGPoint(x: CGFloat(g.x), y: CGFloat(g.yOffset)))
            }
            flushBatch(font)
        }
        paint(line.glyphs, with: ctFont)

        // Marks the page font lacks (IndoPak). Their ids belong to the fallback font.
        if let fallback = MushafFallbackFont.filename(family: line.fallbackFontFamily),
           let font = cachedCTFont(filename: fallback, size: fontSize, resolver: resolver) {
            paint(line.fallbackGlyphs, with: font)
        }

        ctx.restoreGState()
    }

    static func cgColor(argb: UInt32) -> CGColor {
        let a = CGFloat((argb >> 24) & 0xFF) / 255.0
        let r = CGFloat((argb >> 16) & 0xFF) / 255.0
        let g = CGFloat((argb >> 8) & 0xFF) / 255.0
        let b = CGFloat(argb & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: a > 0 ? a : 1.0).cgColor
    }

    private static func cgColor(hex: String) -> CGColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard let value = UInt64(cleaned, radix: 16) else {
            return UIColor.systemYellow.cgColor
        }
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: 1.0).cgColor
    }
}
#endif
