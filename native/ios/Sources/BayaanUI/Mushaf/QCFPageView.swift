import BayaanCoreModels
import CoreGraphics
import CoreText
import Foundation
import os
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - QCF 1440 (`qcf_v2`) Render Input Model

/// Immutable render descriptor for a single QCF 1440 (`COLR`/`CPAL`) page.
///
/// All layout (`layoutQcfPageFromFontFile` / `layoutQcfPageByNumber`), font patching (`patchQcfFontVariant`),
/// and CoreText glyph/position resolution execute **OFF the main thread** in `QCFPreparedLayoutBuilder`,
/// leaving `QCFCanvasUIView.draw(_:)` strictly **ZERO UniFFI calls** and batched `CTFontDrawGlyphs` per run
/// for sustained 120 Hz scrolling.
public struct QCFPageRenderModel: Equatable {
    public let pageNumber: UInt16
    public let themeSpec: MushafReadingThemeSpec
    public let tajweedEnabled: Bool
    public let activePlayingVerse: VerseKey?
    public let activeWordPosition: UInt16?
    public let selectedVerse: VerseKey?
    public let selectedVerseKeys: Set<VerseKey>
    public let searchHighlightedVerse: VerseKey?
    public let searchHighlightedWordPosition: UInt16?
    public let searchHighlightedWords: Set<UInt16>
    public let highlightsByVerse: [VerseKey: VerseHighlight]
    public let bookmarkedVerses: Set<VerseKey>
    public let verseBands: MushafVerseBands
    public let playingBasmalaSurah: UInt16?
    public let themeZebraVerses: Set<VerseKey>
    public let allahNameHighlightEnabled: Bool
    public let allahNameColor: Color
    public let allahHighlightedWordKeys: Set<String>
    public let arabicTextWeight: MushafTextWeight
    public let pagePaddingTop: CGFloat
    public let pagePaddingBottom: CGFloat
    public let pagePaddingHorizontal: CGFloat
    public let contentMarginLeft: CGFloat
    public let centerOpeningPages: Bool
    public let basmalaText: String
    public let drawsBackground: Bool
    public let recitationWordStatuses: [String: HifzWordStatus]
    public let recitationMarks: [RecitationMistakeSelection]
    public let recitationFlaggedAyahs: Set<VerseKey>
    public let recitationHideText: Bool
    public let recitationRevealedWords: Set<String>
    public let recitationRevealedThrough: HifzRevealedThrough?

    public var primaryVariant: QcfFontVariantKind {
        QcfFontVariantKind.resolved(tajweedEnabled: tajweedEnabled, isDarkTextLight: themeSpec.isDark)
    }

    public var needsMonoOverrideFont: Bool {
        guard primaryVariant != .v4Mono else { return false }
        let hasAllahOverrides = allahNameHighlightEnabled && !allahHighlightedWordKeys.isEmpty
        let hasMistakeOverrides = recitationMarks.contains { $0.kind != .added && $0.status == .mistake }
        return hasAllahOverrides || hasMistakeOverrides
    }

    public init(
        pageNumber: UInt16,
        themeSpec: MushafReadingThemeSpec,
        tajweedEnabled: Bool,
        activePlayingVerse: VerseKey? = nil,
        activeWordPosition: UInt16? = nil,
        selectedVerse: VerseKey? = nil,
        selectedVerseKeys: Set<VerseKey> = [],
        searchHighlightedVerse: VerseKey? = nil,
        searchHighlightedWordPosition: UInt16? = nil,
        searchHighlightedWords: Set<UInt16> = [],
        highlightsByVerse: [VerseKey: VerseHighlight] = [:],
        bookmarkedVerses: Set<VerseKey> = [],
        verseBands: MushafVerseBands? = nil,
        playingBasmalaSurah: UInt16? = nil,
        themeZebraVerses: Set<VerseKey> = [],
        allahNameHighlightEnabled: Bool = false,
        allahNameColor: Color = .clear,
        allahHighlightedWordKeys: Set<String> = [],
        arabicTextWeight: MushafTextWeight = .normal,
        pagePaddingTop: CGFloat = 8,
        pagePaddingBottom: CGFloat = 8,
        pagePaddingHorizontal: CGFloat = 10,
        contentMarginLeft: CGFloat = 0,
        centerOpeningPages: Bool = true,
        basmalaText: String = "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ",
        drawsBackground: Bool = true,
        recitationWordStatuses: [String: HifzWordStatus] = [:],
        recitationMarks: [RecitationMistakeSelection] = [],
        recitationFlaggedAyahs: Set<VerseKey> = [],
        recitationHideText: Bool = false,
        recitationRevealedWords: Set<String> = [],
        recitationRevealedThrough: HifzRevealedThrough? = nil
    ) {
        self.pageNumber = pageNumber
        self.themeSpec = themeSpec
        self.tajweedEnabled = tajweedEnabled
        self.activePlayingVerse = activePlayingVerse
        self.activeWordPosition = activeWordPosition
        self.selectedVerse = selectedVerse
        self.selectedVerseKeys = selectedVerseKeys
        self.searchHighlightedVerse = searchHighlightedVerse
        self.searchHighlightedWordPosition = searchHighlightedWordPosition
        self.searchHighlightedWords = searchHighlightedWords
        self.highlightsByVerse = highlightsByVerse
        self.bookmarkedVerses = bookmarkedVerses
        self.verseBands = verseBands ?? MushafVerseBands(
            activePlayingVerse: activePlayingVerse,
            selectedVerse: selectedVerse,
            selectedVerseKeys: selectedVerseKeys,
            highlightsByVerse: highlightsByVerse,
            bookmarkedVerses: bookmarkedVerses
        )
        self.playingBasmalaSurah = playingBasmalaSurah
        self.themeZebraVerses = themeZebraVerses
        self.allahNameHighlightEnabled = allahNameHighlightEnabled
        self.allahNameColor = allahNameColor
        self.allahHighlightedWordKeys = allahHighlightedWordKeys
        self.arabicTextWeight = arabicTextWeight
        self.pagePaddingTop = pagePaddingTop
        self.pagePaddingBottom = pagePaddingBottom
        self.pagePaddingHorizontal = pagePaddingHorizontal
        self.contentMarginLeft = contentMarginLeft
        self.centerOpeningPages = centerOpeningPages
        self.basmalaText = basmalaText
        self.drawsBackground = drawsBackground
        self.recitationWordStatuses = recitationWordStatuses
        self.recitationMarks = recitationMarks
        self.recitationFlaggedAyahs = recitationFlaggedAyahs
        self.recitationHideText = recitationHideText
        self.recitationRevealedWords = recitationRevealedWords
        self.recitationRevealedThrough = recitationRevealedThrough
    }
}

