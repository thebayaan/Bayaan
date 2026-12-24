import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

let mushafBasmallahText = "بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ"

/// Print-grade Mushaf page renderer routing all 4 canonical `origin/develop` 604p renderers:
/// - **`qcf_v2` (Hafs):** Off-main-thread 120 Hz `QCFPageView` (`COLR`/`CPAL`, batched `CTFontDrawGlyphs`,
///   24-typeface LRU, M1 `BayaanDownloadExecutor`, exact offline/retry placeholder — zero silent DK fallback).
/// - **`dk_v1` / `dk_v2` / `dk_indopak` (Hafs-only) / non-Hafs `qcf_v2` fallback:** 120 Hz CoreGraphics
///   `DKMushafPageView` driven by Rust `bayaan-mushaf` HarfBuzz (`rustybuzz`) positioned glyphs.
///
/// Enforces exact `origin/develop` gestures:
/// - **Single Tap:** Checks `markAtChar()` (`recitation-mistake` sheet) ELSE calls `toggleImmersive()`.
///   Single tap NEVER selects a verse or opens a quick bar!
/// - **Long-Press (400ms) + Forward Drag:** Selects rewayah verse unit(s) via Rust -> Actions Hub on release.
public struct MushafPageCanvasView: View {
    public let pageLayout: PageLayout
    public let shapedPage: ShapedPageModel?
    public let decorations: PageDecorationsModel?
    public let rustTajweedSpans: [LineTajweedSpansModel]
    public let rewayahDiffs: PageRewayahDiffsModel?
    public let allahNameSpans: [LineAllahNameSpansModel]
    public let allahNameWordKeys: Set<String>
    public let themeZebraVerses: Set<VerseKey>
    public let basmalaText: String?
    public let surahs: [SurahMeta]
    public let renderer: MushafRenderer
    public let rewayah: RewayahId
    public let scriptOption: MushafScriptOption
    public let themeSpec: MushafReadingThemeSpec
    public let activePlayingVerse: VerseKey?
    public let activeWordPosition: UInt16?
    public let selectedVerse: VerseKey?
    public let selectedVerseKeys: Set<VerseKey>
    public let searchHighlightedVerse: VerseKey?
    public let searchHighlightedWordPosition: UInt16?
    public let searchHighlightedWords: Set<UInt16>
    public let searchHighlightedWordIds: ClosedRange<UInt32>?
    public let highlightsByVerse: [VerseKey: VerseHighlight]
    public let bookmarkedVerses: Set<VerseKey>
    public let verseBands: MushafVerseBands
    /// The surah whose opening basmala is being recited.
    public let playingBasmalaSurah: UInt16?
    public let tajweedEnabled: Bool
    public let showRewayahDiffs: Bool
    public let allahNameHighlightEnabled: Bool
    public let allahNamePalette: AllahNameHighlightPalette
    public let arabicTextWeight: MushafTextWeight
    public let enablePinchZoom: Bool
    public let showInnerPageBorder: Bool
    public let pagePaddingTop: CGFloat
    public let pagePaddingBottom: CGFloat
    public let pagePaddingHorizontal: CGFloat
    public let contentLeft: CGFloat?
    public let drawsBackground: Bool
    public let recitationWordStatuses: [String: HifzWordStatus]
    public let recitationMarks: [RecitationMistakeSelection]
    public let recitationFlaggedAyahs: Set<VerseKey>
    public let recitationHideText: Bool
    public let recitationRevealedWords: Set<String>
    public let recitationRevealedThrough: HifzRevealedThrough?
    public let dataSource: (any MushafStudyDataSource)?
    public let downloadExecutor: BayaanDownloadExecutor?
    public let engine: (any BayaanEngineProtocol)?
    public let onTapWord: (VerseKey, UInt16) -> Void
    public let onTapNormalized: (Float, Float) -> Void
    public let onLongPressNormalized: (Float, Float) -> Void
    public let onToggleChrome: (() -> Void)?
    public let onTapRecitationMark: ((RecitationMistakeSelection) -> Void)?
    public let onDragSelectStart: ((UInt32, VerseKey) -> Bool)?
    public let onDragSelectUpdate: ((UInt32, VerseKey) -> Void)?
    public let onDragSelectEnd: (() -> Void)?
    public let onDragSelectCancel: (() -> Void)?
    public let onViewportMeasured: ((Float, Float) -> Void)?
    public let isActivePage: Bool
    public let onZoomedChanged: ((Bool) -> Void)?

