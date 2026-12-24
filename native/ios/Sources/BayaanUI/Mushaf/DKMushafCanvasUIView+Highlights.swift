import BayaanCoreModels
import CoreGraphics
import CoreText
import Foundation
import SwiftUI

#if os(iOS)
import UIKit

extension DKMushafCanvasUIView {
    func drawPageChromeLabels(
        ctx: CGContext,
        model: DKMushafRenderModel,
        padTop: CGFloat,
        padBottom: CGFloat,
        padH: CGFloat
    ) {
        let labelColor = UIColor(model.themeSpec.textSecondary)
        let font = UIFont(name: "Manrope-Regular", size: 12) ?? UIFont.systemFont(ofSize: 12, weight: .regular)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: labelColor,
        ]

        // Physical top-left: Surah name; physical top-right: Juz label (`main.tsx:382-408`)
        let labelY = max(44, padTop - 30)
        let surahAttr = NSAttributedString(string: model.headerSurahName, attributes: attrs)
        surahAttr.draw(at: CGPoint(x: padH, y: labelY))

        let juzAttr = NSAttributedString(string: model.headerJuzLabel, attributes: attrs)
        let juzSize = juzAttr.size()
        juzAttr.draw(at: CGPoint(x: bounds.width - padH - juzSize.width, y: labelY))