// MARK: - Precomputed Off-Main-Thread QCF Layout & 24-Entry LRU Cache

/// Pre-resolved single QCF word ready for O(1) hit-testing and batched `CTFontDrawGlyphs`.
public struct QCFPreparedWord: @unchecked Sendable {
    public let word: QcfWordModel
    public let x: CGFloat
    public let width: CGFloat
    public let glyphs: [CGGlyph]
    public let positions: [CGPoint]
    public let wordKey: String

    public init(word: QcfWordModel, x: CGFloat, width: CGFloat, glyphs: [CGGlyph], positions: [CGPoint]) {
        self.word = word
        self.x = x
        self.width = width
        self.glyphs = glyphs
        self.positions = positions
        self.wordKey = "\(word.surah):\(word.ayah):\(word.position)"
    }
}

/// Pre-resolved Surah header ornament & calligraphic name glyphs computed OFF-main.
public struct QCFPreparedSurahBanner: @unchecked Sendable {
    public let dividerFont: CTFont?
    public let dividerGlyph: CGGlyph
    public let dividerOffset: CGPoint
    public let nameFont: CTFont?
    public let nameGlyph: CGGlyph
    public let nameOffset: CGPoint
}

/// Pre-resolved single QCF line (Surah banner, Basmala, or Ayah line with precomputed CTFonts & glyphs).
public struct QCFPreparedLine: @unchecked Sendable {
    public let lineIndex: Int
    public let lineNumber: UInt8
    public let lineType: MushafLineType
    public let surahNumber: UInt16?
    public let yTop: CGFloat
    public let height: CGFloat
    public let baseline: CGFloat
    public let fontSize: CGFloat
    public let primaryDrawFont: CTFont?
    public let monoDrawFont: CTFont?
    public let preparedBanner: QCFPreparedSurahBanner?
    public let words: [QCFPreparedWord]
}

/// Precomputed off-main-thread geometry + CoreText glyph tables for one QCF page at a viewport size.
public struct QCFPreparedPageSnapshot: @unchecked Sendable {
    public let cacheKey: String
    public let pageNumber: UInt16
    public let variant: QcfFontVariantKind
    public let hasMonoOverrideFont: Bool
    public let contentWidth: CGFloat
    public let contentHeight: CGFloat
    public let lineLeft: CGFloat
    public let lineWidth: CGFloat
    public let lines: [QCFPreparedLine]
}

/// Thread-safe 24-entry LRU cache of off-main-thread prepared QCF page snapshots.
public final class QCFPreparedLayoutCache: @unchecked Sendable {
    public static let shared = QCFPreparedLayoutCache()
    public static let capacity = 24

    private let lock = NSLock()
    private var entries: [String: QCFPreparedPageSnapshot] = [:]
    private var lruOrder: [String] = []

    private init() {}

    public func get(_ key: String) -> QCFPreparedPageSnapshot? {
        lock.withLock {
            guard let snap = entries[key] else { return nil }
            if let idx = lruOrder.firstIndex(of: key) {
                lruOrder.remove(at: idx)
            }
            lruOrder.append(key)
            return snap
        }
    }