    @Environment(\.bayaanLanguage) private var bayaanLanguage
    @Environment(\.colorScheme) private var colorScheme

    public init(
        pageLayout: PageLayout,
        shapedPage: ShapedPageModel? = nil,
        decorations: PageDecorationsModel? = nil,
        rustTajweedSpans: [LineTajweedSpansModel] = [],
        rewayahDiffs: PageRewayahDiffsModel? = nil,
        allahNameSpans: [LineAllahNameSpansModel] = [],
        allahNameWordKeys: Set<String> = [],
        themeZebraVerses: Set<VerseKey> = [],
        basmalaText: String? = nil,
        surahs: [SurahMeta] = [],
        renderer: MushafRenderer? = nil,
        rewayah: RewayahId? = nil,
        scriptOption: MushafScriptOption = .madani1405,
        themeSpec: MushafReadingThemeSpec = .spec(for: .cream),
        activePlayingVerse: VerseKey? = nil,
        activeWordPosition: UInt16? = nil,
        selectedVerse: VerseKey? = nil,
        selectedVerseKeys: Set<VerseKey> = [],
        searchHighlightedVerse: VerseKey? = nil,
        searchHighlightedWordPosition: UInt16? = nil,
        searchHighlightedWords: Set<UInt16> = [],
        searchHighlightedWordIds: ClosedRange<UInt32>? = nil,
        highlightsByVerse: [VerseKey: VerseHighlight] = [:],
        bookmarkedVerses: Set<VerseKey> = [],
        verseBands: MushafVerseBands? = nil,
        playingBasmalaSurah: UInt16? = nil,
        tajweedEnabled: Bool = false,
        showRewayahDiffs: Bool = true,
        allahNameHighlightEnabled: Bool = false,
        allahNamePalette: AllahNameHighlightPalette = .gold,
        arabicTextWeight: MushafTextWeight = .normal,
        enablePinchZoom: Bool = true,
        showInnerPageBorder: Bool = false,
        pagePaddingTop: CGFloat = 130,
        pagePaddingBottom: CGFloat = 100,
        pagePaddingHorizontal: CGFloat = 8,
        contentLeft: CGFloat? = nil,
        drawsBackground: Bool = true,
        recitationWordStatuses: [String: HifzWordStatus] = [:],
        recitationMarks: [RecitationMistakeSelection] = [],
        recitationFlaggedAyahs: Set<VerseKey> = [],
        recitationHideText: Bool = false,
        recitationRevealedWords: Set<String> = [],
        recitationRevealedThrough: HifzRevealedThrough? = nil,
        dataSource: (any MushafStudyDataSource)? = nil,
        downloadExecutor: BayaanDownloadExecutor? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        onTapWord: @escaping (VerseKey, UInt16) -> Void = { _, _ in },
        onTapNormalized: @escaping (Float, Float) -> Void = { _, _ in },
        onLongPressNormalized: @escaping (Float, Float) -> Void = { _, _ in },
        onToggleChrome: (() -> Void)? = nil,
        onTapRecitationMark: ((RecitationMistakeSelection) -> Void)? = nil,
        onDragSelectStart: ((UInt32, VerseKey) -> Bool)? = nil,
        onDragSelectUpdate: ((UInt32, VerseKey) -> Void)? = nil,
        onDragSelectEnd: (() -> Void)? = nil,
        onDragSelectCancel: (() -> Void)? = nil,
        onViewportMeasured: ((Float, Float) -> Void)? = nil,
        isActivePage: Bool = true,
        onZoomedChanged: ((Bool) -> Void)? = nil
    ) {
        self.pageLayout = pageLayout
        self.shapedPage = shapedPage
        self.decorations = decorations
        self.rustTajweedSpans = rustTajweedSpans
        self.rewayahDiffs = rewayahDiffs
        self.allahNameSpans = allahNameSpans
        self.allahNameWordKeys = allahNameWordKeys
        self.themeZebraVerses = themeZebraVerses
        self.basmalaText = basmalaText
        self.surahs = surahs
        self.renderer = renderer ?? scriptOption.renderer
        self.rewayah = rewayah ?? pageLayout.rewayah
        self.scriptOption = scriptOption
        self.themeSpec = themeSpec
        self.activePlayingVerse = activePlayingVerse
        self.activeWordPosition = activeWordPosition
        self.selectedVerse = selectedVerse
        self.selectedVerseKeys = selectedVerseKeys
        self.searchHighlightedVerse = searchHighlightedVerse
        self.searchHighlightedWordPosition = searchHighlightedWordPosition
        self.searchHighlightedWords = searchHighlightedWords
        self.searchHighlightedWordIds = searchHighlightedWordIds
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
        self.tajweedEnabled = tajweedEnabled
        self.showRewayahDiffs = showRewayahDiffs
        self.allahNameHighlightEnabled = allahNameHighlightEnabled
        self.allahNamePalette = allahNamePalette
        self.arabicTextWeight = arabicTextWeight
        self.enablePinchZoom = enablePinchZoom
        self.showInnerPageBorder = showInnerPageBorder
        self.pagePaddingTop = pagePaddingTop
        self.pagePaddingBottom = pagePaddingBottom
        self.pagePaddingHorizontal = pagePaddingHorizontal
        self.contentLeft = contentLeft
        self.drawsBackground = drawsBackground
        self.recitationWordStatuses = recitationWordStatuses
        self.recitationMarks = recitationMarks
        self.recitationFlaggedAyahs = recitationFlaggedAyahs
        self.recitationHideText = recitationHideText
        self.recitationRevealedWords = recitationRevealedWords
        self.recitationRevealedThrough = recitationRevealedThrough
        self.dataSource = dataSource
        self.downloadExecutor = downloadExecutor
        self.engine = engine
        self.onTapWord = onTapWord
        self.onTapNormalized = onTapNormalized
        self.onLongPressNormalized = onLongPressNormalized
        self.onToggleChrome = onToggleChrome
        self.onTapRecitationMark = onTapRecitationMark
        self.onDragSelectStart = onDragSelectStart
        self.onDragSelectUpdate = onDragSelectUpdate
        self.onDragSelectEnd = onDragSelectEnd
        self.onDragSelectCancel = onDragSelectCancel
        self.onViewportMeasured = onViewportMeasured
        self.isActivePage = isActivePage
        self.onZoomedChanged = onZoomedChanged
    }

