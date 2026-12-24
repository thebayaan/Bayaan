import BayaanCoreModels
import CoreGraphics
import CoreText
import Foundation
import SwiftUI

#if os(iOS)
import UIKit

extension DKMushafCanvasUIView {
    func addedCaretX(
        for targetWord: ShapedWordRunModel,
        in line: ShapedLineModel,
        slot: LineSlot,
        fontSize: CGFloat
    ) -> CGFloat {
        let half = fontSize * 0.10
        let targetBounds = tightWordXBounds(for: targetWord, in: line)
        let startRight = slot.xShift + targetBounds.maxX

        // Find the closest preceding word to the RIGHT of `targetWord` on the same RTL line.
        var nearestPrevLeft: CGFloat? = nil
        for candidate in line.words where candidate.wordId != targetWord.wordId {
            let candBounds = tightWordXBounds(for: candidate, in: line)
            let candLeft = slot.xShift + candBounds.minX
            if candLeft >= startRight - 1.0 {
                if let existing = nearestPrevLeft {
                    nearestPrevLeft = min(existing, candLeft)
                } else {
                    nearestPrevLeft = candLeft
                }
            }
        }

        let rawX: CGFloat = if let prevLeft = nearestPrevLeft {
            (startRight + prevLeft) * 0.5
        } else {
            // First word on the RTL line (no preceding space): inset just past its right start edge.
            startRight + half * 1.5
        }
        return max(half, min(rawX, self.bounds.width - half))
    }

    /// Draws persistent round-cap dotted underlines for `.missed`/`.wrong` marks and stroked `^` chevron carets
    /// for `.added` marks directly matching `SkiaLine.tsx:495, 525-559`.
    func drawRecitationMarkOverlays(
        ctx: CGContext,
        slot: LineSlot,
        model: DKMushafRenderModel,
        marksByWordKey: [String: RecitationMistakeSelection],
        addedMarkWordKeys: Set<String>
    ) {
        let line = slot.line
        let fontSize = CGFloat(max(10, line.effectiveFontSize))
        let dotWidth = max(1.5, fontSize * 0.07)
        let color = Self.mistakeCGColor(isDark: model.themeSpec.isDark)
        let bandBottom = slot.yTop + slot.slotHeight

        for word in line.words where !word.isAyahEnd {
            let key = "\(word.verseKey.surah):\(word.verseKey.ayah):\(word.position)"
            let bounds = tightWordXBounds(for: word, in: line)
            let x0 = slot.xShift + bounds.minX
            let x1 = slot.xShift + bounds.maxX

            if marksByWordKey[key] != nil {
                let y = bandBottom - dotWidth * 0.5
                let startX = x0 + dotWidth
                let endX = x1 - dotWidth
                if endX > startX {
                    ctx.saveGState()
                    ctx.setStrokeColor(color)
                    ctx.setLineWidth(dotWidth)
                    ctx.setLineCap(.round)
                    ctx.setLineDash(phase: 0, lengths: [0.01, dotWidth * 2.2])
                    ctx.move(to: CGPoint(x: startX, y: y))
                    ctx.addLine(to: CGPoint(x: endX, y: y))
                    ctx.strokePath()
                    ctx.restoreGState()
                }
            }

            if addedMarkWordKeys.contains(key) {
                let half = fontSize * 0.10
                let caretH = fontSize * 0.28
                let cx = addedCaretX(for: word, in: line, slot: slot, fontSize: fontSize)
                let topY = bandBottom - caretH
                ctx.saveGState()
                ctx.setStrokeColor(color)
                ctx.setLineWidth(dotWidth)
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)
                ctx.move(to: CGPoint(x: cx - half, y: bandBottom))
                ctx.addLine(to: CGPoint(x: cx, y: topY))
                ctx.addLine(to: CGPoint(x: cx + half, y: bandBottom))
                ctx.strokePath()
                ctx.restoreGState()
            }
        }
    }

    /// Exact `origin/develop` `SkiaPage.tsx:198-213` & `SkiaSurahHeader.tsx:48-112` Surah header renderer:
    /// - Ornamental frame (`quran-common.ttf` U+E000) scaled strictly to full `lineWidth` (`scaledSize = (lineWidth / measuredW) * 100`,
    ///   NO `0.96` shrink and NO `1.45 * lineHeight` cap) with `scaleY = 0.85` on the ornament only
    /// - Calligraphic Surah name (`surah-name-qcf.ttf`) at exact `scaledSize * 0.40` centered inside the cartouche.
}
#endif