    public func put(_ snapshot: QCFPreparedPageSnapshot) {
        lock.withLock {
            let key = snapshot.cacheKey
            entries[key] = snapshot
            if let idx = lruOrder.firstIndex(of: key) {
                lruOrder.remove(at: idx)
            }
            lruOrder.append(key)
            while lruOrder.count > Self.capacity {
                let oldest = lruOrder.removeFirst()
                entries.removeValue(forKey: oldest)
            }
        }
    }

    public func clear() {
        lock.withLock {
            entries.removeAll(keepingCapacity: false)
            lruOrder.removeAll(keepingCapacity: false)
        }
    }
}

/// Off-main-thread QCF layout & CoreText glyph builder (`bayaan-mushaf::layout_qcf_page_from_font_file`).
public enum QCFPreparedLayoutBuilder {
    public static let qcfLineWidthRatio: CGFloat = 16200.0 / 17000.0

    public static func cacheKey(
        pageNumber: UInt16,
        variant: QcfFontVariantKind,
        needsMono: Bool,
        viewportSize: CGSize,
        padTop: CGFloat,
        padBottom: CGFloat,
        padH: CGFloat,
        marginLeft: CGFloat,
        centerOpeningPages: Bool
    ) -> String {
        let w = Int(viewportSize.width.rounded())
        let h = Int(viewportSize.height.rounded())
        let pt = Int(padTop.rounded())
        let pb = Int(padBottom.rounded())
        let ph = Int(padH.rounded())
        let ml = Int(marginLeft.rounded())
        return "p\(pageNumber)|\(variant.rawValue)|m\(needsMono ? 1 : 0)|\(w)x\(h)|\(pt),\(pb),\(ph),\(ml)|c\(centerOpeningPages ? 1 : 0)"
    }