    private var resolvedEngine: (any BayaanEngineProtocol)? {
        engine ?? downloadExecutor?.engine
    }

    private var effectiveLanguage: LanguageCode {
        bayaanLanguage == .en ? (resolvedEngine?.currentLanguage() ?? bayaanLanguage) : bayaanLanguage
    }

    private var drawsQcf: Bool {
        renderer.usesQcfGlyphs(for: rewayah)
    }

    var effectiveTajweedEnabled: Bool {
        tajweedEnabled && rewayah == .hafs
    }

    /// Defense-in-depth Hafs gate: non-Hafs rewayat NEVER blank out Mushaf text.
    var effectiveRecitationHideText: Bool {
        recitationHideText && rewayah == .hafs
    }

    /// Shared word-visibility predicate used by QCF, Digital Khatt, and SwiftUI fallback canvases.
    ///
    /// - Ayah-end medallions remain visible (`useRecitationHiddenText.ts`).
    /// - Words at or before `revealedThrough` remain visible across ALL mounted pages (current,
    ///   adjacent `[p-1, p, p+1]`, and dual spreads).
    /// - Explicitly revealed/peeked/mistake/skipped words remain visible, while unrecited
    ///   `.pending` / `.current` words stay hidden (mirrors Rust `session.rs:284-296`).
    public nonisolated static func isWordHiddenDuringRecitation(
        hideText: Bool,
        isAyahEnd: Bool,
        surah: UInt16,
        ayah: UInt16,
        position1Based: UInt16,
        revealedWords: Set<String>,
        revealedThrough: HifzRevealedThrough?,
        wordStatus: HifzWordStatus?
    ) -> Bool {
        guard hideText, !isAyahEnd else { return false }
        if let through = revealedThrough,
           through.reveals(surah: surah, ayah: ayah, position1Based: position1Based) {
            return false
        }
        let key = "\(surah):\(ayah):\(position1Based)"
        if revealedWords.contains(key) {
            return false
        }
        if let status = wordStatus,
           status == .revealed || status == .mistake || status == .skipped {
            return false
        }
        return true
    }

