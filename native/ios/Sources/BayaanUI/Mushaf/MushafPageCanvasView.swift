import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

private let mushafBasmallahText = "بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ"
private let mushafMinZoom: CGFloat = 1.0
private let mushafMaxZoom: CGFloat = 2.5
private let mushafDoubleTapZoom: CGFloat = 1.75
private let mushafZoomActiveThreshold: CGFloat = 1.02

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

    private var effectiveTajweedEnabled: Bool {
        tajweedEnabled && rewayah == .hafs
    }

    /// Defense-in-depth Hafs gate: non-Hafs rewayat NEVER blank out Mushaf text.
    private var effectiveRecitationHideText: Bool {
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

    private var pageHasBookmark: Bool {
        guard !verseBands.bookmarked.isEmpty else { return false }
        return pageLayout.lines.contains { line in
            line.words.contains { verseBands.bookmarked.contains(wordId: $0.id, verseKey: $0.verseKey) }
        }
    }

    private var isHizbStartPage: Bool {
        if let dec = decorations {
            return dec.isHizbBoundary
        }
        return MushafMetadata.rubQuarterForPage(pageLayout.pageNumber, script: pageLayout.script) == 0
    }

    private var isShortCenteredPage: Bool {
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

    @ViewBuilder
    private func fallbackSwiftUILines(
        size: CGSize,
        outerInset: CGFloat,
        innerInset: CGFloat,
        verticalInset: CGFloat,
        contentWidth: CGFloat,
        lineHeight: CGFloat,
        baseFontSize: CGFloat,
        mushafFont: Font,
        lines: [MushafLine]
    ) -> some View {
        ZStack {
            if showInnerPageBorder {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(themeSpec.border.opacity(0.65), lineWidth: 1.25)
                    .padding(outerInset)
            }

            if pageHasBookmark {
                BookmarkRibbonShape()
                    .fill(themeSpec.bookmarkRibbon.opacity(0.88))
                    .frame(width: 14, height: 24)
                    .position(x: size.width - 21, y: 12)
            }

            if isHizbStartPage && pageLayout.pageNumber > 2 {
                RubMarginStarView(color: themeSpec.ayahOrnament.opacity(0.75))
                    .frame(width: 12, height: 12)
                    .position(
                        x: pageLayout.pageNumber % 2 == 1 ? size.width - 10 : 10,
                        y: verticalInset + 14
                    )
            }

            VStack(spacing: 0) {
                if isShortCenteredPage { Spacer(minLength: 0) }
                ForEach(lines) { line in
                    lineView(
                        line: line,
                        lineHeight: lineHeight,
                        contentWidth: contentWidth,
                        baseFontSize: baseFontSize,
                        mushafFont: mushafFont
                    )
                    .frame(width: contentWidth, height: lineHeight)
                }
                if isShortCenteredPage { Spacer(minLength: 0) }
            }
            .padding(.horizontal, innerInset)
            .padding(.vertical, verticalInset)
        }
        .onTapGesture {
            onToggleChrome?()
        }
    }

    @ViewBuilder
    private func lineView(
        line: MushafLine,
        lineHeight: CGFloat,
        contentWidth: CGFloat,
        baseFontSize: CGFloat,
        mushafFont: Font
    ) -> some View {
        switch line.lineType {
        case .surahName:
            OrnamentalSurahBannerView(
                surahNumber: line.surahNumber,
                surahs: surahs,
                bannerDescriptor: decorations?.surahBanners.first { $0.lineNumber == line.lineNumber },
                lineHeight: lineHeight,
                contentWidth: contentWidth,
                baseFontSize: baseFontSize,
                mushafFont: mushafFont,
                themeSpec: themeSpec
            )

        case .basmallah:
            let resolvedBasmala = decorations?.basmalaMarkers.first(where: { $0.lineNumber == line.lineNumber })?.text
                ?? basmalaText
                ?? mushafBasmallahText
            BasmallahLineView(
                text: resolvedBasmala,
                font: mushafFont,
                lineHeight: lineHeight,
                themeSpec: themeSpec,
                isRecited: playingBasmalaSurah != nil && line.surahNumber == playingBasmalaSurah
            )

        case .ayah:
            ayahLineView(
                line: line,
                lineHeight: lineHeight,
                baseFontSize: baseFontSize,
                mushafFont: mushafFont
            )
        }
    }

    private func ayahLineView(
        line: MushafLine,
        lineHeight: CGFloat,
        baseFontSize: CGFloat,
        mushafFont: Font
    ) -> some View {
        let words = line.words
        let medallionSize = min(max(18, lineHeight * 0.62), 28)

        return HStack(spacing: line.isCentered ? 4 : 0) {
            if line.isCentered { Spacer(minLength: 0) }
            ForEach(words) { word in
                wordCell(
                    word: word,
                    lineHeight: lineHeight,
                    baseFontSize: baseFontSize,
                    medallionSize: medallionSize,
                    mushafFont: mushafFont
                )
                if !line.isCentered && word.id != words.last?.id {
                    Spacer(minLength: 2)
                }
            }
            if line.isCentered { Spacer(minLength: 0) }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var searchFlash: MushafSearchFlash {
        MushafSearchFlash(
            verse: searchHighlightedVerse,
            wordPosition: searchHighlightedWordPosition,
            words: searchHighlightedWords,
            wordIds: searchHighlightedWordIds
        )
    }

    @ViewBuilder
    private func wordCell(
        word: MushafWord,
        lineHeight: CGFloat,
        baseFontSize: CGFloat,
        medallionSize: CGFloat,
        mushafFont: Font
    ) -> some View {
        let isPlaying = verseBands.playing.contains(wordId: word.id, verseKey: word.verseKey)
        let isKaraoke = word.verseKey == activePlayingVerse && activeWordPosition == word.position && !word.isAyahEnd
        let isSelected = verseBands.selected.contains(wordId: word.id, verseKey: word.verseKey)
        let flash = searchFlash
        let isSearchFlash = flash.holds(wordId: word.id, verseKey: word.verseKey)
        let isSearchMatch = flash.matches(verseKey: word.verseKey, position: word.position, isAyahEnd: word.isAyahEnd)
        let highlightColor = verseBands.highlightColor(wordId: word.id, verseKey: word.verseKey)
        let isBookmarked = verseBands.bookmarked.contains(wordId: word.id, verseKey: word.verseKey)
        let isThemeZebra = themeZebraVerses.contains(word.verseKey)
        let isRewayahDiff = showRewayahDiffs && rewayah != .hafs
            && (rewayahDiffs?.wordDiffs.contains(where: { $0.wordId == word.id }) ?? false)
        let isFlaggedAyah = recitationFlaggedAyahs.contains(word.verseKey)
        let mistakeColor = themeSpec.isDark
            ? Color(.sRGB, red: 1.0, green: 0x6B / 255.0, blue: 0x6B / 255.0, opacity: 1.0)
            : Color(.sRGB, red: 0xD3 / 255.0, green: 0x2F / 255.0, blue: 0x2F / 255.0, opacity: 1.0)
        let flaggedAyahColor = mistakeColor.opacity(themeSpec.isDark ? 0.22 : 0.14)

        let recKey = "\(word.verseKey.surah):\(word.verseKey.ayah):\(word.position)"
        let recStatus = recitationWordStatuses[recKey] ?? .pending
        let wordMark = !word.isAyahEnd ? recitationMarks.first(where: {
            $0.kind != .added && $0.verseKey == word.verseKey && $0.wordPosition == word.position
        }) : nil
        let hasAddedMark = !word.isAyahEnd && recitationMarks.contains(where: {
            $0.kind == .added && $0.verseKey == word.verseKey && $0.wordPosition == word.position
        })
        // Never leak the unrecited `.current` word when `effectiveRecitationHideText == true`,
        // while keeping every word at or behind `recitationRevealedThrough` visible across pages.
        let isHidden = Self.isWordHiddenDuringRecitation(
            hideText: effectiveRecitationHideText,
            isAyahEnd: word.isAyahEnd,
            surah: word.verseKey.surah,
            ayah: word.verseKey.ayah,
            position1Based: word.position,
            revealedWords: recitationRevealedWords,
            revealedThrough: recitationRevealedThrough,
            wordStatus: recStatus
        )

        let bgColor: Color = {
            if isSelected {
                return themeSpec.selectedVerseFill
            } else if !word.isAyahEnd && recStatus == .current && !isHidden {
                return themeSpec.text.opacity(themeSpec.isDark ? 0.22 : 0.25)
            } else if !word.isAyahEnd && recStatus == .revealed {
                return themeSpec.text.opacity(themeSpec.isDark ? 0.05 : 0.06)
            } else if isKaraoke {
                return themeSpec.activeWordFill
            } else if isFlaggedAyah {
                return flaggedAyahColor
            } else if isPlaying {
                return themeSpec.activeVerseFill
            } else if isSearchFlash || isSearchMatch {
                return isSearchMatch ? themeSpec.searchMatchFill : themeSpec.selectedVerseFill
            } else if let highlightColor {
                return BayaanHighlightPalette.resolveCanvasColor(hexOrKey: highlightColor, isDark: themeSpec.isDark)
            } else if isBookmarked {
                return themeSpec.bookmarkHighlightFill
            } else if isThemeZebra {
                return themeSpec.themeZebraFill
            } else if isRewayahDiff {
                return themeSpec.rewayahDiffFill
            } else {
                return .clear
            }
        }()

        Group {
            if word.isAyahEnd {
                AyahMedallionView(
                    ayahNumber: Int(word.verseKey.ayah),
                    diameter: medallionSize,
                    isBookmarked: isBookmarked,
                    themeSpec: themeSpec
                )
            } else {
                let isMistakeActive = wordMark?.status == .mistake
                let isAllahWord = allahNameHighlightEnabled && allahNameWordKeys.contains(recKey)
                let wordColor = isMistakeActive
                    ? mistakeColor
                    : (isAllahWord ? allahNamePalette.color(isDark: themeSpec.isDark) : themeSpec.text)
                let allowTajweed = effectiveTajweedEnabled && !isAllahWord && !isMistakeActive
                let wordSpans = allowTajweed
                    ? (dataSource?.getWordTajweedSpans(
                        verseKey: word.verseKey,
                        wordPosition: word.position,
                        text: word.text,
                        darkMode: themeSpec.isDark
                    ) ?? [])
                    : []
                let attributed = TajweedSpanRenderer.attributedString(
                    text: word.text,
                    tajweedSpans: wordSpans,
                    defaultColor: wordColor,
                    isDarkMode: themeSpec.isDark,
                    tajweedEnabled: allowTajweed
                )
                Text(attributed)
                    .font(mushafFont)
                    .opacity((wordMark == nil && isHidden) ? 0 : 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, max(1, lineHeight * 0.04))
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(bgColor)
        )
        .overlay {
            if wordMark != nil || hasAddedMark {
                Canvas { context, size in
                    let dotWidth = max(1.5, baseFontSize * 0.07)
                    if wordMark != nil {
                        let y = size.height - dotWidth * 0.5
                        let startX = dotWidth
                        let endX = size.width - dotWidth
                        if endX > startX {
                            var line = Path()
                            line.move(to: CGPoint(x: startX, y: y))
                            line.addLine(to: CGPoint(x: endX, y: y))
                            context.stroke(
                                line,
                                with: .color(mistakeColor),
                                style: StrokeStyle(lineWidth: dotWidth, lineCap: .round, dash: [0.01, dotWidth * 2.2])
                            )
                        }
                    }
                    if hasAddedMark {
                        let half = baseFontSize * 0.10
                        let caretH = baseFontSize * 0.28
                        let cx = max(half, min(size.width - half, size.width - half))
                        let bottomY = size.height
                        let topY = max(0, bottomY - caretH)
                        var caret = Path()
                        caret.move(to: CGPoint(x: cx - half, y: bottomY))
                        caret.addLine(to: CGPoint(x: cx, y: topY))
                        caret.addLine(to: CGPoint(x: cx + half, y: bottomY))
                        context.stroke(
                            caret,
                            with: .color(mistakeColor),
                            style: StrokeStyle(lineWidth: dotWidth, lineCap: .round, lineJoin: .round)
                        )
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        // Exact `origin/develop` parity: single tap checks non-added mark first, then `.added`, else toggles immersive.
        .onTapGesture {
            let hit = recitationMarks.first(where: {
                $0.kind != .added && $0.verseKey == word.verseKey && $0.wordPosition == word.position
            }) ?? recitationMarks.first(where: {
                $0.kind == .added && $0.verseKey == word.verseKey && $0.wordPosition == word.position
            })
            if let mark = hit {
                onTapRecitationMark?(mark)
            } else {
                onToggleChrome?()
            }
        }
        .onLongPressGesture(minimumDuration: 0.40) {
            if let start = onDragSelectStart {
                if start(word.id, word.verseKey) {
                    onDragSelectEnd?()
                }
            } else {
                onTapWord(word.verseKey, word.position)
            }
        }
    }
}

// MARK: - Ornamental Surah Header Banner

public struct OrnamentalSurahBannerView: View {
    public let surahNumber: UInt16?
    public let surahs: [SurahMeta]
    public let bannerDescriptor: SurahBannerDescriptorModel?
    public let lineHeight: CGFloat
    public let contentWidth: CGFloat
    public let baseFontSize: CGFloat
    public let mushafFont: Font
    public let themeSpec: MushafReadingThemeSpec

    public init(
        surahNumber: UInt16?,
        surahs: [SurahMeta],
        bannerDescriptor: SurahBannerDescriptorModel? = nil,
        lineHeight: CGFloat,
        contentWidth: CGFloat,
        baseFontSize: CGFloat,
        mushafFont: Font,
        themeSpec: MushafReadingThemeSpec
    ) {
        self.surahNumber = surahNumber
        self.surahs = surahs
        self.bannerDescriptor = bannerDescriptor
        self.lineHeight = lineHeight
        self.contentWidth = contentWidth
        self.baseFontSize = baseFontSize
        self.mushafFont = mushafFont
        self.themeSpec = themeSpec
    }

    public var body: some View {
        let meta = surahNumber.flatMap { id in surahs.first { $0.id == id } }
        let title = bannerDescriptor?.nameArabicPrefixed
            ?? meta.map { "سورة \($0.nameArabic)" }
            ?? "سورة"
        let placeLabel: String? = bannerDescriptor?.revelationLabelAr
            ?? meta.map { $0.revelationPlace == .makkah ? "مكية" : "مدنية" }
        let countLabel: String? = bannerDescriptor.map { "آياتها \($0.ayahCountLocalized)" }
            ?? meta.map { "آياتها \(MushafMetadata.toEasternArabicDigits(Int($0.versesCount)))" }

        let bannerHeight = max(22, lineHeight * 0.80)
        let diamondSize = min(max(7, bannerHeight * 0.36), 12)

        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(themeSpec.surahBannerFill)
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(themeSpec.surahBannerBorder, lineWidth: 1.3)
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(themeSpec.surahBannerBorder.opacity(0.45), lineWidth: 0.75)
                .padding(2.5)

            HStack(spacing: 8) {
                FiligreeDiamondView(color: themeSpec.ayahOrnament)
                    .frame(width: diamondSize, height: diamondSize)

                if contentWidth > 220, let countLabel {
                    Text(countLabel)
                        .font(.system(size: min(max(8.5, baseFontSize * 0.40), 11.5), weight: .medium))
                        .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                }

                Spacer(minLength: 4)

                Text(title)
                    .font(mushafFont)
                    .fontWeight(.semibold)
                    .foregroundStyle(themeSpec.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Spacer(minLength: 4)

                if contentWidth > 220, let placeLabel {
                    Text(placeLabel)
                        .font(.system(size: min(max(8.5, baseFontSize * 0.40), 11.5), weight: .medium))
                        .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                }

                FiligreeDiamondView(color: themeSpec.ayahOrnament)
                    .frame(width: diamondSize, height: diamondSize)
            }
            .padding(.horizontal, 12)
        }
        .frame(height: bannerHeight)
    }
}

// MARK: - Basmallah Line

public struct BasmallahLineView: View {
    public let text: String
    public let font: Font
    public let lineHeight: CGFloat
    public let themeSpec: MushafReadingThemeSpec
    public let isRecited: Bool

    public init(
        text: String = "بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ",
        font: Font,
        lineHeight: CGFloat,
        themeSpec: MushafReadingThemeSpec,
        isRecited: Bool = false
    ) {
        self.text = text
        self.font = font
        self.lineHeight = lineHeight
        self.themeSpec = themeSpec
        self.isRecited = isRecited
    }

    public var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(themeSpec.ayahOrnament.opacity(0.45))
                .frame(width: 3.2, height: 3.2)
            Text(text)
                .font(font)
                .fontWeight(.medium)
                .foregroundStyle(themeSpec.basmalaColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Circle()
                .fill(themeSpec.ayahOrnament.opacity(0.45))
                .frame(width: 3.2, height: 3.2)
        }
        .frame(maxHeight: lineHeight)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(isRecited ? themeSpec.activeVerseFill : Color.clear)
        )
        .frame(maxWidth: .infinity, maxHeight: lineHeight)
    }
}

// MARK: - 8-Pointed Rosette Ayah Medallion

public struct AyahMedallionView: View {
    public let ayahNumber: Int
    public let diameter: CGFloat
    public let isBookmarked: Bool
    public let themeSpec: MushafReadingThemeSpec

    public init(
        ayahNumber: Int,
        diameter: CGFloat,
        isBookmarked: Bool,
        themeSpec: MushafReadingThemeSpec
    ) {
        self.ayahNumber = ayahNumber
        self.diameter = diameter
        self.isBookmarked = isBookmarked
        self.themeSpec = themeSpec
    }

    public var body: some View {
        let ornamentColor = isBookmarked ? themeSpec.bookmarkRibbon : themeSpec.ayahOrnament
        let innerSize = diameter * 0.68

        ZStack {
            Rectangle()
                .fill(ornamentColor.opacity(0.14))
                .frame(width: innerSize, height: innerSize)
                .overlay(Rectangle().stroke(ornamentColor.opacity(0.75), lineWidth: 0.9))

            Rectangle()
                .fill(ornamentColor.opacity(0.12))
                .frame(width: innerSize, height: innerSize)
                .overlay(Rectangle().stroke(ornamentColor.opacity(0.75), lineWidth: 0.9))
                .rotationEffect(.degrees(45))

            Circle()
                .fill(themeSpec.background)
                .frame(width: diameter * 0.64, height: diameter * 0.64)
                .overlay(
                    Circle().stroke(ornamentColor.opacity(0.65), lineWidth: 0.75)
                )

            Text(MushafMetadata.toEasternArabicDigits(ayahNumber))
                .font(.system(size: max(8, diameter * 0.42), weight: .bold, design: .serif))
                .foregroundStyle(ornamentColor)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
        .frame(width: diameter, height: diameter)
    }
}

// MARK: - Geometric Ornaments

private struct FiligreeDiamondView: View {
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            Path { path in
                path.move(to: CGPoint(x: w / 2, y: 0))
                path.addLine(to: CGPoint(x: w, y: h / 2))
                path.addLine(to: CGPoint(x: w / 2, y: h))
                path.addLine(to: CGPoint(x: 0, y: h / 2))
                path.closeSubpath()
            }
            .fill(color.opacity(0.22))
            .overlay(
                Path { path in
                    path.move(to: CGPoint(x: w / 2, y: 0))
                    path.addLine(to: CGPoint(x: w, y: h / 2))
                    path.addLine(to: CGPoint(x: w / 2, y: h))
                    path.addLine(to: CGPoint(x: 0, y: h / 2))
                    path.closeSubpath()
                }
                .stroke(color.opacity(0.85), lineWidth: 1)
            )
        }
    }
}

private struct RubMarginStarView: View {
    let color: Color

    var body: some View {
        ZStack {
            Rectangle()
                .stroke(color, lineWidth: 1)
            Rectangle()
                .stroke(color, lineWidth: 1)
                .rotationEffect(.degrees(45))
            Circle()
                .fill(color)
                .frame(width: 3, height: 3)
        }
    }
}

private struct BookmarkRibbonShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let notchY = rect.maxY - rect.width * 0.45
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX, y: notchY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

#if os(iOS)
// MARK: - Native UIKit Vector Pinch-Zoom Container (`1.0x` -> `2.5x`, Crisp Retina Re-Rasterization)

/// Specialized `UIScrollView` subclass backing `MushafZoomScrollContainer`.
///
/// Strictly clamps minimum zoom at `1.0` (never shrinks smaller than the default Mushaf page,
/// `bouncesZoom = false`), keeps `panGestureRecognizer` disabled at `1.0x` so horizontal page
/// swipes go straight to the enclosing Mushaf pager with zero friction, and synchronizes crisp
/// vector `contentScaleFactor` / `layer.contentsScale` onto CoreGraphics leaf canvases.
internal final class MushafZoomUIScrollView: UIScrollView {
    var appliedVectorScale: CGFloat = 0

    func resolvedBaseScale() -> CGFloat {
        let traitScale = traitCollection.displayScale
        if traitScale > 0 { return traitScale }
        if let windowScale = window?.screen.scale, windowScale > 0 {
            return windowScale
        }
        return 2.0
    }

    func targetVectorScale(for zoom: CGFloat) -> CGFloat {
        let base = resolvedBaseScale()
        let clampedZoom = min(max(zoom, mushafMinZoom), mushafMaxZoom)
        let isPad = traitCollection.userInterfaceIdiom == .pad
            || UIDevice.current.userInterfaceIdiom == .pad
        let maxSafeVectorScale: CGFloat = isPad ? 4.5 : 6.0
        return min(base * clampedZoom, maxSafeVectorScale)
    }

    func syncVectorScaleIfNeeded(for canvasView: UIView) {
        let target = targetVectorScale(for: zoomScale)
        if abs(canvasView.contentScaleFactor - target) > 0.01
            || abs(canvasView.layer.contentsScale - target) > 0.01
        {
            canvasView.contentScaleFactor = target
            canvasView.layer.contentsScale = target
            canvasView.setNeedsDisplay()
        }
    }
}

/// Native iOS `UIScrollView` vector zoom container for single-page Classic Mushaf:
/// - Zooms strictly `1.0x` -> `2.5x` around the user's exact pinch focal point (`bouncesZoom = false`,
///   hard-clamped so the page NEVER shrinks below `1.0x`).
/// - Re-rasterizes `DKMushafCanvasUIView` and `QCFCanvasUIView` at `min(baseScale * scale, isPad ? 4.5 : 6.0)`
///   after pinch zoom and double-tap zoom so Arabic calligraphy, tajweed, and QCF V4 glyphs stay razor-sharp
///   while preserving Jetsam memory headroom on 4 GB RAM iPhones and large iPads.
/// - Disables inner panning at `<= 1.02x` so horizontal page swipes pass straight to the Mushaf pager.
/// - Double-tap smoothly toggles `1.0x <-> 1.75x` centered on the tap point.
/// - Resets cleanly to `1.0x` whenever `pageNumber` changes or `isActivePage` becomes `false`.
internal struct MushafZoomHostedContent<Hosted: View>: View {
    let content: Hosted
    let language: LanguageCode
    let colorScheme: ColorScheme

    var body: some View {
        content
            .environment(\.bayaanLanguage, language)
            .environment(\.colorScheme, colorScheme)
    }
}

public struct MushafZoomScrollContainer<Content: View>: UIViewRepresentable {
    public let pageNumber: UInt16
    public let isActivePage: Bool
    public let viewportSize: CGSize
    public let isZoomEnabled: Bool
    public let onZoomedChanged: ((Bool) -> Void)?
    public let content: Content

    public init(
        pageNumber: UInt16,
        isActivePage: Bool = true,
        viewportSize: CGSize,
        isZoomEnabled: Bool = true,
        onZoomedChanged: ((Bool) -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.pageNumber = pageNumber
        self.isActivePage = isActivePage
        self.viewportSize = viewportSize
        self.isZoomEnabled = isZoomEnabled
        self.onZoomedChanged = onZoomedChanged
        self.content = content()
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(
            content: content,
            pageNumber: pageNumber,
            isActivePage: isActivePage,
            viewportSize: viewportSize,
            isZoomEnabled: isZoomEnabled,
            onZoomedChanged: onZoomedChanged
        )
    }

    public func makeUIView(context: Context) -> UIScrollView {
        let scrollView = MushafZoomUIScrollView(frame: CGRect(origin: .zero, size: viewportSize))
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = mushafMinZoom
        scrollView.maximumZoomScale = isZoomEnabled ? mushafMaxZoom : mushafMinZoom
        scrollView.zoomScale = mushafMinZoom
        scrollView.bouncesZoom = false
        scrollView.bounces = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.alwaysBounceVertical = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.insetsLayoutMarginsFromSafeArea = false
        scrollView.decelerationRate = .normal
        scrollView.backgroundColor = .clear
        scrollView.isOpaque = false
        scrollView.clipsToBounds = true
        // Keep `isScrollEnabled = true` so `pinchGestureRecognizer` stays active, while disabling
        // `panGestureRecognizer` at `1.0x` so horizontal page swipes pass straight to the outer pager.
        scrollView.isScrollEnabled = true
        scrollView.panGestureRecognizer.isEnabled = false
        scrollView.pinchGestureRecognizer?.isEnabled = isZoomEnabled

        let zoomContent = context.coordinator.zoomContentView
        context.coordinator.hostingController.rootView = MushafZoomHostedContent(
            content: content,
            language: context.environment.bayaanLanguage,
            colorScheme: context.environment.colorScheme
        )
        let safeSize = Self.sanitizedSize(viewportSize)
        zoomContent.frame = CGRect(origin: .zero, size: safeSize)
        scrollView.contentSize = safeSize
        scrollView.addSubview(zoomContent)

        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = false
        doubleTap.delegate = context.coordinator
        doubleTap.isEnabled = isZoomEnabled
        scrollView.addGestureRecognizer(doubleTap)

        context.coordinator.scrollView = scrollView
        context.coordinator.doubleTapRecognizer = doubleTap
        return scrollView
    }

    public func updateUIView(_ uiView: UIScrollView, context: Context) {
        guard let scrollView = uiView as? MushafZoomUIScrollView else { return }
        let coordinator = context.coordinator
        coordinator.onZoomedChanged = onZoomedChanged
        coordinator.isZoomEnabled = isZoomEnabled
        coordinator.hostingController.rootView = MushafZoomHostedContent(
            content: content,
            language: context.environment.bayaanLanguage,
            colorScheme: context.environment.colorScheme
        )

        let targetMaxZoom = isZoomEnabled ? mushafMaxZoom : mushafMinZoom
        if abs(scrollView.maximumZoomScale - targetMaxZoom) > 0.001 {
            scrollView.maximumZoomScale = targetMaxZoom
        }
        scrollView.pinchGestureRecognizer?.isEnabled = isZoomEnabled
        coordinator.doubleTapRecognizer?.isEnabled = isZoomEnabled

        let safeSize = Self.sanitizedSize(viewportSize)
        let sizeChanged = abs(safeSize.width - coordinator.lastViewportSize.width) > 0.5
            || abs(safeSize.height - coordinator.lastViewportSize.height) > 0.5
        let pageChanged = coordinator.lastPageNumber != pageNumber
        let deactivated = coordinator.lastIsActivePage && !isActivePage

        coordinator.lastPageNumber = pageNumber
        coordinator.lastIsActivePage = isActivePage

        if pageChanged || deactivated || !isZoomEnabled || sizeChanged {
            coordinator.resetZoomImmediately(in: scrollView, deferCallback: true)
        }

        if sizeChanged {
            coordinator.lastViewportSize = safeSize
            coordinator.zoomContentView.transform = .identity
            coordinator.zoomContentView.frame = CGRect(origin: .zero, size: safeSize)
            coordinator.hostingController.view.frame = coordinator.zoomContentView.bounds
            scrollView.contentSize = safeSize
        } else if scrollView.zoomScale > mushafZoomActiveThreshold {
            // Ensure any asynchronously mounted leaf canvas (e.g. QCF page finishing load)
            // receives the active zoomed vector scale without altering zoom transform.
            coordinator.syncCurrentVectorScaleIfZoomed(in: scrollView)
        }
    }

    public static func dismantleUIView(_ uiView: UIScrollView, coordinator: Coordinator) {
        uiView.delegate = nil
        if let doubleTap = coordinator.doubleTapRecognizer {
            doubleTap.delegate = nil
            uiView.removeGestureRecognizer(doubleTap)
        }
        coordinator.doubleTapRecognizer = nil
        coordinator.hostingController.willMove(toParent: nil)
        coordinator.hostingController.view.removeFromSuperview()
        coordinator.hostingController.removeFromParent()
        coordinator.zoomContentView.removeFromSuperview()
        coordinator.reportUnzoomedBeforeDismantle()
        coordinator.onZoomedChanged = nil
        coordinator.scrollView = nil
    }

    private static func sanitizedSize(_ size: CGSize) -> CGSize {
        CGSize(width: max(1, size.width), height: max(1, size.height))
    }

    @MainActor
    public final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        let zoomContentView: UIView
        let hostingController: UIHostingController<MushafZoomHostedContent<Content>>
        weak var scrollView: MushafZoomUIScrollView?
        weak var doubleTapRecognizer: UITapGestureRecognizer?
        var lastPageNumber: UInt16
        var lastIsActivePage: Bool
        var lastViewportSize: CGSize
        var isZoomEnabled: Bool
        var onZoomedChanged: ((Bool) -> Void)?

        private var isReportedZoomed: Bool = false
        private var isClampingZoom: Bool = false
        private var isClampingOffset: Bool = false

        init(
            content: Content,
            pageNumber: UInt16,
            isActivePage: Bool,
            viewportSize: CGSize,
            isZoomEnabled: Bool,
            onZoomedChanged: ((Bool) -> Void)?
        ) {
            let safeSize = MushafZoomScrollContainer.sanitizedSize(viewportSize)
            let container = UIView(frame: CGRect(origin: .zero, size: safeSize))
            container.backgroundColor = .clear
            container.isOpaque = false
            container.insetsLayoutMarginsFromSafeArea = false

            let host = UIHostingController(
                rootView: MushafZoomHostedContent(
                    content: content,
                    language: .en,
                    colorScheme: .light
                )
            )
            if #available(iOS 16.4, *) {
                host.safeAreaRegions = []
            }
            host.view.backgroundColor = .clear
            host.view.isOpaque = false
            host.view.insetsLayoutMarginsFromSafeArea = false
            host.view.frame = container.bounds
            host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            container.addSubview(host.view)

            self.zoomContentView = container
            self.hostingController = host
            self.lastPageNumber = pageNumber
            self.lastIsActivePage = isActivePage
            self.lastViewportSize = safeSize
            self.isZoomEnabled = isZoomEnabled
            self.onZoomedChanged = onZoomedChanged
            super.init()
        }

        // MARK: - UIScrollViewDelegate

        public func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            isZoomEnabled ? zoomContentView : nil
        }

        public func scrollViewDidZoom(_ scrollView: UIScrollView) {
            guard !isClampingZoom else { return }
            if scrollView.zoomScale < mushafMinZoom {
                isClampingZoom = true
                scrollView.zoomScale = mushafMinZoom
                scrollView.contentOffset = .zero
                isClampingZoom = false
            } else if scrollView.zoomScale > mushafMaxZoom {
                isClampingZoom = true
                scrollView.zoomScale = mushafMaxZoom
                isClampingZoom = false
            }

            if zoomContentView.frame.origin != .zero {
                zoomContentView.frame.origin = .zero
            }

            let isZoomed = scrollView.zoomScale > mushafZoomActiveThreshold
            if scrollView.panGestureRecognizer.isEnabled != isZoomed {
                scrollView.panGestureRecognizer.isEnabled = isZoomed
            }
            if !isZoomed && scrollView.contentOffset != .zero {
                isClampingOffset = true
                scrollView.contentOffset = .zero
                isClampingOffset = false
            }
            reportZoomStateIfChanged(isZoomed)
        }

        public func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard !isClampingOffset else { return }
            let maxX = max(0, scrollView.contentSize.width - scrollView.bounds.width)
            let maxY = max(0, scrollView.contentSize.height - scrollView.bounds.height)
            let clampedX: CGFloat
            let clampedY: CGFloat
            if scrollView.zoomScale <= mushafZoomActiveThreshold {
                clampedX = 0
                clampedY = 0
            } else {
                clampedX = min(max(0, scrollView.contentOffset.x), maxX)
                clampedY = min(max(0, scrollView.contentOffset.y), maxY)
            }
            if abs(scrollView.contentOffset.x - clampedX) > 0.25
                || abs(scrollView.contentOffset.y - clampedY) > 0.25
            {
                isClampingOffset = true
                scrollView.contentOffset = CGPoint(x: clampedX, y: clampedY)
                isClampingOffset = false
            }
        }

        public func scrollViewDidEndZooming(
            _ scrollView: UIScrollView,
            with view: UIView?,
            atScale scale: CGFloat
        ) {
            guard let zoomScroll = scrollView as? MushafZoomUIScrollView else { return }
            if scale <= mushafZoomActiveThreshold {
                if abs(scrollView.zoomScale - mushafMinZoom) > 0.001 {
                    UIView.animate(
                        withDuration: 0.16,
                        delay: 0,
                        options: [.curveEaseOut, .beginFromCurrentState]
                    ) {
                        scrollView.setZoomScale(mushafMinZoom, animated: false)
                        scrollView.contentOffset = .zero
                    } completion: { [weak self, weak zoomScroll] _ in
                        guard let self, let zoomScroll else { return }
                        self.finalizeZoomScale(mushafMinZoom, in: zoomScroll)
                    }
                } else {
                    scrollView.zoomScale = mushafMinZoom
                    scrollView.contentOffset = .zero
                    finalizeZoomScale(mushafMinZoom, in: zoomScroll)
                }
            } else {
                let clamped = min(scale, mushafMaxZoom)
                if scrollView.zoomScale > mushafMaxZoom {
                    scrollView.zoomScale = clamped
                }
                finalizeZoomScale(clamped, in: zoomScroll)
            }
        }

        // MARK: - Double-Tap Zoom (`1.0x <-> 1.75x`)

        @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended,
                  isZoomEnabled,
                  let scrollView
            else { return }

            if scrollView.zoomScale > mushafZoomActiveThreshold {
                UIView.animate(
                    withDuration: 0.25,
                    delay: 0,
                    options: [.curveEaseInOut, .beginFromCurrentState]
                ) {
                    scrollView.setZoomScale(mushafMinZoom, animated: false)
                    scrollView.contentOffset = .zero
                } completion: { [weak self, weak scrollView] _ in
                    guard let self, let scrollView else { return }
                    self.finalizeZoomScale(mushafMinZoom, in: scrollView)
                }
            } else {
                let tapPoint = recognizer.location(in: zoomContentView)
                let targetRect = Self.zoomRect(
                    for: mushafDoubleTapZoom,
                    center: tapPoint,
                    in: scrollView
                )
                UIView.animate(
                    withDuration: 0.25,
                    delay: 0,
                    options: [.curveEaseInOut, .beginFromCurrentState]
                ) {
                    scrollView.zoom(to: targetRect, animated: false)
                } completion: { [weak self, weak scrollView] _ in
                    guard let self, let scrollView else { return }
                    self.finalizeZoomScale(scrollView.zoomScale, in: scrollView)
                }
            }
        }

        public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            // Avoid double-tap zooming interactive buttons (e.g. QCF offline Retry button).
            var cursor = touch.view
            while let view = cursor {
                if view is UIControl { return false }
                if view === scrollView { break }
                cursor = view.superview
            }
            return isZoomEnabled
        }

        // MARK: - Vector Scale & Reset Helpers

        func finalizeZoomScale(_ scale: CGFloat, in scrollView: MushafZoomUIScrollView) {
            let effectiveScale = scale <= mushafZoomActiveThreshold
                ? mushafMinZoom
                : min(scale, mushafMaxZoom)
            let isZoomed = effectiveScale > mushafZoomActiveThreshold

            if !isZoomed {
                if abs(scrollView.zoomScale - mushafMinZoom) > 0.001 {
                    isClampingZoom = true
                    scrollView.zoomScale = mushafMinZoom
                    isClampingZoom = false
                }
                if scrollView.contentOffset != .zero {
                    isClampingOffset = true
                    scrollView.contentOffset = .zero
                    isClampingOffset = false
                }
            }

            scrollView.panGestureRecognizer.isEnabled = isZoomed
            let targetVectorScale = scrollView.targetVectorScale(for: effectiveScale)
            scrollView.appliedVectorScale = targetVectorScale
            applyVectorScaleRecursively(in: zoomContentView, targetScale: targetVectorScale)
            reportZoomStateIfChanged(isZoomed)
        }

        func syncCurrentVectorScaleIfZoomed(in scrollView: MushafZoomUIScrollView) {
            guard scrollView.zoomScale > mushafZoomActiveThreshold else { return }
            let targetVectorScale = scrollView.targetVectorScale(for: scrollView.zoomScale)
            applyVectorScaleRecursively(in: zoomContentView, targetScale: targetVectorScale)
        }

        func resetZoomImmediately(in scrollView: MushafZoomUIScrollView, deferCallback: Bool = false) {
            isClampingZoom = true
            isClampingOffset = true
            if abs(scrollView.zoomScale - mushafMinZoom) > 0.001 {
                scrollView.setZoomScale(mushafMinZoom, animated: false)
            }
            if scrollView.contentOffset != .zero {
                scrollView.setContentOffset(.zero, animated: false)
            }
            zoomContentView.frame.origin = .zero
            scrollView.panGestureRecognizer.isEnabled = false
            isClampingOffset = false
            isClampingZoom = false

            let baseScale = scrollView.targetVectorScale(for: mushafMinZoom)
            scrollView.appliedVectorScale = baseScale
            applyVectorScaleRecursively(in: zoomContentView, targetScale: baseScale)
            reportZoomStateIfChanged(false, deferCallback: deferCallback)
        }

        /// The container goes away while zoomed, as in a rotation to landscape, so the reader must hear that
        /// the zoom ended. The report waits for the view update to finish.
        func reportUnzoomedBeforeDismantle() {
            guard isReportedZoomed else { return }
            isReportedZoomed = false
            let report = onZoomedChanged
            Task { @MainActor in
                report?(false)
            }
        }

        private func applyVectorScaleRecursively(in view: UIView, targetScale: CGFloat) {
            if view is DKMushafCanvasUIView || view is QCFCanvasUIView {
                if abs(view.contentScaleFactor - targetScale) > 0.01
                    || abs(view.layer.contentsScale - targetScale) > 0.01
                {
                    view.contentScaleFactor = targetScale
                    view.layer.contentsScale = targetScale
                    view.setNeedsDisplay()
                }
                return
            }
            for subview in view.subviews {
                applyVectorScaleRecursively(in: subview, targetScale: targetScale)
            }
        }

        private func reportZoomStateIfChanged(_ isZoomed: Bool, deferCallback: Bool = false) {
            guard isReportedZoomed != isZoomed else { return }
            isReportedZoomed = isZoomed
            if deferCallback {
                Task { @MainActor [weak self] in
                    guard let self, self.isReportedZoomed == isZoomed else { return }
                    self.onZoomedChanged?(isZoomed)
                }
            } else {
                onZoomedChanged?(isZoomed)
            }
        }

        static func zoomRect(
            for scale: CGFloat,
            center: CGPoint,
            in scrollView: UIScrollView
        ) -> CGRect {
            let clampedScale = min(max(scale, mushafMinZoom), mushafMaxZoom)
            let width = scrollView.bounds.width / clampedScale
            let height = scrollView.bounds.height / clampedScale
            let rawX = center.x - width * 0.5
            let rawY = center.y - height * 0.5
            let maxX = max(0, scrollView.bounds.width - width)
            let maxY = max(0, scrollView.bounds.height - height)
            return CGRect(
                x: min(max(0, rawX), maxX),
                y: min(max(0, rawY), maxY),
                width: width,
                height: height
            )
        }
    }
}
#endif