    /// Executes 100% OFF the main thread: ensures QCF V4 font(s), runs Rust single-parse `ttf-parser`
    /// layout, and pre-resolves every `CTFont`, `CGGlyph`, and RTL `CGPoint` so `draw(_:)` is pure GPU/CG blitting.
    public static func prepareOffMain(
        pageNumber: UInt16,
        variant: QcfFontVariantKind,
        needsMonoOverride: Bool,
        viewportSize: CGSize,
        padTop: CGFloat,
        padBottom: CGFloat,
        padH: CGFloat,
        marginLeft: CGFloat,
        centerOpeningPages: Bool,
        dataSource: (any MushafStudyDataSource)?,
        downloadExecutor: BayaanDownloadExecutor?
    ) async throws -> QCFPreparedPageSnapshot {
        let key = cacheKey(
            pageNumber: pageNumber,
            variant: variant,
            needsMono: needsMonoOverride,
            viewportSize: viewportSize,
            padTop: padTop,
            padBottom: padBottom,
            padH: padH,
            marginLeft: marginLeft,
            centerOpeningPages: centerOpeningPages
        )
        if let cached = QCFPreparedLayoutCache.shared.get(key) {
            return cached
        }

        // 1. Ensure primary typeface (downloads `Documents/qcf-fonts/p{page}-v4.ttf` via M1 executor if needed).
        let primaryHandle = try await QCFV4FontCache.shared.ensureTypeface(
            page: pageNumber,
            variant: variant,
            dataSource: dataSource,
            downloadExecutor: downloadExecutor
        )

        // 2. Optionally load `v4-mono` alongside `v4`/`v4-dark` when Allah/Rabb or mistake color overrides exist.
        var monoHandle: QCFTypefaceHandle? = nil
        if needsMonoOverride && variant != .v4Mono {
            monoHandle = try? await QCFV4FontCache.shared.ensureTypeface(
                page: pageNumber,
                variant: .v4Mono,
                dataSource: dataSource,
                downloadExecutor: downloadExecutor
            )
        }

        // 3. Kick off neighbor prefetch `[+1, -1, +2, -2, +3, -3]` at `.utility` priority.
        QCFV4FontCache.shared.prefetchNeighbors(
            around: pageNumber,
            variant: variant,
            dataSource: dataSource,
            downloadExecutor: downloadExecutor
        )

        // 4. Perform Rust layout + CoreText glyph resolution strictly on a detached worker thread.
        let snapshot: QCFPreparedPageSnapshot = try await Task.detached(priority: .userInitiated) {
            guard let pageData = dataSource?.qcfGetPage(pageNumber: pageNumber) else {
                throw QCFV4FontError.downloadFailed("QCF page \(pageNumber) metadata unavailable")
            }

            let contentWidth = max(1, viewportSize.width - padH * 2)
            let contentHeight = max(1, viewportSize.height - padTop - padBottom)
            let contentMarginLeft = padH + marginLeft
            let baseLineHeight = contentHeight / 15.0
            let lineWidth = contentWidth * qcfLineWidthRatio
            let lineLeft = contentMarginLeft + (contentWidth - lineWidth) * 0.5

            // Single-parse Rust `ttf-parser` hmtx layout (zero CoreText font measurement round-trips!)
            var placedLines = dataSource?.layoutQcfPageFromFontFile(
                pageNumber: pageNumber,
                fontPath: primaryHandle.localFilePath,
                contentWidth: Float(contentWidth),
                contentHeight: Float(contentHeight),
                contentMarginLeft: Float(contentMarginLeft),
                paddingTop: Float(padTop),
                baseLineHeight: Float(baseLineHeight),
                centerOpeningPages: centerOpeningPages
            ) ?? []

            if placedLines.isEmpty {
                let rawBytes = try? Data(contentsOf: URL(fileURLWithPath: primaryHandle.localFilePath))
                placedLines = dataSource?.layoutQcfPageByNumber(
                    pageNumber: pageNumber,
                    fontTtfBytes: rawBytes,
                    contentWidth: Float(contentWidth),
                    contentHeight: Float(contentHeight),
                    contentMarginLeft: Float(contentMarginLeft),
                    paddingTop: Float(padTop),
                    baseLineHeight: Float(baseLineHeight),
                    centerOpeningPages: centerOpeningPages
                ) ?? []
            }

            let refCTFont = CTFontCreateWithGraphicsFont(primaryHandle.cgFont, 1000.0, nil, nil)
            var preparedLines: [QCFPreparedLine] = []
            preparedLines.reserveCapacity(placedLines.count)

            for placed in placedLines {
                let idx = Int(placed.lineIndex)
                guard idx >= 0, idx < pageData.lines.count else { continue }
                let line = pageData.lines[idx]
                let yTop = CGFloat(placed.yTop)
                let height = CGFloat(placed.height)
                let baseline = CGFloat(placed.baseline)
                let fontSize = CGFloat(max(8, placed.fontSize))

                if placed.lineType == .surahName || placed.lineType == .basmallah {
                    let surahNum = placed.surahNumber ?? line.surahNumber
                    let banner: QCFPreparedSurahBanner? = placed.lineType == .surahName
                        ? Self.prepareSurahBannerOffMain(
                            surahNumber: surahNum ?? 1,
                            lineWidth: lineWidth,
                            lineHeight: height
                        )
                        : nil
                    preparedLines.append(
                        QCFPreparedLine(
                            lineIndex: idx,
                            lineNumber: placed.lineNumber,
                            lineType: placed.lineType,
                            surahNumber: surahNum,
                            yTop: yTop,
                            height: height,
                            baseline: baseline,
                            fontSize: fontSize,
                            primaryDrawFont: nil,
                            monoDrawFont: nil,
                            preparedBanner: banner,
                            words: []
                        )
                    )
                    continue
                }

                let primaryDrawFont = CTFontCreateWithGraphicsFont(primaryHandle.cgFont, fontSize, nil, nil)
                let monoDrawFont = monoHandle.map { CTFontCreateWithGraphicsFont($0.cgFont, fontSize, nil, nil) }

                var preparedWords: [QCFPreparedWord] = []
                preparedWords.reserveCapacity(line.words.count)

                for (wIdx, word) in line.words.enumerated() {
                    guard wIdx < placed.wordXs.count, wIdx < placed.wordWidths.count else { continue }
                    let wLeft = CGFloat(placed.wordXs[wIdx])
                    let wWidth = CGFloat(placed.wordWidths[wIdx])

                    let utf16 = Array(word.glyph.utf16)
                    guard !utf16.isEmpty else { continue }

                    var gids = [CGGlyph](repeating: 0, count: utf16.count)
                    CTFontGetGlyphsForCharacters(refCTFont, utf16, &gids, utf16.count)
                    var advs = [CGSize](repeating: .zero, count: utf16.count)
                    CTFontGetAdvancesForGlyphs(refCTFont, .horizontal, gids, &advs, utf16.count)

                    // Build RTL visual glyph order starting at `wLeft` (exact `QCFPageLayout.ts` parity).
                    var orderedGlyphs: [CGGlyph] = []
                    var orderedPositions: [CGPoint] = []
                    orderedGlyphs.reserveCapacity(gids.count)
                    orderedPositions.reserveCapacity(gids.count)
                    var gx = wLeft
                    for k in stride(from: gids.count - 1, through: 0, by: -1) {
                        orderedGlyphs.append(gids[k])
                        orderedPositions.append(CGPoint(x: gx, y: 0))
                        gx += (advs[k].width / 1000.0) * fontSize
                    }

                    preparedWords.append(
                        QCFPreparedWord(
                            word: word,
                            x: wLeft,
                            width: wWidth,
                            glyphs: orderedGlyphs,
                            positions: orderedPositions
                        )
                    )
                }

                preparedLines.append(
                    QCFPreparedLine(
                        lineIndex: idx,
                        lineNumber: placed.lineNumber,
                        lineType: placed.lineType,
                        surahNumber: placed.surahNumber ?? line.surahNumber,
                        yTop: yTop,
                        height: height,
                        baseline: baseline,
                        fontSize: fontSize,
                        primaryDrawFont: primaryDrawFont,
                        monoDrawFont: monoDrawFont,
                        preparedBanner: nil,
                        words: preparedWords
                    )
                )
            }

            let snap = QCFPreparedPageSnapshot(
                cacheKey: key,
                pageNumber: pageNumber,
                variant: variant,
                hasMonoOverrideFont: monoHandle != nil,
                contentWidth: contentWidth,
                contentHeight: contentHeight,
                lineLeft: lineLeft,
                lineWidth: lineWidth,
                lines: preparedLines
            )
            QCFPreparedLayoutCache.shared.put(snap)
            return snap
        }.value

        return snapshot
    }