    var pageHasBookmark: Bool {
        guard !verseBands.bookmarked.isEmpty else { return false }
        return pageLayout.lines.contains { line in
            line.words.contains { verseBands.bookmarked.contains(wordId: $0.id, verseKey: $0.verseKey) }
        }
    }

    var isHizbStartPage: Bool {
        if let dec = decorations {
            return dec.isHizbBoundary
        }
        return MushafMetadata.rubQuarterForPage(pageLayout.pageNumber, script: pageLayout.script) == 0
    }

    var isShortCenteredPage: Bool {
        pageLayout.pageNumber <= 2
    }

    /// Rust-resolved `(surah:ayah:position)` keys containing Allah/Rabb forms for QCF 1440 mono-overlay rendering.
    private var allahHighlightedWordKeys: Set<String> {
        guard allahNameHighlightEnabled else { return [] }
        return allahNameWordKeys
    }

    public var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let outerInset: CGFloat = 8
            let innerInset: CGFloat = 16
            let verticalInset: CGFloat = 14
            let contentWidth = max(1, size.width - innerInset * 2)
            let contentHeight = max(1, size.height - verticalInset * 2)
            let lines = pageLayout.lines
            let nominalSlots = isShortCenteredPage ? max(8, lines.count) : max(15, lines.count)
            let lineHeight = contentHeight / CGFloat(max(1, nominalSlots))
            let baseFontSize = min(max(13, lineHeight * 0.48), 34)

            // Exact `origin/develop` `SkiaPage.tsx:187-189,312` Digital Khatt geometry.
            let dkMetrics = DigitalKhattPageMetrics(pageWidth: size.width, paddingHorizontal: pagePaddingHorizontal)
            let dkWidthPx = Float(dkMetrics.lineWidth)
            let dkFontSizePx = Float(dkMetrics.fontSize)
            let resolvedMarginLeftDelta: CGFloat = (contentLeft ?? pagePaddingHorizontal) - pagePaddingHorizontal