        let pageStr = "\(model.shapedPage.pageNumber)"
        let pageAttr = NSAttributedString(string: pageStr, attributes: attrs)
        let pageSize = pageAttr.size()
        let pageY = bounds.height - max(28, padBottom * 0.55)
        pageAttr.draw(at: CGPoint(x: (bounds.width - pageSize.width) * 0.5, y: pageY))
        ctx.textMatrix = .identity
    }

    /// Computes exact glyph-run horizontal bounds for a single word (excluding trailing justified
    /// space and artificial padding) in O(1) from the pre-indexed per-line geometry cache.
    func tightWordXBounds(for word: ShapedWordRunModel, in line: ShapedLineModel) -> (minX: CGFloat, maxX: CGFloat) {
        if let cached = lineGeometryByLineNumber[line.lineNumber]?.tightBoundsByWordId[word.wordId] {
            return cached
        }
        var minX = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        for g in [line.glyphs, line.fallbackGlyphs].joined() where g.wordId == word.wordId {
            let gx = CGFloat(g.x)
            let gw = CGFloat(g.xAdvance)
            if gw > 0 {
                minX = min(minX, gx)
                maxX = max(maxX, gx + gw)
            }
        }
        if minX < maxX {
            return (minX, maxX)
        }
        return (CGFloat(word.x), CGFloat(word.x + word.width))
    }

    /// Merges contiguous visual words on a line that share the same highlight key into ONE seamless
    /// full-slot-height rounded-rect band (`r = 4`), spanning intervening justified spaces (`SkiaLine.tsx:430-510`).
    private func drawMergedVerseBands(
        ctx: CGContext,
        sortedWords: [ShapedWordRunModel],
        line: ShapedLineModel,
        slot: LineSlot,
        bandY: CGFloat,
        bandH: CGFloat,
        radius: CGFloat,
        resolve: (ShapedWordRunModel) -> (key: String, color: CGColor)?
    ) {
        var activeKey: String? = nil
        var activeColor: CGColor? = nil
        var runMinX: CGFloat = 0
        var runMaxX: CGFloat = 0
        var runRightmostIdx: Int = -1

        func flushRun() {
            guard let color = activeColor, runMaxX > runMinX else { return }
            // Trim 1pt right-edge space-advance overhang when a merged band starts mid-line
            // (after a preceding word on the right) to match Skia `getRectsForRange` to 0px.
            let rightTrim: CGFloat = (runRightmostIdx >= 0 && runRightmostIdx < sortedWords.count - 1) ? 1.0 : 0.0
            let trimmedMaxX = max(runMinX + 4, runMaxX - rightTrim)
            let rect = CGRect(
                x: slot.xShift + runMinX,
                y: bandY,
                width: max(4, trimmedMaxX - runMinX),
                height: bandH
            )
            fillRoundedRect(ctx: ctx, rect: rect, radius: radius, color: color)
            activeKey = nil
            activeColor = nil
            runRightmostIdx = -1
        }

        for (idx, word) in sortedWords.enumerated() {
            let bounds = tightWordXBounds(for: word, in: line)
            if let resolved = resolve(word) {
                if activeKey == resolved.key {
                    runMinX = min(runMinX, bounds.minX)
                    runMaxX = max(runMaxX, bounds.maxX)
                    runRightmostIdx = max(runRightmostIdx, idx)
                } else {
                    flushRun()
                    activeKey = resolved.key
                    activeColor = resolved.color
                    runMinX = bounds.minX
                    runMaxX = bounds.maxX
                    runRightmostIdx = idx
                }
            } else {
                flushRun()
            }
        }
        flushRun()
    }

    func drawHighlights(
        ctx: CGContext,
        slot: LineSlot,
        model: DKMushafRenderModel,
        rewayahDiffWordIds: Set<UInt32>,
        rewayahDiffBgColor: CGColor,
        addedMarkWordKeys: Set<String>
    ) {
        let line = slot.line
        // Exact `SkiaLine.tsx:430-510`: full line slot height & `r = 4` so tall diacritics stay inside bands
        let bandY = slot.yTop
        let bandH = slot.slotHeight
        let bandRadius: CGFloat = 4.0
        let sortedWords = lineGeometryByLineNumber[line.lineNumber]?.sortedWords
            ?? line.words.sorted { $0.x < $1.x }

        // Layer -1: Rewayah whole-word diff tint (`rgba(255, 107, 53, 0.30)`) — exact tight glyph-run width
        if !rewayahDiffWordIds.isEmpty {
            for word in sortedWords where !word.isAyahEnd && rewayahDiffWordIds.contains(word.wordId) {
                let bounds = tightWordXBounds(for: word, in: line)
                let rect = CGRect(
                    x: slot.xShift + bounds.minX,
                    y: bandY,
                    width: max(4, bounds.maxX - bounds.minX),
                    height: bandH
                )
                fillRoundedRect(ctx: ctx, rect: rect, radius: bandRadius, color: rewayahDiffBgColor)
            }
        }

        // Layer 0: Theme zebra stripe (`Color(text).alpha(0.12)` on even `themeIndex` when `showThemes == true`)
        if !model.themeZebraVerses.isEmpty {
            let zebraColor = UIColor(model.themeSpec.themeZebraFill).cgColor
            drawMergedVerseBands(
                ctx: ctx, sortedWords: sortedWords, line: line, slot: slot,
                bandY: bandY, bandH: bandH, radius: bandRadius
            ) { word in
                model.themeZebraVerses.contains(word.verseKey) ? ("zebra", zebraColor) : nil
            }
        }

        // Layer 0.5 & 1: Bookmark Teal (`0.34`) beneath Persistent User Highlight (`0.30`), merged seamlessly
        let bands = model.verseBands
        if !bands.highlighted.isEmpty || !bands.bookmarked.isEmpty {
            let bookmarkColor = UIColor(model.themeSpec.bookmarkHighlightFill).cgColor
            drawMergedVerseBands(
                ctx: ctx, sortedWords: sortedWords, line: line, slot: slot,
                bandY: bandY, bandH: bandH, radius: bandRadius
            ) { word in
                if let color = bands.highlightColor(wordId: word.wordId, verseKey: word.verseKey) {
                    let c = BayaanHighlightPalette.resolveCanvasColor(hexOrKey: color, isDark: model.themeSpec.isDark)
                    return ("hl:\(color.lowercased())", UIColor(c).cgColor)
                }
                if bands.bookmarked.contains(wordId: word.wordId, verseKey: word.verseKey) {
                    return ("bookmark", bookmarkColor)
                }
                return nil
            }
        }

        // Layer 2a: Active playback verse band (merged seamlessly across the line)
        if !bands.playing.isEmpty {
            let playColor = UIColor(model.themeSpec.activeVerseFill).cgColor
            drawMergedVerseBands(
                ctx: ctx, sortedWords: sortedWords, line: line, slot: slot,
                bandY: bandY, bandH: bandH, radius: bandRadius
            ) { word in
                bands.playing.contains(wordId: word.wordId, verseKey: word.verseKey) ? ("play", playColor) : nil
            }
        }

        // Layer 2b: Flashed verse, in the selection tint as RN flashes it (the matched words go over it in 2c)
        let flash = MushafSearchFlash(
            verse: model.searchHighlightedVerse,
            wordPosition: model.searchHighlightedWordPosition,
            words: model.searchHighlightedWords,
            wordIds: model.searchHighlightedWordIds
        )
        if flash.verse != nil {
            let flashColor = UIColor(model.themeSpec.selectedVerseFill).cgColor
            drawMergedVerseBands(
                ctx: ctx, sortedWords: sortedWords, line: line, slot: slot,
                bandY: bandY, bandH: bandH, radius: bandRadius
            ) { word in
                flash.holds(wordId: word.wordId, verseKey: word.verseKey) ? ("flash", flashColor) : nil
            }
        }

        // Layer 2b.5: Structural ayah flags (`skippedAyah` / `similarAyah`, `useRecitationLineHighlights.ts:88-90,132-153`):
        // Color(mistakeColor).alpha(isDark ? 0.22 : 0.14), RoundedRect r=4 across the flagged ayah's words.
        if !model.recitationFlaggedAyahs.isEmpty {
            let ayahFlagColor = Self.mistakeAyahFlagCGColor(isDark: model.themeSpec.isDark)
            drawMergedVerseBands(
                ctx: ctx, sortedWords: sortedWords, line: line, slot: slot,
                bandY: bandY, bandH: bandH, radius: bandRadius
            ) { word in
                model.recitationFlaggedAyahs.contains(word.verseKey) ? ("ayahFlag", ayahFlagColor) : nil
            }
        }

        // Layer 2c: Word-level overlays (Recitation monochrome highlight, Karaoke active word, matched search words)
        // Exact `useRecitationLineHighlights.ts:42-99` & `useRecitationHiddenText.ts:14-16`:
        // - Active recited word = monochrome `text @ 0.25 light / 0.22 dark` (NEVER over hidden/unrecited words!)
        // - Already-recited word = subtle `text @ 0.06 light / 0.05 dark`
        // - ZERO placeholder bars for hidden words (strictly transparent instant-reveal)
        // - Mistake dotted underlines and stroked `^` carets render in `drawRecitationMarkOverlays` above glyphs.
        _ = addedMarkWordKeys
        for word in sortedWords {
            let bounds = tightWordXBounds(for: word, in: line)
            let wordRect = CGRect(
                x: slot.xShift + bounds.minX,
                y: bandY,
                width: max(4, bounds.maxX - bounds.minX),
                height: bandH
            )
            let isPlaying = word.verseKey == model.activePlayingVerse
            let isKaraoke = isPlaying && model.activeWordPosition == word.position && !word.isAyahEnd
            let isWordSearchFlash = flash.matches(
                verseKey: word.verseKey, position: word.position, isAyahEnd: word.isAyahEnd
            )
            let recitationKey = "\(word.verseKey.surah):\(word.verseKey.ayah):\(word.position)"
            let recitationStatus = !word.isAyahEnd ? model.recitationWordStatuses[recitationKey] : nil
            let isHiddenWord = model.effectiveRecitationHideText
                && !word.isAyahEnd
                && !isWordRevealedDuringRecitation(word, model: model)

            if let recStatus = recitationStatus, recStatus != .pending {
                let recColor: Color? = {
                    switch recStatus {
                    case .current:
                        // Suppress `.current` highlight on hidden/unrecited words (`m3_02` Ref)
                        return isHiddenWord
                            ? nil
                            : model.themeSpec.text.opacity(model.themeSpec.isDark ? 0.22 : 0.25)
                    case .revealed:
                        return model.themeSpec.text.opacity(model.themeSpec.isDark ? 0.05 : 0.06)
                    case .mistake, .skipped, .pending:
                        return nil
                    }
                }()
                if let recColor {
                    fillRoundedRect(ctx: ctx, rect: wordRect, radius: bandRadius, color: UIColor(recColor).cgColor)
                }
            } else if isKaraoke {
                fillRoundedRect(ctx: ctx, rect: wordRect, radius: bandRadius, color: UIColor(model.themeSpec.activeWordFill).cgColor)
            } else if isWordSearchFlash {
                fillRoundedRect(ctx: ctx, rect: wordRect, radius: bandRadius, color: UIColor(model.themeSpec.searchFlashFill).cgColor)
            }
        }

        // Layer 3: Multi-verse drag / long-press selection (`Color(text).alpha(0.15 dark / 0.18 light)`), merged seamlessly
        if !bands.selected.isEmpty {
            let selectColor = UIColor(model.themeSpec.selectedVerseFill).cgColor
            drawMergedVerseBands(
                ctx: ctx, sortedWords: sortedWords, line: line, slot: slot,
                bandY: bandY, bandH: bandH, radius: bandRadius
            ) { word in
                bands.selected.contains(wordId: word.wordId, verseKey: word.verseKey) ? ("selected", selectColor) : nil
            }
        }
    }

    func isWordRevealedDuringRecitation(_ word: ShapedWordRunModel, model: DKMushafRenderModel) -> Bool {
        let key = "\(word.verseKey.surah):\(word.verseKey.ayah):\(word.position)"
        return !MushafPageCanvasView.isWordHiddenDuringRecitation(
            hideText: model.effectiveRecitationHideText,
            isAyahEnd: word.isAyahEnd,
            surah: word.verseKey.surah,
            ayah: word.verseKey.ayah,
            position1Based: word.position,
            revealedWords: model.recitationRevealedWords,
            revealedThrough: model.recitationRevealedThrough,
            wordStatus: model.recitationWordStatuses[key]
        )
    }

    func fillRoundedRect(ctx: CGContext, rect: CGRect, radius: CGFloat, color: CGColor) {
        let path = UIBezierPath(roundedRect: rect, cornerRadius: radius)
        ctx.saveGState()
        ctx.setFillColor(color)
        ctx.addPath(path.cgPath)
        ctx.fillPath()
        ctx.restoreGState()
    }

    /// Exact `origin/develop` `useRecitationMarkColors.ts:14-16` unified mistake color (`#FF6B6B` dark / `#D32F2F` light).
    static func mistakeCGColor(isDark: Bool) -> CGColor {
        if isDark {
            return UIColor(red: 1.0, green: 0x6B / 255.0, blue: 0x6B / 255.0, alpha: 1.0).cgColor
        }
        return UIColor(red: 0xD3 / 255.0, green: 0x2F / 255.0, blue: 0x2F / 255.0, alpha: 1.0).cgColor
    }

    /// Exact `origin/develop` `useRecitationLineHighlights.ts:88-90` structural ayah flag tint
    /// (`Color(mistakeColor).alpha(isDark ? 0.22 : 0.14)`).
    private static func mistakeAyahFlagCGColor(isDark: Bool) -> CGColor {
        if isDark {
            return UIColor(red: 1.0, green: 0x6B / 255.0, blue: 0x6B / 255.0, alpha: 0.22).cgColor
        }
        return UIColor(red: 0xD3 / 255.0, green: 0x2F / 255.0, blue: 0x2F / 255.0, alpha: 0.14).cgColor
    }

    /// Computes exact RTL gap X center for an `.added` caret before `targetWord` (`SkiaLine.tsx:454-468,529`):
    /// midpoint of the space before the word in RTL, or `start + fontSize * 0.10 * 1.5` when first (rightmost) on line,
    /// clamped inside `[half, bounds.width - half]`.
}
#endif