    private static func prepareSurahBannerOffMain(
        surahNumber: UInt16,
        lineWidth: CGFloat,
        lineHeight: CGFloat
    ) -> QCFPreparedSurahBanner {
        let resolver = BayaanAssetResolver.shared
        var scaledDivider = lineHeight
        var dividerFont: CTFont?
        var dividerGlyph: CGGlyph = 0
        var dividerOffset = CGPoint.zero

        if let probe = resolver.ctFont(filename: "quran-common.ttf", size: 100) {
            var ch = BayaanSurahHeaderGlyphs.dividerChar
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(probe, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(probe, .horizontal, &gid, &adv, 1)
                if adv.width > 0 {
                    scaledDivider = 100.0 * (lineWidth / adv.width)
                }
                if let f = resolver.ctFont(filename: "quran-common.ttf", size: scaledDivider) {
                    let bbox = CTFontGetBoundingRectsForGlyphs(f, .horizontal, &gid, nil, 1)
                    dividerFont = f
                    dividerGlyph = gid
                    dividerOffset = CGPoint(x: -(bbox.origin.x + bbox.width * 0.5), y: -(bbox.origin.y + bbox.height * 0.5))
                }
            }
        }

        var nameFont: CTFont?
        var nameGlyph: CGGlyph = 0
        var nameOffset = CGPoint.zero
        if let scalar = BayaanSurahHeaderGlyphs.qcfScalar(for: max(1, min(114, surahNumber))),
           let qcf = resolver.ctFont(filename: "surah-name-qcf.ttf", size: scaledDivider * 0.40) {
            var ch = UniChar(scalar.value)
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(qcf, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(qcf, .horizontal, &gid, &adv, 1)
                let qAsc = CTFontGetAscent(qcf)
                let qDesc = CTFontGetDescent(qcf)
                nameFont = qcf
                nameGlyph = gid
                nameOffset = CGPoint(x: -adv.width * 0.5, y: -(qAsc - qDesc) * 0.5)
            }
        }

        return QCFPreparedSurahBanner(
            dividerFont: dividerFont,
            dividerGlyph: dividerGlyph,
            dividerOffset: dividerOffset,
            nameFont: nameFont,
            nameGlyph: nameGlyph,
            nameOffset: nameOffset
        )
    }
}

// MARK: - Touches

extension QCFPreparedPageSnapshot {
    /// The ayah line whose slot holds `y`.
    func textLine(atY y: CGFloat) -> QCFPreparedLine? {
        let bounds = lines.map {
            MushafPageGeometry.LineBounds(yTop: $0.yTop, height: $0.height, isText: $0.lineType == .ayah)
        }
        return MushafPageGeometry.textLine(atY: y, in: bounds).map { lines[$0] }
    }

    /// The word under a touch (`qcfWordAt`, `QCFPageLayout.ts`): the nearest one on the line `point` is on,
    /// or nil off the text.
    func word(at point: CGPoint) -> QCFPreparedWord? {
        guard let line = textLine(atY: point.y) else { return nil }
        let boxes = line.words.map { $0.x...($0.x + max(0, $0.width)) }
        let slack = MushafPageGeometry.qcfWordSlack(words: boxes, fontSize: line.fontSize)
        return MushafPageGeometry.nearestWord(toX: point.x, in: boxes, slack: slack).map { line.words[$0] }
    }
}

// MARK: - SwiftUI Wrapper (Loading / Exact Offline Retry Placeholder / 120 Hz QCF Canvas)

/// Native SwiftUI QCF 1440 (`qcf_v2`) page host matching `origin/develop` `QCFPage.tsx` 1:1:
/// - Off-main-thread font download + Rust `ttf-parser` layout + CoreText glyph preparation.
/// - Zero silent fallback to `DigitalKhattFont.otf` on Hafs QCF pages when offline.
/// - Exact offline / error placeholder (`reader:mushaf.pageLoadFailed` + `"Try Again"` button).
/// - Exact `origin/develop` single-tap & 400ms long-press + forward drag gestures.
public struct QCFPageView: View {
    @Environment(\.bayaanLanguage) private var language

