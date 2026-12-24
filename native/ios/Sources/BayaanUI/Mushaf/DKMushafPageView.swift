import BayaanCoreModels
import CoreGraphics
import CoreText
import Foundation
import SwiftUI

#if os(iOS)
import UIKit
#endif

#if os(iOS)
public struct DKMushafPageView: UIViewRepresentable {
    public let model: DKMushafRenderModel
    public let onToggleImmersive: () -> Void
    public let onTapRecitationMark: (RecitationMistakeSelection) -> Void
    public let onDragSelectStart: (UInt32, VerseKey) -> Bool
    public let onDragSelectUpdate: (UInt32, VerseKey) -> Void
    public let onDragSelectEnd: () -> Void
    public let onDragSelectCancel: () -> Void

    public init(
        model: DKMushafRenderModel,
        onToggleImmersive: @escaping () -> Void,
        onTapRecitationMark: @escaping (RecitationMistakeSelection) -> Void = { _ in },
        onDragSelectStart: @escaping (UInt32, VerseKey) -> Bool,
        onDragSelectUpdate: @escaping (UInt32, VerseKey) -> Void,
        onDragSelectEnd: @escaping () -> Void,
        onDragSelectCancel: @escaping () -> Void = {}
    ) {
        self.model = model
        self.onToggleImmersive = onToggleImmersive
        self.onTapRecitationMark = onTapRecitationMark
        self.onDragSelectStart = onDragSelectStart
        self.onDragSelectUpdate = onDragSelectUpdate
        self.onDragSelectEnd = onDragSelectEnd
        self.onDragSelectCancel = onDragSelectCancel
    }

    /// Source-compatibility initializer (single tap ALWAYS toggles immersive; long-press triggers selection).
    public init(
        model: DKMushafRenderModel,
        onTapWord: @escaping (VerseKey, UInt16) -> Void,
        onLongPressWord: @escaping (VerseKey, UInt16) -> Void,
        onTapEmptySpace: @escaping () -> Void
    ) {
        _ = onTapWord
        self.model = model
        self.onToggleImmersive = onTapEmptySpace
        self.onTapRecitationMark = { _ in }
        self.onDragSelectStart = { _, vk in
            onLongPressWord(vk, 1)
            return false
        }
        self.onDragSelectUpdate = { _, _ in }
        self.onDragSelectEnd = {}
        self.onDragSelectCancel = {}
    }

    public func makeUIView(context: Context) -> DKMushafCanvasUIView {
        let view = DKMushafCanvasUIView()
        view.backgroundColor = .clear
        view.contentMode = .redraw
        view.isOpaque = model.drawsBackground
        view.onToggleImmersive = onToggleImmersive
        view.onTapRecitationMark = onTapRecitationMark
        view.onDragSelectStart = onDragSelectStart
        view.onDragSelectUpdate = onDragSelectUpdate
        view.onDragSelectEnd = onDragSelectEnd
        view.onDragSelectCancel = onDragSelectCancel
        view.model = model
        return view
    }

    public func updateUIView(_ uiView: DKMushafCanvasUIView, context: Context) {
        uiView.onToggleImmersive = onToggleImmersive
        uiView.onTapRecitationMark = onTapRecitationMark
        uiView.onDragSelectStart = onDragSelectStart
        uiView.onDragSelectUpdate = onDragSelectUpdate
        uiView.onDragSelectEnd = onDragSelectEnd
        uiView.onDragSelectCancel = onDragSelectCancel
        if uiView.isOpaque != model.drawsBackground {
            uiView.isOpaque = model.drawsBackground
        }
        if uiView.model != model {
            uiView.model = model
        }
    }
}

public final class DKMushafCanvasUIView: UIView, UIGestureRecognizerDelegate {
    public var model: DKMushafRenderModel? {
        didSet {
            if oldValue?.shapedPage != model?.shapedPage {
                rebuildLineGeometryCache(for: model?.shapedPage)
            }
            setNeedsDisplay()
        }
    }
    public var onToggleImmersive: (() -> Void)?
    public var onTapRecitationMark: ((RecitationMistakeSelection) -> Void)?
    public var onDragSelectStart: ((UInt32, VerseKey) -> Bool)?
    public var onDragSelectUpdate: ((UInt32, VerseKey) -> Void)?
    public var onDragSelectEnd: (() -> Void)?
    public var onDragSelectCancel: (() -> Void)?

    struct LineSlot {
        let line: ShapedLineModel
        let yTop: CGFloat
        let slotHeight: CGFloat
        let xShift: CGFloat
    }

