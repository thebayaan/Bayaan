import BayaanCoreModels
import SwiftUI

/// One page of the vertical Mushaf scroll (`MushafPageContent.tsx`): its lines only, with no card,
/// book edge, labels or margins, so the next page's first line follows its last one. The canvas runs
/// past the page's own frame and nothing clips it.
struct MushafContinuousPageView: View {
    let store: MushafReaderStore
    let pageNumber: UInt16
    let geometry: ContinuousMushafGeometry
    let recitationWordStatuses: [String: HifzWordStatus]
    let recitationMarks: [RecitationMistakeSelection]
    let recitationFlaggedAyahs: Set<VerseKey>
    let recitedVerse: VerseKey?
    let mask: MushafReaderView.CanvasRecitationMask

    /// The last complete Digital Khatt page of this cell.
    @State private var drawnPage: MushafShownPage?

    var body: some View {
        // The base takes the cell's size. The canvas is taller than the page, so it lies over the base:
        // sizing the cell's content, it would be centred and drawn above its place.
        tapTarget
            .overlay(alignment: .topLeading) { placedCanvas }
            // Page coordinates are left to right in every app language.
            .environment(\.layoutDirection, .leftToRight)
            .onAppear {
                keepDrawnPage(livePage)
            }
            .onChange(of: livePage) { _, page in
                keepDrawnPage(page)
            }
    }

    private var placedCanvas: some View {
        canvas(shownPage)
            .frame(width: geometry.pageWidth, height: geometry.canvasHeight)
            .offset(x: geometry.pageLeft, y: geometry.canvasOffset(forPage: pageNumber))
    }