    public let model: QCFPageRenderModel
    public let dataSource: (any MushafStudyDataSource)?
    public let downloadExecutor: BayaanDownloadExecutor?
    public let onToggleImmersive: () -> Void
    public let onTapRecitationMark: (RecitationMistakeSelection) -> Void
    public let onDragSelectStart: (UInt32, VerseKey) -> Bool
    public let onDragSelectUpdate: (UInt32, VerseKey) -> Void
    public let onDragSelectEnd: () -> Void
    public let onDragSelectCancel: () -> Void
    public let engine: (any BayaanEngineProtocol)?

    private nonisolated static let logger = Logger(subsystem: "com.bayaan.app", category: "QCFPage")

    @State private var snapshot: QCFPreparedPageSnapshot?
    @State private var loadFailed: Bool = false
    @State private var isLoading: Bool = true
    @State private var retryNonce: Int = 0
    @State private var lastMeasuredSize: CGSize = .zero

    public init(
        model: QCFPageRenderModel,
        dataSource: (any MushafStudyDataSource)?,
        downloadExecutor: BayaanDownloadExecutor?,
        onToggleImmersive: @escaping () -> Void,
        onTapRecitationMark: @escaping (RecitationMistakeSelection) -> Void = { _ in },
        onDragSelectStart: @escaping (UInt32, VerseKey) -> Bool,
        onDragSelectUpdate: @escaping (UInt32, VerseKey) -> Void,
        onDragSelectEnd: @escaping () -> Void,
        onDragSelectCancel: @escaping () -> Void = {},
        engine: (any BayaanEngineProtocol)? = nil
    ) {
        self.model = model
        self.dataSource = dataSource
        self.downloadExecutor = downloadExecutor
        self.onToggleImmersive = onToggleImmersive
        self.onTapRecitationMark = onTapRecitationMark
        self.onDragSelectStart = onDragSelectStart
        self.onDragSelectUpdate = onDragSelectUpdate
        self.onDragSelectEnd = onDragSelectEnd
        self.onDragSelectCancel = onDragSelectCancel
        self.engine = engine
    }

    private var activeLanguage: LanguageCode {
        engine?.currentLanguage() ?? language
    }

    private var isRTL: Bool {
        engine?.isLanguageRTL(activeLanguage) ?? activeLanguage.isRTL
    }

    private func t(
        _ key: String,
        params: [TranslationParam] = [],
        fallbackEn: String,
        fallbackAr: String
    ) -> String {
        if let engine {
            let val = params.isEmpty
                ? engine.translateLocalized(key, localizeDigits: true)
                : engine.translateWithLocalized(key: key, params: params, localizeDigits: true)
            if !val.isEmpty && val != key {
                return val
            }
        }
        return isRTL ? fallbackAr : fallbackEn
    }

    private struct PreparationTrigger: Equatable {
        let pageNumber: UInt16
        let variant: QcfFontVariantKind
        let needsMono: Bool
        let widthInt: Int
        let heightInt: Int
        let padTopInt: Int
        let padBottomInt: Int
        let padHInt: Int
        let marginLeftInt: Int
        let centerOpeningPages: Bool
        let retryNonce: Int
    }

    public var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let trigger = PreparationTrigger(
                pageNumber: model.pageNumber,
                variant: model.primaryVariant,
                needsMono: model.needsMonoOverrideFont,
                widthInt: Int(size.width.rounded()),
                heightInt: Int(size.height.rounded()),
                padTopInt: Int(model.pagePaddingTop.rounded()),
                padBottomInt: Int(model.pagePaddingBottom.rounded()),
                padHInt: Int(model.pagePaddingHorizontal.rounded()),
                marginLeftInt: Int(model.contentMarginLeft.rounded()),
                centerOpeningPages: model.centerOpeningPages,
                retryNonce: retryNonce
            )