    private struct CTFontCacheKey: Hashable {
        let filename: String
        let sizeTenths: Int
    }

    struct CachedLineGeometry {
        let sortedWords: [ShapedWordRunModel]
        let tightBoundsByWordId: [UInt32: (minX: CGFloat, maxX: CGFloat)]
    }

    private var lastLineSlots: [LineSlot] = []
    private var isDraggingSelection: Bool = false
    private var ctFontCache: [CTFontCacheKey: CTFont] = [:]
    var lineGeometryByLineNumber: [UInt8: CachedLineGeometry] = [:]

    func cachedCTFont(
        filename: String,
        size: CGFloat,
        resolver: BayaanAssetResolver
    ) -> CTFont? {
        let clampedSize = max(1, size)
        let key = CTFontCacheKey(
            filename: filename,
            sizeTenths: Int((clampedSize * 10.0).rounded())
        )
        if let hit = ctFontCache[key] {
            return hit
        }
        guard let font = resolver.ctFont(filename: filename, size: clampedSize) else {
            return nil
        }
        if ctFontCache.count >= 32 {
            ctFontCache.removeAll(keepingCapacity: true)
        }
        ctFontCache[key] = font
        return font
    }

    private func rebuildLineGeometryCache(for page: ShapedPageModel?) {
        lineGeometryByLineNumber.removeAll(keepingCapacity: true)
        guard let page else { return }
        for line in page.lines where line.lineType == .ayah {
            let sorted = line.words.sorted { $0.x < $1.x }
            var boundsByWordId: [UInt32: (minX: CGFloat, maxX: CGFloat)] = [:]
            boundsByWordId.reserveCapacity(line.words.count)
            // Single O(G) pass across glyphs instead of O(W * G) per highlight/overlay pass.
            for g in [line.glyphs, line.fallbackGlyphs].joined() {
                guard let wid = g.wordId else { continue }
                let gw = CGFloat(g.xAdvance)
                guard gw > 0 else { continue }
                let gx = CGFloat(g.x)
                let gxEnd = gx + gw
                if let existing = boundsByWordId[wid] {
                    boundsByWordId[wid] = (min(existing.minX, gx), max(existing.maxX, gxEnd))
                } else {
                    boundsByWordId[wid] = (gx, gxEnd)
                }
            }
            for word in sorted where boundsByWordId[word.wordId] == nil {
                boundsByWordId[word.wordId] = (CGFloat(word.x), CGFloat(word.x + word.width))
            }
            lineGeometryByLineNumber[line.lineNumber] = CachedLineGeometry(
                sortedWords: sorted,
                tightBoundsByWordId: boundsByWordId
            )
        }
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        addGestureRecognizer(tap)

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPressDrag(_:)))
        longPress.minimumPressDuration = 0.40 // Exact `origin/develop` LONG_PRESS_DURATION_MS = 400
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
        // Never fire single-tap simultaneously with long-press or double-tap zoom,
        // and never let long-press drag selection fight scroll-view pan/pinch while zoomed.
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
    /// 1. Check `markAtChar(at:)` -> if user tapped a marked recitation mistake, open `recitation-mistake` sheet.
    /// 2. OTHERWISE -> call `toggleImmersive()`. Single tap NEVER selects a verse or opens a quick bar!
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
            if let hit = hitTestWord(at: pt) {
                isDraggingSelection = onDragSelectStart?(hit.wordId, hit.verseKey) ?? false
            } else {
                isDraggingSelection = false
            }

        case .changed:
            guard isDraggingSelection else { return }
            if let hit = hitTestWord(at: pt) {
                onDragSelectUpdate?(hit.wordId, hit.verseKey)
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

    /// The line a touch is on. The first and last lines also take touches just outside them.
    private func textSlot(atY y: CGFloat) -> LineSlot? {
        let bounds = lastLineSlots.map {
            MushafPageGeometry.LineBounds(yTop: $0.yTop, height: $0.slotHeight, isText: $0.line.lineType == .ayah)
        }
        return MushafPageGeometry.textLine(atY: y, in: bounds, margin: 4).map { lastLineSlots[$0] }
    }

    /// The word of a line whose glyphs are nearest the touch, no farther than `slack` from them.
    private func nearestWord(atX x: CGFloat, in slot: LineSlot, slack: CGFloat) -> ShapedWordRunModel? {
        let words = slot.line.words
        let boxes = words.map { word -> ClosedRange<CGFloat> in
            let bounds = tightWordXBounds(for: word, in: slot.line)
            return bounds.minX...max(bounds.minX, bounds.maxX)
        }
        return MushafPageGeometry.nearestWord(toX: x - slot.xShift, in: boxes, slack: slack).map { words[$0] }
    }

    private func hitTestWord(at point: CGPoint) -> ShapedWordRunModel? {
        textSlot(atY: point.y).flatMap { nearestWord(atX: point.x, in: $0, slack: 44) }
    }

    /// Mirrors `markAtChar()` (`recitationTap.ts:31-52` & Rust `marks.rs:237-244`):
    /// checks non-added marks on the tapped word first ("Red letters come first"), then falls back
    /// to `.added` marks on that same word, and also matches `.added` gap carets within `±10pt`.
    private func markAtPoint(_ point: CGPoint) -> RecitationMistakeSelection? {
        guard let marks = model?.recitationMarks, !marks.isEmpty,
              let slot = textSlot(atY: point.y)
        else { return nil }
        // 1. Direct tap on word body: non-added marks first, then `.added` on the same word
        if let word = nearestWord(atX: point.x, in: slot, slack: 3), !word.isAyahEnd {
            if let hit = marks.first(where: {
                $0.kind != .added
                    && $0.verseKey == word.verseKey
                    && $0.wordPosition == word.position
            }) {
                return hit
            }
            if let added = marks.first(where: {
                $0.kind == .added
                    && $0.verseKey == word.verseKey
                    && $0.wordPosition == word.position
            }) {
                return added
            }
        }
        // 2. Added-word gap caret marks within ±10pt of the leading word boundary (matching SkiaLine.tsx:454-468)
        let gapHalfWidth: CGFloat = 10
        let fontSize = CGFloat(max(10, slot.line.effectiveFontSize))
        for word in slot.line.words where !word.isAyahEnd {
            let caretX = addedCaretX(for: word, in: slot.line, slot: slot, fontSize: fontSize)
            if abs(point.x - caretX) <= gapHalfWidth {
                if let added = marks.first(where: {
                    $0.kind == .added
                        && $0.verseKey == word.verseKey
                        && $0.wordPosition == word.position
                }) {
                    return added
                }
            }
        }
        return nil
    }

    public override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), let model else { return }

        if model.drawsBackground {
            let bgUIColor = UIColor(model.themeSpec.pageSurface(isBookLayout: model.isBookLayout))
            ctx.setFillColor(bgUIColor.cgColor)
            ctx.fill(bounds)
        } else {
            ctx.clear(rect)
        }

        let page = model.shapedPage
        let lines = page.lines
        let resolver = BayaanAssetResolver.shared

        // Exact 604p 15-line vertical & Digital Khatt horizontal geometry (`SkiaPage.tsx:187-189,312`)
        let padTop = model.pagePaddingTop
        let padBottom = model.pagePaddingBottom
        let padH = model.pagePaddingHorizontal
        let contentHeight = max(1, bounds.height - padTop - padBottom)
        let contentWidth = max(1, bounds.width - padH * 2)
        let dkScale = contentWidth / 17000.0
        let dkMargin = 400.0 * dkScale
        let lineWidth = max(1, contentWidth - dkMargin * 2)
        let contentBoxLeft = padH + model.contentMarginLeft
        let lineXOrigin = contentBoxLeft + dkMargin

        let linesPerPage = 15
        let baseLineHeight = contentHeight / CGFloat(linesPerPage)

        // All 4 canonical renderers are strictly 604 pages (opening pages 1-2 vertically centered).
        let isShortCentered = page.pageNumber <= 2
        let totalBlockHeight = CGFloat(max(1, lines.count)) * baseLineHeight
        let startY: CGFloat = isShortCentered
            ? padTop + max(0, (contentHeight - totalBlockHeight) * 0.5)
            : padTop

        // Horizontal shift aligning Rust's shaped coordinates (`0..viewportWidth`) into `lineXOrigin..lineXOrigin+lineWidth`
        let shapedViewportW = CGFloat(max(1, page.viewportWidth))
        let xShift = lineXOrigin + max(0, (lineWidth - shapedViewportW) * 0.5)

        var slots: [LineSlot] = []
        slots.reserveCapacity(lines.count)
        for (idx, line) in lines.enumerated() {
            let slotIndex = isShortCentered ? idx : max(0, Int(line.lineNumber) - 1)
            let yTop = startY + CGFloat(slotIndex) * baseLineHeight
            slots.append(LineSlot(line: line, yTop: yTop, slotHeight: baseLineHeight, xShift: xShift))
        }
        lastLineSlots = slots

        let textColor = UIColor(model.themeSpec.text).cgColor
        // Exact `origin/develop` (`main.tsx:360`, `SkiaSurahHeader.tsx:49`): 100% opacity `textSecondary`
        let dividerColor = UIColor(model.themeSpec.textSecondary).cgColor
        let fontFilename = BayaanSurahHeaderGlyphs.fontFilename(for: model.renderer, rewayah: model.rewayah)
        // Pre-index line overlays O(N) once per draw pass (zero UniFFI calls!)
        let rewayahDiffWordIds: Set<UInt32> = {
            guard model.showRewayahDiffs, model.rewayah != .hafs, let diffs = model.rewayahDiffs else {
                return []
            }
            return Set(diffs.wordDiffs.map(\.wordId))
        }()
        let rewayahDiffBgColor: CGColor = {
            let argb = model.rewayahDiffs?.diffBackgroundArgb ?? 0x4DFF_6B35
            return Self.cgColor(argb: argb)
        }()
        let silahByLine: [UInt8: [RewayahSilahSpanModel]] = {
            guard model.showRewayahDiffs, model.rewayah != .hafs, let diffs = model.rewayahDiffs else {
                return [:]
            }
            return Dictionary(grouping: diffs.silahSpans, by: \.lineNumber)
        }()
        let allahByLine: [UInt8: LineAllahNameSpansModel] = {
            var map: [UInt8: LineAllahNameSpansModel] = [:]
            for entry in model.allahNameSpans {
                map[entry.lineNumber] = entry
            }
            return map
        }()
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

        // 1. Optional embedded page chrome labels
        if !model.headerSurahName.isEmpty || !model.headerJuzLabel.isEmpty {
            drawPageChromeLabels(
                ctx: ctx,
                model: model,
                padTop: padTop,
                padBottom: padBottom,
                padH: padH + (model.isBookLayout ? 14 : 6)
            )
        }

        // 2. Draw exact layered highlight bands behind glyphs
        for slot in slots where slot.line.lineType == .ayah {
            drawHighlights(
                ctx: ctx,
                slot: slot,
                model: model,
                rewayahDiffWordIds: rewayahDiffWordIds,
                rewayahDiffBgColor: rewayahDiffBgColor,
                addedMarkWordKeys: addedMarkWordKeys
            )
        }

        for slot in slots {
            guard let extent = slot.line.recitedBasmalaExtent(surah: model.playingBasmalaSurah) else { continue }
            let rect = CGRect(
                x: slot.xShift + extent.lowerBound,
                y: slot.yTop,
                width: extent.upperBound - extent.lowerBound,
                height: slot.slotHeight
            )
            fillRoundedRect(ctx: ctx, rect: rect, radius: 4, color: UIColor(model.themeSpec.activeVerseFill).cgColor)
        }

        // 3. Draw every line: Surah Header or HarfBuzz Digital Khatt glyphs
        let tajweedAllowed = model.tajweedEnabled && model.rewayah == .hafs
        for slot in slots {
            let line = slot.line
            switch line.lineType {
            case .surahName:
                drawSurahHeader(
                    ctx: ctx,
                    pageNumber: page.pageNumber,
                    surahNumber: line.surahNumber ?? 1,
                    yTop: slot.yTop,
                    yPosRelativeToContentTop: slot.yTop - padTop,
                    lineHeight: slot.slotHeight,
                    xOrigin: lineXOrigin,
                    lineWidth: lineWidth,
                    dividerColor: dividerColor,
                    nameColor: textColor,
                    resolver: resolver
                )

            case .basmallah, .ayah:
                drawShapedLineGlyphs(
                    ctx: ctx,
                    slot: slot,
                    model: model,
                    fontFilename: fontFilename,
                    defaultColor: textColor,
                    tajweedEnabled: tajweedAllowed,
                    silahSpans: silahByLine[line.lineNumber] ?? [],
                    allahLineSpans: allahByLine[line.lineNumber],
                    marksByWordKey: marksByWordKey,
                    resolver: resolver
                )
                if line.lineType == .ayah && (!marksByWordKey.isEmpty || !addedMarkWordKeys.isEmpty) {
                    drawRecitationMarkOverlays(
                        ctx: ctx,
                        slot: slot,
                        model: model,
                        marksByWordKey: marksByWordKey,
                        addedMarkWordKeys: addedMarkWordKeys
                    )
                }
            }
        }
    }
}
#endif
