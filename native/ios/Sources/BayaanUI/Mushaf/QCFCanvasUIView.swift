import BayaanCoreModels
import CoreGraphics
import CoreText
import Foundation
import SwiftUI

#if os(iOS)
import UIKit

public final class QCFCanvasUIView: UIView, UIGestureRecognizerDelegate {
    private var snapshot: QCFPreparedPageSnapshot?
    private var model: QCFPageRenderModel?
    private var isDraggingSelection: Bool = false
    private var cachedBasmalaFontSize: CGFloat = 0
    private var cachedBasmalaCTFont: CTFont?

    public var onToggleImmersive: (() -> Void)?
    public var onTapRecitationMark: ((RecitationMistakeSelection) -> Void)?
    public var onDragSelectStart: ((UInt32, VerseKey) -> Bool)?
    public var onDragSelectUpdate: ((UInt32, VerseKey) -> Void)?
    public var onDragSelectEnd: (() -> Void)?
    public var onDragSelectCancel: (() -> Void)?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        addGestureRecognizer(tap)

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPressDrag(_:)))
        longPress.minimumPressDuration = 0.40 // Exact `origin/develop` 400ms
        longPress.allowableMovement = 12
        longPress.cancelsTouchesInView = true
        longPress.delegate = self
        addGestureRecognizer(longPress)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        var cursor = superview
        while let parent = cursor {
            if let zoomScroll = parent as? MushafZoomUIScrollView {
                zoomScroll.syncVectorScaleIfNeeded(for: self)
                break
            }
            cursor = parent.superview
        }
    }

    public func apply(snapshot: QCFPreparedPageSnapshot, model: QCFPageRenderModel) {
        let changed = self.snapshot?.cacheKey != snapshot.cacheKey || self.model != model
        self.snapshot = snapshot
        self.model = model
        if changed {
            setNeedsDisplay()
        }
    }

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        if let tap = gestureRecognizer as? UITapGestureRecognizer,
           tap.numberOfTapsRequired == 1,
           let otherTap = otherGestureRecognizer as? UITapGestureRecognizer,
           otherTap.numberOfTapsRequired == 2
        {
            return true
        }
        return false
    }

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        if (gestureRecognizer is UITapGestureRecognizer && otherGestureRecognizer is UILongPressGestureRecognizer)
            || (gestureRecognizer is UILongPressGestureRecognizer && otherGestureRecognizer is UITapGestureRecognizer)
        {
            return false
        }
        if let t1 = gestureRecognizer as? UITapGestureRecognizer,
           let t2 = otherGestureRecognizer as? UITapGestureRecognizer,
           t1.numberOfTapsRequired != t2.numberOfTapsRequired
        {
            return false
        }
        if gestureRecognizer is UILongPressGestureRecognizer || otherGestureRecognizer is UILongPressGestureRecognizer {
            return false
        }
        return !isDraggingSelection
    }

    /// Exact `origin/develop` Mushaf Single-Tap contract (`recitationTap.ts`):
    /// Checks `markAtChar` -> opens `recitation-mistake` sheet; ELSE calls `toggleImmersive()`.
    /// Single tap NEVER selects a verse or opens a quick bar!
    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        let pt = recognizer.location(in: self)
        if let mark = markAtPoint(pt) {
            onTapRecitationMark?(mark)
        } else {
            onToggleImmersive?()
        }
    }

    /// Exact `origin/develop` Mushaf Long-Press (400ms) + Forward Drag contract (`verseUnitDragSelect.ts`).
    @objc private func handleLongPressDrag(_ recognizer: UILongPressGestureRecognizer) {
        let pt = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            if let hit = snapshot?.word(at: pt) {
                isDraggingSelection = onDragSelectStart?(hit.word.id, hit.word.verseKey) ?? false
            } else {
                isDraggingSelection = false
            }

        case .changed:
            guard isDraggingSelection else { return }
            if let hit = snapshot?.word(at: pt) {
                onDragSelectUpdate?(hit.word.id, hit.word.verseKey)
            }

        case .ended:
            if isDraggingSelection {
                isDraggingSelection = false
                onDragSelectEnd?()
            }

        case .cancelled, .failed:
            if isDraggingSelection {
                isDraggingSelection = false
                onDragSelectCancel?()
            }

        default:
            break
        }
    }

    /// Mirrors `markAtChar()` (`recitationTap.ts:31-52` & Rust `marks.rs:237-244`):
    /// tapping anywhere on a word checks non-added marks first ("Red letters come first"), then
    /// falls back to `.added` marks on that same word; tapping the `±10pt` boundary gap also hits `.added`.
    private func markAtPoint(_ point: CGPoint) -> RecitationMistakeSelection? {
        guard let snapshot, let marks = model?.recitationMarks, !marks.isEmpty,
              let line = snapshot.textLine(atY: point.y)
        else { return nil }
        // 1. Direct tap on word body: non-added marks first, then `.added` on the same word
        if let pw = snapshot.word(at: point), !pw.word.isAyahEnd {
            if let hit = marks.first(where: {
                $0.kind != .added
                    && $0.verseKey == pw.word.verseKey
                    && $0.wordPosition == pw.word.position
            }) {
                return hit
            }
            if let added = marks.first(where: {
                $0.kind == .added
                    && $0.verseKey == pw.word.verseKey
                    && $0.wordPosition == pw.word.position
            }) {
                return added
            }
        }
        // 2. Added-word gap caret marks within ±10pt of the RTL leading gap midpoint
        let gapHalfWidth: CGFloat = 10
        for pw in line.words where !pw.word.isAyahEnd {
            let caretX = addedCaretX(for: pw, in: line)
            if abs(point.x - caretX) <= gapHalfWidth {
                if let added = marks.first(where: {
                    $0.kind == .added
                        && $0.verseKey == pw.word.verseKey
                        && $0.wordPosition == pw.word.position
                }) {
                    return added
                }
            }
        }
        return nil
    }

    /// 120 Hz pure CoreGraphics draw pass:
    /// - **ZERO UniFFI calls**
    /// - **ZERO CoreText glyph-lookup / advance measurements**
    /// - **Batched `CTFontDrawGlyphs` per `(CTFont, CGColor)` run**
    public override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(),
              let snapshot,
              let model
        else { return }

        let theme = model.themeSpec
        if model.drawsBackground {
            ctx.setFillColor(UIColor(theme.background).cgColor)
            ctx.fill(bounds)
        } else {
            ctx.clear(rect)
        }

        let textCGColor = UIColor(theme.text).cgColor
        // Exact `origin/develop` (`main.tsx:360`): full `textSecondary` opacity
        let dividerCGColor = UIColor(theme.textSecondary).cgColor
        let allahCGColor = UIColor(model.allahNameColor).cgColor
        let resolver = BayaanAssetResolver.shared

        let marksByWordKey: [String: RecitationMistakeSelection] = {
            var map: [String: RecitationMistakeSelection] = [:]
            for mark in model.recitationMarks where mark.kind != .added {
                map["\(mark.surah):\(mark.ayah):\(mark.wordPosition)"] = mark
            }
            return map
        }()
        let addedMarkWordKeys: Set<String> = Set(
            model.recitationMarks.filter { $0.kind == .added }.map { "\($0.surah):\($0.ayah):\($0.wordPosition)" }
        )

        // 1. Draw all highlight layers behind glyphs across all `.ayah` lines
        for line in snapshot.lines where line.lineType == .ayah {
            drawLineHighlights(
                ctx: ctx,
                line: line,
                model: model,
                addedMarkWordKeys: addedMarkWordKeys
            )
        }

        // 2. Draw Surah Banners, Basmalas, and batched QCF glyph runs per line
        for line in snapshot.lines {
            switch line.lineType {
            case .surahName:
                if let banner = line.preparedBanner {
                    drawPreparedSurahBanner(
                        ctx: ctx,
                        banner: banner,
                        yTop: line.yTop,
                        lineHeight: line.height,
                        xOrigin: snapshot.lineLeft,
                        width: snapshot.lineWidth,
                        dividerColor: dividerCGColor,
                        textColor: textCGColor
                    )
                }

            case .basmallah:
                // The whole line is lit while the reciter reads the opening basmala (`QCFPage.tsx`).
                if let surah = model.playingBasmalaSurah, line.surahNumber == surah {
                    let rect = CGRect(
                        x: snapshot.lineLeft,
                        y: line.yTop + line.height * 0.04,
                        width: snapshot.lineWidth,
                        height: line.height * 0.92
                    )
                    fillRoundedRect(ctx: ctx, rect: rect, radius: 4, color: UIColor(theme.activeVerseFill).cgColor)
                }
                drawBasmala(
                    ctx: ctx,
                    text: model.basmalaText,
                    yTop: line.yTop,
                    lineHeight: line.height,
                    centerX: snapshot.lineLeft + snapshot.lineWidth * 0.5,
                    contentWidth: snapshot.contentWidth,
                    textColor: UIColor(theme.basmalaColor),
                    model: model,
                    resolver: resolver
                )

            case .ayah:
                drawBatchedAyahLine(
                    ctx: ctx,
                    line: line,
                    model: model,
                    defaultTextColor: textCGColor,
                    allahColor: allahCGColor,
                    marksByWordKey: marksByWordKey
                )
                if !marksByWordKey.isEmpty || !addedMarkWordKeys.isEmpty {
                    drawRecitationMarkOverlays(
                        ctx: ctx,
                        line: line,
                        model: model,
                        marksByWordKey: marksByWordKey,
                        addedMarkWordKeys: addedMarkWordKeys
                    )
                }
            }
        }
    }

    private func drawMergedQcfBands(
        ctx: CGContext,
        line: QCFPreparedLine,
        sortedWords: [QCFPreparedWord],
        resolve: (QCFPreparedWord) -> (key: String, color: CGColor)?
    ) {
        var activeKey: String? = nil
        var activeColor: CGColor? = nil
        var runMinX: CGFloat = 0
        var runMaxX: CGFloat = 0

        func flushRun() {
            guard let color = activeColor, runMaxX > runMinX else { return }
            fillRoundedRect(ctx: ctx, rect: bandRect(line, minX: runMinX, maxX: runMaxX), radius: 4, color: color)
            activeKey = nil
            activeColor = nil
        }

        for pw in sortedWords {
            if let resolved = resolve(pw) {
                if activeKey == resolved.key {
                    runMinX = min(runMinX, pw.x)
                    runMaxX = max(runMaxX, pw.x + pw.width)
                } else {
                    flushRun()
                    activeKey = resolved.key
                    activeColor = resolved.color
                    runMinX = pw.x
                    runMaxX = pw.x + pw.width
                }
            } else {
                flushRun()
            }
        }
        flushRun()
    }

    private func bandRect(_ line: QCFPreparedLine, minX: CGFloat, maxX: CGFloat) -> CGRect {
        MushafPageGeometry.qcfBandRect(
            minX: minX, maxX: maxX, yTop: line.yTop, lineHeight: line.height, fontSize: line.fontSize
        )
    }

    private func drawLineHighlights(
        ctx: CGContext,
        line: QCFPreparedLine,
        model: QCFPageRenderModel,
        addedMarkWordKeys: Set<String>
    ) {
        let radius: CGFloat = 4
        let sortedWords = line.words.sorted { $0.x < $1.x }

        // Layer 0: Theme zebra stripe
        if !model.themeZebraVerses.isEmpty {
            let zebra = UIColor(model.themeSpec.themeZebraFill).cgColor
            drawMergedQcfBands(ctx: ctx, line: line, sortedWords: sortedWords) { pw in
                model.themeZebraVerses.contains(pw.word.verseKey) ? ("zebra", zebra) : nil
            }
        }

        // Layer 0.5 & 1: Persistent highlight (`0.30`) over Bookmark Teal (`0.34`)
        let bands = model.verseBands
        if !bands.highlighted.isEmpty || !bands.bookmarked.isEmpty {
            let bm = UIColor(model.themeSpec.bookmarkHighlightFill).cgColor
            drawMergedQcfBands(ctx: ctx, line: line, sortedWords: sortedWords) { pw in
                if let color = bands.highlightColor(wordId: pw.word.id, verseKey: pw.word.verseKey) {
                    let c = BayaanHighlightPalette.resolveCanvasColor(hexOrKey: color, isDark: model.themeSpec.isDark)
                    return ("hl:\(color.lowercased())", UIColor(c).cgColor)
                }
                if bands.bookmarked.contains(wordId: pw.word.id, verseKey: pw.word.verseKey) {
                    return ("bm", bm)
                }
                return nil
            }
        }

        // Layer 2a: Active playback verse band
        if !bands.playing.isEmpty {
            let play = UIColor(model.themeSpec.activeVerseFill).cgColor
            drawMergedQcfBands(ctx: ctx, line: line, sortedWords: sortedWords) { pw in
                bands.playing.contains(wordId: pw.word.id, verseKey: pw.word.verseKey) ? ("play", play) : nil
            }
        }

        // Layer 2b: Flashed verse, in the selection tint as RN flashes it (the matched words go over it in 2c)
        // Mushaf 1440 glyph pages are Hafs, so the flashed verse needs no word ids.
        let searchFlash = MushafSearchFlash(
            verse: model.searchHighlightedVerse,
            wordPosition: model.searchHighlightedWordPosition,
            words: model.searchHighlightedWords,
            wordIds: nil
        )
        if searchFlash.verse != nil {
            let flash = UIColor(model.themeSpec.selectedVerseFill).cgColor
            drawMergedQcfBands(ctx: ctx, line: line, sortedWords: sortedWords) { pw in
                searchFlash.holds(wordId: pw.word.id, verseKey: pw.word.verseKey) ? ("flash", flash) : nil
            }
        }

        // Layer 2b.5: Recitation whole-ayah flags (`skippedAyah` / `similarAyah`, `useRecitationLineHighlights.ts:44-55`)
        if !model.recitationFlaggedAyahs.isEmpty {
            let flagColor = Self.mistakeAyahFlagCGColor(isDark: model.themeSpec.isDark)
            drawMergedQcfBands(ctx: ctx, line: line, sortedWords: sortedWords) { pw in
                model.recitationFlaggedAyahs.contains(pw.word.verseKey) ? ("recFlag", flagColor) : nil
            }
        }

        // Layer 2c: Word-level karaoke / single-word search flash / monochrome recitation highlight
        // Exact `useRecitationLineHighlights.ts` & `useRecitationHiddenText.ts`:
        // ZERO grey placeholder bars for hidden words; suppress `.current` on hidden words.
        _ = addedMarkWordKeys
        for pw in sortedWords {
            let vk = pw.word.verseKey
            let pillRect = bandRect(line, minX: pw.x, maxX: pw.x + pw.width)
            let isPlaying = vk == model.activePlayingVerse
            let isKaraoke = isPlaying && model.activeWordPosition == pw.word.position && !pw.word.isAyahEnd
            let isWordSearchFlash = searchFlash.matches(
                verseKey: vk, position: pw.word.position, isAyahEnd: pw.word.isAyahEnd
            )
            let recStatus = !pw.word.isAyahEnd ? model.recitationWordStatuses[pw.wordKey] : nil
            let isHiddenWord = model.recitationHideText && !pw.word.isAyahEnd && !isWordRevealed(pw, model: model)

            if let recStatus, recStatus != .pending {
                let recColor: Color? = {
                    switch recStatus {
                    case .current:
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
                    fillRoundedRect(ctx: ctx, rect: pillRect, radius: radius, color: UIColor(recColor).cgColor)
                }
            } else if isKaraoke {
                fillRoundedRect(ctx: ctx, rect: pillRect, radius: radius, color: UIColor(model.themeSpec.activeWordFill).cgColor)
            } else if isWordSearchFlash {
                fillRoundedRect(ctx: ctx, rect: pillRect, radius: radius, color: UIColor(model.themeSpec.searchFlashFill).cgColor)
            }
        }

        // Layer 3: Multi-verse drag selection (merged seamlessly)
        if !bands.selected.isEmpty {
            let sel = UIColor(model.themeSpec.selectedVerseFill).cgColor
            drawMergedQcfBands(ctx: ctx, line: line, sortedWords: sortedWords) { pw in
                bands.selected.contains(wordId: pw.word.id, verseKey: pw.word.verseKey) ? ("sel", sel) : nil
            }
        }
    }

    private func isWordRevealed(_ pw: QCFPreparedWord, model: QCFPageRenderModel) -> Bool {
        !MushafPageCanvasView.isWordHiddenDuringRecitation(
            hideText: model.recitationHideText,
            isAyahEnd: pw.word.isAyahEnd,
            surah: pw.word.surah,
            ayah: pw.word.ayah,
            position1Based: pw.word.position,
            revealedWords: model.recitationRevealedWords,
            revealedThrough: model.recitationRevealedThrough,
            wordStatus: model.recitationWordStatuses[pw.wordKey]
        )
    }

    private func drawBatchedAyahLine(
        ctx: CGContext,
        line: QCFPreparedLine,
        model: QCFPageRenderModel,
        defaultTextColor: CGColor,
        allahColor: CGColor,
        marksByWordKey: [String: RecitationMistakeSelection]
    ) {
        guard let primaryFont = line.primaryDrawFont, !line.words.isEmpty else { return }
        let monoFont = line.monoDrawFont ?? primaryFont
        let size = line.fontSize
        let strokeWidth = model.arabicTextWeight.strokeWidth(fontSize: size)
        let primaryIsColor = model.primaryVariant != .v4Mono

        ctx.saveGState()
        // CoreGraphics `saveGState()` does NOT save/restore `textMatrix`: reset to `.identity` so
        // preceding `NSAttributedString.draw` (e.g. `drawBasmala`) never offsets QCF glyphs (`RC-06`).
        ctx.textMatrix = .identity
        ctx.setShouldSmoothFonts(false)
        ctx.translateBy(x: 0, y: line.baseline)
        ctx.scaleBy(x: 1.0, y: -1.0)

        var batchGlyphs: [CGGlyph] = []
        var batchPositions: [CGPoint] = []
        batchGlyphs.reserveCapacity(line.words.count * 2)
        batchPositions.reserveCapacity(line.words.count * 2)

        var currentFont: CTFont = primaryFont
        var currentColor: CGColor = defaultTextColor

        func flushBatch() {
            guard !batchGlyphs.isEmpty else { return }
            ctx.setFillColor(currentColor)
            // `QCFPage.tsx`: a colour glyph cannot be stroked, so it is thickened by a shifted copy under
            // it; the plain outlines of the mono font take a real stroke of the whole width.
            let isColorFont = primaryIsColor && CFEqual(currentFont, primaryFont)
            if strokeWidth > 0 && isColorFont {
                var shifted = batchPositions.map { CGPoint(x: $0.x + strokeWidth * 0.55, y: $0.y) }
                CTFontDrawGlyphs(currentFont, &batchGlyphs, &shifted, batchGlyphs.count, ctx)
            } else if strokeWidth > 0 {
                ctx.setLineWidth(strokeWidth)
                ctx.setLineJoin(.round)
                ctx.setLineCap(.round)
                ctx.setStrokeColor(currentColor)
                ctx.setTextDrawingMode(.fillStroke)
            }
            CTFontDrawGlyphs(currentFont, &batchGlyphs, &batchPositions, batchGlyphs.count, ctx)
            ctx.setTextDrawingMode(.fill)
            batchGlyphs.removeAll(keepingCapacity: true)
            batchPositions.removeAll(keepingCapacity: true)
        }

        let unifiedMistakeColor = Self.mistakeCGColor(isDark: model.themeSpec.isDark)
        for pw in line.words {
            let mark = marksByWordKey[pw.wordKey]
            if mark == nil && model.recitationHideText && !pw.word.isAyahEnd && !isWordRevealed(pw, model: model) {
                continue
            }

            let wordFont: CTFont
            let wordColor: CGColor
            // Exact `useRecitationMarkColors.ts:35`: red text ONLY while `.mistake` (`.corrected` reverts to default ink while keeping dotted underline).
            if let mark, mark.status == .mistake {
                wordFont = monoFont
                wordColor = unifiedMistakeColor
            } else if model.allahNameHighlightEnabled && model.allahHighlightedWordKeys.contains(pw.wordKey) {
                wordFont = monoFont
                wordColor = allahColor
            } else {
                wordFont = primaryFont
                wordColor = defaultTextColor
            }

            if !CFEqual(wordFont, currentFont) || wordColor != currentColor {
                flushBatch()
                currentFont = wordFont
                currentColor = wordColor
            }

            batchGlyphs.append(contentsOf: pw.glyphs)
            batchPositions.append(contentsOf: pw.positions)
        }
        flushBatch()

        ctx.restoreGState()
    }

    private func fillRoundedRect(ctx: CGContext, rect: CGRect, radius: CGFloat, color: CGColor) {
        let path = UIBezierPath(roundedRect: rect, cornerRadius: radius)
        ctx.saveGState()
        ctx.setFillColor(color)
        ctx.addPath(path.cgPath)
        ctx.fillPath()
        ctx.restoreGState()
    }

    private static func mistakeCGColor(isDark: Bool) -> CGColor {
        if isDark {
            return UIColor(red: 1.0, green: 0x6B / 255.0, blue: 0x6B / 255.0, alpha: 1.0).cgColor
        }
        return UIColor(red: 0xD3 / 255.0, green: 0x2F / 255.0, blue: 0x2F / 255.0, alpha: 1.0).cgColor
    }

    private static func mistakeAyahFlagCGColor(isDark: Bool) -> CGColor {
        if isDark {
            return UIColor(red: 1.0, green: 0x6B / 255.0, blue: 0x6B / 255.0, alpha: 0.22).cgColor
        }
        return UIColor(red: 0xD3 / 255.0, green: 0x2F / 255.0, blue: 0x2F / 255.0, alpha: 0.14).cgColor
    }

    private func addedCaretX(for target: QCFPreparedWord, in line: QCFPreparedLine) -> CGFloat {
        let fontSize = max(10, line.fontSize)
        let half = fontSize * 0.10
        let startRight = target.x + target.width
        var prevLeft: CGFloat? = nil
        for cand in line.words where cand.wordKey != target.wordKey {
            if cand.x >= startRight - 1.0 {
                if let cur = prevLeft {
                    prevLeft = min(cur, cand.x)
                } else {
                    prevLeft = cand.x
                }
            }
        }
        let rawX: CGFloat = {
            if let prevLeft {
                return (startRight + prevLeft) * 0.5
            }
            return startRight + half * 1.5
        }()
        return max(half, min(rawX, bounds.width - half))
    }

    private func drawRecitationMarkOverlays(
        ctx: CGContext,
        line: QCFPreparedLine,
        model: QCFPageRenderModel,
        marksByWordKey: [String: RecitationMistakeSelection],
        addedMarkWordKeys: Set<String>
    ) {
        let fontSize = max(10, line.fontSize)
        let dotWidth = max(1.5, fontSize * 0.07)
        let color = Self.mistakeCGColor(isDark: model.themeSpec.isDark)
        // Underlines and carets hang from the foot of the band.
        let bandBottom = bandRect(line, minX: 0, maxX: 0).maxY

        for pw in line.words where !pw.word.isAyahEnd {
            let band = bandRect(line, minX: pw.x, maxX: pw.x + pw.width)
            if marksByWordKey[pw.wordKey] != nil {
                let y = bandBottom - dotWidth * 0.5
                let startX = band.minX + dotWidth
                let endX = band.maxX - dotWidth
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

            if addedMarkWordKeys.contains(pw.wordKey) {
                let half = fontSize * 0.10
                let caretH = fontSize * 0.28
                let cx = addedCaretX(for: pw, in: line)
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

    private func drawPreparedSurahBanner(
        ctx: CGContext,
        banner: QCFPreparedSurahBanner,
        yTop: CGFloat,
        lineHeight: CGFloat,
        xOrigin: CGFloat,
        width: CGFloat,
        dividerColor: CGColor,
        textColor: CGColor
    ) {
        let centerX = xOrigin + width * 0.5
        let centerY = yTop + (banner.topInset + lineHeight) * 0.5

        if let dividerFont = banner.dividerFont, banner.dividerGlyph != 0 {
            ctx.saveGState()
            ctx.textMatrix = .identity
            ctx.translateBy(x: centerX, y: centerY)
            ctx.scaleBy(x: 1, y: -0.85)
            ctx.setFillColor(dividerColor)
            var gid = banner.dividerGlyph
            var pos = banner.dividerOffset
            CTFontDrawGlyphs(dividerFont, &gid, &pos, 1, ctx)
            ctx.restoreGState()
        }

        if let nameFont = banner.nameFont, banner.nameGlyph != 0 {
            let layerRect = MushafPageGeometry.surahNameLayerRect(
                xOrigin: xOrigin,
                yTop: yTop,
                lineWidth: width,
                lineHeight: lineHeight,
                centerY: centerY,
                ascent: CTFontGetAscent(nameFont),
                descent: CTFontGetDescent(nameFont)
            )
            ctx.saveGState()
            ctx.beginTransparencyLayer(in: layerRect, auxiliaryInfo: nil)
            ctx.saveGState()
            ctx.textMatrix = .identity
            ctx.translateBy(x: centerX, y: centerY)
            ctx.scaleBy(x: 1, y: -1)
            var gid = banner.nameGlyph
            var pos = banner.nameOffset
            CTFontDrawGlyphs(nameFont, &gid, &pos, 1, ctx)
            ctx.restoreGState()
            ctx.setBlendMode(.sourceIn)
            ctx.setFillColor(textColor)
            ctx.fill(layerRect)
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }
    }

    private func drawBasmala(
        ctx: CGContext,
        text: String,
        yTop: CGFloat,
        lineHeight: CGFloat,
        centerX: CGFloat,
        contentWidth: CGFloat,
        textColor: UIColor,
        model: QCFPageRenderModel,
        resolver: BayaanAssetResolver
    ) {
        let basmSize = max(12, (contentWidth / 17000.0) * 1000.0 * 0.9)
        let ct: CTFont
        if let existing = cachedBasmalaCTFont, abs(cachedBasmalaFontSize - basmSize) < 0.05 {
            ct = existing
        } else if let created = resolver.ctFont(filename: "DigitalKhattFont.otf", size: basmSize) {
            cachedBasmalaFontSize = basmSize
            cachedBasmalaCTFont = created
            ct = created
        } else {
            return
        }
        // The calligraphic basmala of the print (`basm` = 1), with the name of Allah and the text weight
        // of the ayah lines (`QCFPage.tsx`).
        if DigitalKhattBasmalaGlyphs.isCanonicalHafsBasmala(text) {
            let ascent = CTFontGetAscent(ct)
            let height = ascent + CTFontGetDescent(ct)
            var highlight: (glyphs: Range<Int>, color: CGColor)?
            if model.allahNameHighlightEnabled,
               let glyphs = DigitalKhattBasmalaGlyphs.allahNameGlyphs(for: "DigitalKhattFont.otf") {
                highlight = (glyphs, UIColor(model.allahNameColor).cgColor)
            }
            let drawn = DigitalKhattBasmalaGlyphs.draw(
                ctx: ctx,
                fontFilename: "DigitalKhattFont.otf",
                fontSize: basmSize,
                centerX: centerX,
                baselineY: yTop + max(0, (lineHeight - height) * 0.5) + ascent,
                color: textColor.cgColor,
                strokeWidth: model.arabicTextWeight.strokeWidth(fontSize: basmSize),
                highlight: highlight,
                resolver: resolver
            )
            if drawn { return }
        }
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.baseWritingDirection = .rightToLeft
        let attr = NSAttributedString(
            string: text,
            attributes: [.font: ct, .foregroundColor: textColor, .paragraphStyle: para]
        )
        let sz = attr.size()
        ctx.saveGState()
        attr.draw(in: CGRect(x: centerX - sz.width * 0.5, y: yTop + (lineHeight - sz.height) * 0.5, width: sz.width + 4, height: sz.height + 4))
        ctx.restoreGState()
        // `NSAttributedString.draw(in:)` mutates CoreGraphics `textMatrix`, which `restoreGState` does NOT undo.
        ctx.textMatrix = .identity
    }
}
#endif