            ZStack {
                if model.drawsBackground {
                    model.themeSpec.background
                }

                #if os(iOS)
                if let snapshot, snapshot.pageNumber == model.pageNumber {
                    QCFCanvasRepresentable(
                        snapshot: snapshot,
                        model: model,
                        onToggleImmersive: onToggleImmersive,
                        onTapRecitationMark: onTapRecitationMark,
                        onDragSelectStart: onDragSelectStart,
                        onDragSelectUpdate: onDragSelectUpdate,
                        onDragSelectEnd: onDragSelectEnd,
                        onDragSelectCancel: onDragSelectCancel
                    )
                    .frame(width: size.width, height: size.height)
                    .accessibilityIdentifier("qcf_page_canvas_\(model.pageNumber)")
                } else if loadFailed {
                    offlineRetryPlaceholder()
                        .accessibilityIdentifier("qcf_page_offline_\(model.pageNumber)")
                } else {
                    let pageDigits = MushafMetadata.localizedDigits(Int(model.pageNumber), language: activeLanguage)
                    let loadingLabel = t(
                        "common:labels.pageNumber",
                        params: [TranslationParam(key: "number", value: "\(model.pageNumber)")],
                        fallbackEn: "Page \(model.pageNumber)",
                        fallbackAr: "صفحة \(pageDigits)"
                    )
                    VStack(spacing: 10) {
                        ProgressView()
                            .tint(model.themeSpec.accent)
                        Text(loadingLabel)
                            .font(BayaanFont.ui(size: 12, weight: .medium, language: activeLanguage))
                            .foregroundStyle(model.themeSpec.textSecondary.opacity(0.65))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onToggleImmersive()
                    }
                    .accessibilityIdentifier("qcf_page_loading_\(model.pageNumber)")
                }
                #else
                offlineRetryPlaceholder()
                #endif
            }
            .task(id: trigger) {
                guard size.width >= 32, size.height >= 32 else { return }
                await loadSnapshotOffMain(size: size)
            }
        }
    }

    @ViewBuilder
    private func offlineRetryPlaceholder() -> some View {
        let theme = model.themeSpec
        let failedTitle = t(
            "reader:mushaf.pageLoadFailed",
            fallbackEn: "Unable to load this page.",
            fallbackAr: "تعذّر تحميل هذه الصفحة."
        )
        let tryAgainLabel = t(
            "common:actions.tryAgain",
            fallbackEn: "Try again",
            fallbackAr: "حاول مجددًا"
        )
        VStack(spacing: 14) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(theme.textSecondary.opacity(0.75))

            Text(failedTitle)
                .font(BayaanFont.ui(size: 16, weight: .semibold, language: activeLanguage))
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            Button {
                loadFailed = false
                isLoading = true
                retryNonce &+= 1
            } label: {
                Text(tryAgainLabel)
                    .font(BayaanFont.ui(size: 14, weight: .semibold, language: activeLanguage))
                    .foregroundStyle(theme.background)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 10)
                    .background(theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("qcf_retry_button")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
        .contentShape(Rectangle())
        .onTapGesture {
            onToggleImmersive()
        }
    }

    @MainActor
    private func loadSnapshotOffMain(size: CGSize) async {
        let key = QCFPreparedLayoutBuilder.cacheKey(
            pageNumber: model.pageNumber,
            variant: model.primaryVariant,
            needsMono: model.needsMonoOverrideFont,
            viewportSize: size,
            padTop: model.pagePaddingTop,
            padBottom: model.pagePaddingBottom,
            padH: model.pagePaddingHorizontal,
            marginLeft: model.contentMarginLeft,
            centerOpeningPages: model.centerOpeningPages
        )
        if let fastHit = QCFPreparedLayoutCache.shared.get(key) {
            snapshot = fastHit
            loadFailed = false
            isLoading = false
            return
        }

        isLoading = true
        loadFailed = false
        do {
            let built = try await QCFPreparedLayoutBuilder.prepareOffMain(
                pageNumber: model.pageNumber,
                variant: model.primaryVariant,
                needsMonoOverride: model.needsMonoOverrideFont,
                viewportSize: size,
                padTop: model.pagePaddingTop,
                padBottom: model.pagePaddingBottom,
                padH: model.pagePaddingHorizontal,
                marginLeft: model.contentMarginLeft,
                centerOpeningPages: model.centerOpeningPages,
                dataSource: dataSource,
                downloadExecutor: downloadExecutor
            )
            guard !Task.isCancelled else { return }
            snapshot = built
            loadFailed = false
            isLoading = false
        } catch {
            guard !Task.isCancelled else { return }
            snapshot = nil
            // The errors are English developer text: they are logged, not shown.
            Self.logger.error("QCF page \(model.pageNumber) did not load: \(error.localizedDescription)")
            loadFailed = true
            isLoading = false
        }
    }
}

// MARK: - 120 Hz CoreGraphics QCF Canvas (`ZERO` UniFFI / `ZERO` Measurement in `draw(_:)`)

#if os(iOS)
private struct QCFCanvasRepresentable: UIViewRepresentable {
    let snapshot: QCFPreparedPageSnapshot
    let model: QCFPageRenderModel
    let onToggleImmersive: () -> Void
    let onTapRecitationMark: (RecitationMistakeSelection) -> Void
    let onDragSelectStart: (UInt32, VerseKey) -> Bool
    let onDragSelectUpdate: (UInt32, VerseKey) -> Void
    let onDragSelectEnd: () -> Void
    let onDragSelectCancel: () -> Void

    func makeUIView(context: Context) -> QCFCanvasUIView {
        let view = QCFCanvasUIView()
        view.backgroundColor = .clear
        view.contentMode = .redraw
        view.isOpaque = model.drawsBackground
        view.onToggleImmersive = onToggleImmersive
        view.onTapRecitationMark = onTapRecitationMark
        view.onDragSelectStart = onDragSelectStart
        view.onDragSelectUpdate = onDragSelectUpdate
        view.onDragSelectEnd = onDragSelectEnd
        view.onDragSelectCancel = onDragSelectCancel
        view.apply(snapshot: snapshot, model: model)
        return view
    }