            let pageContent = ZStack {
                if drawsBackground {
                    themeSpec.pageSurface(isBookLayout: !showInnerPageBorder)
                }

                #if os(iOS)
                if drawsQcf {
                    // QCF 1440 (`qcf_v2` on Hafs): strictly off-main-thread QCF V4 canvas with offline/retry UX.
                    QCFPageView(
                        model: QCFPageRenderModel(
                            pageNumber: pageLayout.pageNumber,
                            themeSpec: themeSpec,
                            tajweedEnabled: effectiveTajweedEnabled,
                            activePlayingVerse: activePlayingVerse,
                            activeWordPosition: activeWordPosition,
                            selectedVerse: selectedVerse,
                            selectedVerseKeys: selectedVerseKeys,
                            searchHighlightedVerse: searchHighlightedVerse,
                            searchHighlightedWordPosition: searchHighlightedWordPosition,
                            searchHighlightedWords: searchHighlightedWords,
                            highlightsByVerse: highlightsByVerse,
                            bookmarkedVerses: bookmarkedVerses,
                            verseBands: verseBands,
                            playingBasmalaSurah: playingBasmalaSurah,
                            themeZebraVerses: themeZebraVerses,
                            allahNameHighlightEnabled: allahNameHighlightEnabled,
                            allahNameColor: allahNamePalette.color(isDark: themeSpec.isDark),
                            allahHighlightedWordKeys: allahHighlightedWordKeys,
                            arabicTextWeight: arabicTextWeight,
                            pagePaddingTop: pagePaddingTop,
                            pagePaddingBottom: pagePaddingBottom,
                            pagePaddingHorizontal: pagePaddingHorizontal,
                            contentMarginLeft: resolvedMarginLeftDelta,
                            centerOpeningPages: true,
                            basmalaText: basmalaText ?? mushafBasmallahText,
                            drawsBackground: drawsBackground,
                            recitationWordStatuses: recitationWordStatuses,
                            recitationMarks: recitationMarks,
                            recitationFlaggedAyahs: recitationFlaggedAyahs,
                            recitationHideText: effectiveRecitationHideText,
                            recitationRevealedWords: recitationRevealedWords,
                            recitationRevealedThrough: recitationRevealedThrough
                        ),
                        dataSource: dataSource,
                        downloadExecutor: downloadExecutor,
                        onToggleImmersive: {
                            onToggleChrome?()
                        },
                        onTapRecitationMark: { mark in
                            onTapRecitationMark?(mark)
                        },
                        onDragSelectStart: { wordId, vk in
                            onDragSelectStart?(wordId, vk) ?? false
                        },
                        onDragSelectUpdate: { wordId, vk in
                            onDragSelectUpdate?(wordId, vk)
                        },
                        onDragSelectEnd: {
                            onDragSelectEnd?()
                        },
                        onDragSelectCancel: {
                            onDragSelectCancel?()
                        },
                        engine: resolvedEngine
                    )
                    .frame(width: size.width, height: size.height)
                } else if let shapedPage, shapedPage.hasGlyphs {
                    DKMushafPageView(
                        model: DKMushafRenderModel(
                            shapedPage: shapedPage,
                            renderer: renderer,
                            rewayah: rewayah,
                            themeSpec: themeSpec,
                            tajweedEnabled: effectiveTajweedEnabled,
                            showRewayahDiffs: showRewayahDiffs,
                            rewayahDiffs: rewayahDiffs,
                            allahNameSpans: allahNameHighlightEnabled ? allahNameSpans : [],
                            activePlayingVerse: activePlayingVerse,
                            activeWordPosition: activeWordPosition,
                            selectedVerse: selectedVerse,
                            selectedVerseKeys: selectedVerseKeys,
                            searchHighlightedVerse: searchHighlightedVerse,
                            searchHighlightedWordPosition: searchHighlightedWordPosition,
                            searchHighlightedWords: searchHighlightedWords,
                            searchHighlightedWordIds: searchHighlightedWordIds,
                            highlightsByVerse: highlightsByVerse,
                            bookmarkedVerses: bookmarkedVerses,
                            verseBands: verseBands,
                            playingBasmalaSurah: playingBasmalaSurah,
                            themeZebraVerses: themeZebraVerses,
                            arabicTextWeight: arabicTextWeight,
                            pagePaddingTop: pagePaddingTop,
                            pagePaddingBottom: pagePaddingBottom,
                            pagePaddingHorizontal: pagePaddingHorizontal,
                            contentMarginLeft: resolvedMarginLeftDelta,
                            isBookLayout: !showInnerPageBorder,
                            headerSurahName: "",
                            headerJuzLabel: "",
                            drawsBackground: drawsBackground,
                            recitationWordStatuses: recitationWordStatuses,
                            recitationMarks: recitationMarks,
                            recitationFlaggedAyahs: recitationFlaggedAyahs,
                            recitationHideText: effectiveRecitationHideText,
                            recitationRevealedWords: recitationRevealedWords,
                            recitationRevealedThrough: recitationRevealedThrough
                        ),
                        onToggleImmersive: {
                            onToggleChrome?()
                        },
                        onTapRecitationMark: { mark in
                            onTapRecitationMark?(mark)
                        },
                        onDragSelectStart: { wordId, vk in
                            onDragSelectStart?(wordId, vk) ?? false
                        },
                        onDragSelectUpdate: { wordId, vk in
                            onDragSelectUpdate?(wordId, vk)
                        },
                        onDragSelectEnd: {
                            onDragSelectEnd?()
                        },
                        onDragSelectCancel: {
                            onDragSelectCancel?()
                        }
                    )
                    .frame(width: size.width, height: size.height)
                } else if shapedPage == nil, dataSource != nil {
                    // Still being shaped: an empty page, as in `SkiaPage.tsx`. The SwiftUI lines below have
                    // another geometry and are only for a page whose glyphs cannot be shaped.
                    Color.clear
                        .frame(width: size.width, height: size.height)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            onToggleChrome?()
                        }
                } else {
                    let mushafFont = MushafFontLoader.shared.font(
                        for: scriptOption,
                        rewayah: rewayah,
                        pageNumber: pageLayout.pageNumber,
                        size: baseFontSize,
                        weight: arabicTextWeight.swiftUIWeight
                    )
                    fallbackSwiftUILines(
                        size: size,
                        outerInset: outerInset,
                        innerInset: innerInset,
                        verticalInset: verticalInset,
                        contentWidth: contentWidth,
                        lineHeight: lineHeight,
                        baseFontSize: baseFontSize,
                        mushafFont: mushafFont,
                        lines: lines
                    )
                }
                #else
                let mushafFont = MushafFontLoader.shared.font(
                    for: scriptOption,
                    rewayah: rewayah,
                    pageNumber: pageLayout.pageNumber,
                    size: baseFontSize,
                    weight: arabicTextWeight.swiftUIWeight
                )
                fallbackSwiftUILines(
                    size: size,
                    outerInset: outerInset,
                    innerInset: innerInset,
                    verticalInset: verticalInset,
                    contentWidth: contentWidth,
                    lineHeight: lineHeight,
                    baseFontSize: baseFontSize,
                    mushafFont: mushafFont,
                    lines: lines
                )
                #endif
            }
            .frame(width: size.width, height: size.height)

            Group {
                #if os(iOS)
                if enablePinchZoom {
                    MushafZoomScrollContainer(
                        pageNumber: pageLayout.pageNumber,
                        isActivePage: isActivePage,
                        viewportSize: size,
                        isZoomEnabled: enablePinchZoom,
                        onZoomedChanged: onZoomedChanged
                    ) {
                        pageContent
                            .environment(\.bayaanLanguage, effectiveLanguage)
                            .environment(\.colorScheme, colorScheme)
                            .environment(\.layoutDirection, .leftToRight)
                    }
                    .environment(\.bayaanLanguage, effectiveLanguage)
                    .frame(width: size.width, height: size.height)
                } else {
                    pageContent
                        .environment(\.bayaanLanguage, effectiveLanguage)
                }
                #else
                pageContent
                    .environment(\.bayaanLanguage, effectiveLanguage)
                #endif
            }
            .onAppear {
                if !drawsQcf {
                    onViewportMeasured?(dkWidthPx, dkFontSizePx)
                }
            }
            .onChange(of: size.width) { _, _ in
                if !drawsQcf {
                    onViewportMeasured?(dkWidthPx, dkFontSizePx)
                }
            }
            .onChange(of: drawsQcf) { _, qcf in
                if !qcf {
                    onViewportMeasured?(dkWidthPx, dkFontSizePx)
                }
            }
        }
    }

}