    /// Takes the taps the canvas does not: beside the page, and on a page still loading.
    private var tapTarget: some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture {
                toggleChrome()
            }
    }

    private var livePage: MushafShownPage {
        MushafShownPage(
            layout: store.loadedPages[pageNumber],
            shapedPage: store.shapedPages[pageNumber],
            renderer: store.renderer,
            rewayah: store.rewayah
        )
    }

    private var drawsQcf: Bool {
        store.renderer.usesQcfGlyphs(for: store.rewayah)
    }

    /// In the vertical scroll only mushaf 1440 has the theme bands (`MushafPageContent.tsx`).
    nonisolated static func showsThemeZebra(showThemes: Bool, drawsQcf: Bool) -> Bool {
        showThemes && drawsQcf
    }

    /// While the text, font or size changes, the page drawn before stays up.
    private var shownPage: MushafShownPage {
        let metrics = DigitalKhattPageMetrics(
            pageWidth: geometry.pageWidth,
            paddingHorizontal: geometry.paddingHorizontal
        )
        return livePage.filled(from: drawnPage, pageNumber: pageNumber, lineWidth: metrics.lineWidth)
    }

    private func keepDrawnPage(_ page: MushafShownPage) {
        if page.isDrawnDigitalKhatt {
            drawnPage = page
        } else if drawsQcf, drawnPage != nil {
            drawnPage = nil
        }
    }

    /// Mushaf 1440 draws from its own page data and does not wait for the layout.
    private var qcfPlaceholderLayout: PageLayout? {
        guard drawsQcf else { return nil }
        let decorations = store.pageDecorations[pageNumber]
        return PageLayout(
            pageNumber: pageNumber,
            script: .qcfV2,
            rewayah: store.rewayah,
            juzNumber: decorations?.juzNumber ?? MushafMetadata.juzForPage(pageNumber, script: .qcfV2),
            hizbNumber: decorations?.hizbNumber ?? 1,
            lines: []
        )
    }

    private func toggleChrome() {
        withAnimation(.easeInOut(duration: 0.30)) {
            store.toggleImmersive()
        }
    }

    /// Blank until the page is loaded: a spinner would sit in the middle of the text. A page that
    /// could not be read says so.
    @ViewBuilder
    private func canvas(_ shown: MushafShownPage) -> some View {
        if let layout = shown.layout ?? qcfPlaceholderLayout {
            pageCanvas(layout, shown: shown)
        } else if let failure = store.loadFailure(ofPage: pageNumber) {
            MushafLoadFailedView(failure: failure, themeSpec: store.themeSpec)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Color.clear
        }
    }

    private func pageCanvas(_ layout: PageLayout, shown: MushafShownPage) -> MushafPageCanvasView {
        let pageNum = pageNumber
        return MushafPageCanvasView(
            pageLayout: layout,
            shapedPage: shown.shapedPage,
            decorations: store.pageDecorations[pageNum],
            rustTajweedSpans: store.pageTajweedSpans[pageNum] ?? [],
            rewayahDiffs: store.pageRewayahDiffs[pageNum],
            allahNameSpans: store.pageAllahNameSpans[pageNum] ?? [],
            allahNameWordKeys: store.allahNameHighlightEnabled ? (store.pageAllahNameWordKeys[pageNum] ?? []) : [],
            themeZebraVerses: Self.showsThemeZebra(showThemes: store.showThemes, drawsQcf: drawsQcf)
                ? (store.pageThemeZebraVerseKeys[pageNum] ?? [])
                : [],
            basmalaText: store.pageBasmalaTexts[pageNum],
            surahs: store.surahs,
            renderer: shown.renderer,
            rewayah: shown.rewayah,
            scriptOption: store.scriptOption,
            themeSpec: store.themeSpec,
            activePlayingVerse: store.activePlayingVerse,
            activeWordPosition: store.activeWordPosition,
            selectedVerse: store.selectedVerseForHighlight,
            selectedVerseKeys: store.selectedVerseKeysOnCanvas,
            searchHighlightedVerse: store.searchHighlightedVerse,
            searchHighlightedWordPosition: store.searchHighlightedWordPosition,
            searchHighlightedWords: store.searchHighlightedWords,
            // Word ids are those of the reader's rewayah.
            searchHighlightedWordIds: shown.rewayah == store.rewayah ? store.searchHighlightedWordIds : nil,
            highlightsByVerse: store.highlightsByVerse,
            bookmarkedVerses: store.bookmarkedVerses,
            verseBands: store.verseBands.reciting(recitedVerse),
            playingBasmalaSurah: store.playingBasmalaSurah,
            tajweedEnabled: store.effectiveTajweedEnabled,
            showRewayahDiffs: store.effectiveRewayahDiffsEnabled,
            allahNameHighlightEnabled: store.allahNameHighlightEnabled,
            allahNamePalette: store.allahNamePalette,
            arabicTextWeight: store.arabicTextWeight,
            enablePinchZoom: false,
            pagePaddingTop: 0,
            pagePaddingBottom: geometry.bottomOverflow,
            pagePaddingHorizontal: geometry.paddingHorizontal,
            drawsBackground: false,
            recitationWordStatuses: recitationWordStatuses,
            recitationMarks: recitationMarks,
            recitationFlaggedAyahs: recitationFlaggedAyahs,
            recitationHideText: mask.hideText,
            recitationRevealedWords: mask.revealedWords,
            recitationRevealedThrough: mask.revealedThrough,
            dataSource: store.dataSource,
            downloadExecutor: store.downloadExecutor,
            onToggleChrome: {
                toggleChrome()
            },
            onTapRecitationMark: { mark in
                store.openRecitationMistake(mark)
            },
            onDragSelectStart: { wordId, vk in
                store.handleDragSelectStart(pageNumber: pageNum, wordId: wordId, fallbackVerseKey: vk)
            },
            onDragSelectUpdate: { wordId, _ in
                store.handleDragSelectUpdate(pageNumber: pageNum, currentWordId: wordId)
            },
            onDragSelectEnd: {
                store.handleDragSelectEnd()
            },
            onDragSelectCancel: {
                store.handleDragSelectCancel()
            },
            onViewportMeasured: { widthPx, fontSizePx in
                store.updateViewportMetrics(widthPx: widthPx, fontSizePx: fontSizePx, inSpread: false)
            },
            isActivePage: pageNum == store.currentPage
        )
    }
}