    func updateUIView(_ uiView: QCFCanvasUIView, context: Context) {
        uiView.onToggleImmersive = onToggleImmersive
        uiView.onTapRecitationMark = onTapRecitationMark
        uiView.onDragSelectStart = onDragSelectStart
        uiView.onDragSelectUpdate = onDragSelectUpdate
        uiView.onDragSelectEnd = onDragSelectEnd
        uiView.onDragSelectCancel = onDragSelectCancel
        if uiView.isOpaque != model.drawsBackground {
            uiView.isOpaque = model.drawsBackground
        }
        uiView.apply(snapshot: snapshot, model: model)
    }
}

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
        sortedWords: [QCFPreparedWord],
        bandY: CGFloat,
        bandH: CGFloat,
        radius: CGFloat,
        resolve: (QCFPreparedWord) -> (key: String, color: CGColor)?
    ) {
        var activeKey: String? = nil
        var activeColor: CGColor? = nil
        var runMinX: CGFloat = 0
        var runMaxX: CGFloat = 0

        func flushRun() {
            guard let color = activeColor, runMaxX > runMinX else { return }
            fillRoundedRect(
                ctx: ctx,
                rect: CGRect(x: runMinX, y: bandY, width: max(4, runMaxX - runMinX), height: bandH),
                radius: radius,
                color: color
            )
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

    private func drawLineHighlights(
        ctx: CGContext,
        line: QCFPreparedLine,
        model: QCFPageRenderModel,
        addedMarkWordKeys: Set<String>
    ) {
        let pillY = line.yTop
        let pillH = line.height
        let radius: CGFloat = 4
        let sortedWords = line.words.sorted { $0.x < $1.x }

        // Layer 0: Theme zebra stripe
        if !model.themeZebraVerses.isEmpty {
            let zebra = UIColor(model.themeSpec.themeZebraFill).cgColor
            drawMergedQcfBands(ctx: ctx, sortedWords: sortedWords, bandY: pillY, bandH: pillH, radius: radius) { pw in
                model.themeZebraVerses.contains(pw.word.verseKey) ? ("zebra", zebra) : nil
            }
        }

        // Layer 0.5 & 1: Persistent highlight (`0.30`) over Bookmark Teal (`0.34`)
        let bands = model.verseBands
        if !bands.highlighted.isEmpty || !bands.bookmarked.isEmpty {
            let bm = UIColor(model.themeSpec.bookmarkHighlightFill).cgColor
            drawMergedQcfBands(ctx: ctx, sortedWords: sortedWords, bandY: pillY, bandH: pillH, radius: radius) { pw in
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
            drawMergedQcfBands(ctx: ctx, sortedWords: sortedWords, bandY: pillY, bandH: pillH, radius: radius) { pw in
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
            drawMergedQcfBands(ctx: ctx, sortedWords: sortedWords, bandY: pillY, bandH: pillH, radius: radius) { pw in
                searchFlash.holds(wordId: pw.word.id, verseKey: pw.word.verseKey) ? ("flash", flash) : nil
            }
        }

        // Layer 2b.5: Recitation whole-ayah flags (`skippedAyah` / `similarAyah`, `useRecitationLineHighlights.ts:44-55`)
        if !model.recitationFlaggedAyahs.isEmpty {
            let flagColor = Self.mistakeAyahFlagCGColor(isDark: model.themeSpec.isDark)
            drawMergedQcfBands(ctx: ctx, sortedWords: sortedWords, bandY: pillY, bandH: pillH, radius: radius) { pw in
                model.recitationFlaggedAyahs.contains(pw.word.verseKey) ? ("recFlag", flagColor) : nil
            }
        }

        // Layer 2c: Word-level karaoke / single-word search flash / monochrome recitation highlight
        // Exact `useRecitationLineHighlights.ts` & `useRecitationHiddenText.ts`:
        // ZERO grey placeholder bars for hidden words; suppress `.current` on hidden words.
        _ = addedMarkWordKeys
        for pw in sortedWords {
            let vk = pw.word.verseKey
            let pillRect = CGRect(x: pw.x, y: pillY, width: max(4, pw.width), height: pillH)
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
            drawMergedQcfBands(ctx: ctx, sortedWords: sortedWords, bandY: pillY, bandH: pillH, radius: radius) { pw in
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
        let simulatedWeightOffset = model.arabicTextWeight.strokeWidth(fontSize: size) * 0.55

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
            CTFontDrawGlyphs(currentFont, &batchGlyphs, &batchPositions, batchGlyphs.count, ctx)
            if simulatedWeightOffset > 0 {
                var shifted = batchPositions.map { CGPoint(x: $0.x + simulatedWeightOffset, y: $0.y) }
                CTFontDrawGlyphs(currentFont, &batchGlyphs, &shifted, batchGlyphs.count, ctx)
            }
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
        let bandBottom = line.yTop + line.height

        for pw in line.words where !pw.word.isAyahEnd {
            if marksByWordKey[pw.wordKey] != nil {
                let y = bandBottom - dotWidth * 0.5
                let startX = pw.x + dotWidth
                let endX = pw.x + pw.width - dotWidth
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
        let centerY = yTop + lineHeight * 0.5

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
