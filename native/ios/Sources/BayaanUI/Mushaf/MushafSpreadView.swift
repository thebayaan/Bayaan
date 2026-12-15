import BayaanCoreModels
import SwiftUI

/// iPad / Landscape Dual-Page Mushaf Spread (`[ Even Left Page | 12pt Spine Gutter | Odd Right Page ]`)
/// synchronized with Rust `getPageSpread`.
///
/// Follows authentic RTL Mushaf physical-book convention:
/// - Odd page (e.g. Page 1) sits on the physical RIGHT
/// - Even page (e.g. Page 2) sits on the physical LEFT
/// - RTL paging swipes left-to-right to advance spreads across all 20 app locales.
/// - Supports all 4 canonical 604p renderers (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`) + exact
///   `origin/develop` single-tap & 400ms long-press + forward drag gestures on both facing pages.
public struct MushafSpreadView: View {
    @Bindable public var store: MushafReaderStore
    public let isRecitationActive: Bool
    public let recitationWordStatuses: [String: HifzWordStatus]
    public let recitationMarks: [RecitationMistakeSelection]
    public let recitationFlaggedAyahs: Set<VerseKey>
    public let recitationRevealedWords: Set<String>
    public let recitationRevealedThrough: HifzRevealedThrough?

    public init(
        store: MushafReaderStore,
        isRecitationActive: Bool = false,
        recitationWordStatuses: [String: HifzWordStatus] = [:],
        recitationMarks: [RecitationMistakeSelection] = [],
        recitationRevealedWords: Set<String> = [],
        recitationRevealedThrough: HifzRevealedThrough? = nil,
        recitationFlaggedAyahs: Set<VerseKey> = []
    ) {
        self.store = store
        self.isRecitationActive = isRecitationActive
        self.recitationWordStatuses = recitationWordStatuses
        self.recitationMarks = recitationMarks
        self.recitationFlaggedAyahs = recitationFlaggedAyahs
        self.recitationRevealedWords = recitationRevealedWords
        self.recitationRevealedThrough = recitationRevealedThrough
    }

    private var spreads: [MushafSpreadPair] {
        MushafMetadata.allSpreads(totalPages: store.totalPages)
    }

    private var activeSpreadIndex: Int {
        MushafMetadata.spreadIndexForPage(store.currentPage, totalPages: store.totalPages)
    }

    private var spreadSelectionBinding: Binding<Int> {
        Binding(
            get: { activeSpreadIndex },
            set: { nextIdx in
                let pair = MushafMetadata.spreadForIndex(nextIdx, totalPages: store.totalPages)
                store.onPageSettled(pair.rightPage)
            }
        )
    }

    private var boundedSpreadWindow: [MushafSpreadPair] {
        let count = spreads.count
        guard count > 0 else { return [] }
        let low = max(0, activeSpreadIndex - 1)
        let high = min(count - 1, activeSpreadIndex + 1)
        return Array(spreads[low...high])
    }

    /// Exact `origin/develop` (`components/mushaf/constants.ts:197`) max single page width on iPad landscape spread.
    public static let iPadMaxPageWidthLandscape: CGFloat = 640

    public var body: some View {
        let bg = store.pageDesign == .book ? store.themeSpec.edgeBackground : store.themeSpec.background

        Group {
            #if os(iOS)
            TabView(selection: spreadSelectionBinding) {
                ForEach(boundedSpreadWindow) { pair in
                    facingSpreadItem(pair: pair, spreadBg: bg)
                        .tag(pair.spreadIndex)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .scrollDisabled(store.activeDragSelection != nil)
            .environment(\.layoutDirection, .rightToLeft)
            .ignoresSafeArea()
            #else
            facingSpreadItem(
                pair: MushafMetadata.spreadForPage(store.currentPage, totalPages: store.totalPages),
                spreadBg: bg
            )
            #endif
        }
        .background(bg.ignoresSafeArea())
    }

    private func facingSpreadItem(pair: MushafSpreadPair, spreadBg: Color) -> some View {
        let gutterWidth = CGFloat(store.currentSpread.facingGap > 0 ? store.currentSpread.facingGap : 12)

        return GeometryReader { proxy in
            let availableForPages = max(1, proxy.size.width - gutterWidth)
            let cappedPageWidth = min(Self.iPadMaxPageWidthLandscape, floor(availableForPages / 2.0))

            HStack(spacing: gutterWidth) {
                // Physical LEFT: Even page (next page in RTL reading order)
                Group {
                    if let leftPage = pair.leftPage {
                        spreadPageFrame(pageNumber: leftPage)
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("mushaf_spread_left_page_\(leftPage)")
                    } else {
                        spreadBg
                    }
                }
                .frame(width: cappedPageWidth, height: proxy.size.height)

                // Physical RIGHT: Odd page (primary page in RTL reading order)
                spreadPageFrame(pageNumber: pair.rightPage)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("mushaf_spread_right_page_\(pair.rightPage)")
                    .frame(width: cappedPageWidth, height: proxy.size.height)
            }
            .environment(\.layoutDirection, .leftToRight)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .center)
            .background(spreadBg)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("mushaf_dual_spread")
        }
    }

    /// Returns `true` iff `pageNumber` belongs to the currently active RTL facing spread pair
    /// (`rightPage` odd or `leftPage` even) containing `currentPage`.
    nonisolated public static func isPageInActiveSpread(
        pageNumber: UInt16,
        currentPage: UInt16,
        totalPages: UInt16
    ) -> Bool {
        let activePair = MushafMetadata.spreadForPage(currentPage, totalPages: totalPages)
        return pageNumber == activePair.rightPage || pageNumber == activePair.leftPage
    }

    private func spreadPageFrame(pageNumber: UInt16) -> some View {
        let isActiveSpreadPage = Self.isPageInActiveSpread(
            pageNumber: pageNumber,
            currentPage: store.currentPage,
            totalPages: store.totalPages
        )
        let mask = MushafReaderView.resolveCanvasRecitationMask(
            hideTextSetting: store.recitationHideText,
            isRecitationActive: isRecitationActive,
            isRecitationAvailable: store.isRecitationAvailable,
            revealedWords: recitationRevealedWords,
            revealedThrough: recitationRevealedThrough
        )
        return MushafPageFrameView(
            pageNumber: pageNumber,
            pageLayout: store.loadedPages[pageNumber],
            shapedPage: store.shapedPages[pageNumber],
            decorations: store.pageDecorations[pageNumber],
            rustTajweedSpans: store.pageTajweedSpans[pageNumber] ?? [],
            rewayahDiffs: store.pageRewayahDiffs[pageNumber],
            allahNameSpans: store.pageAllahNameSpans[pageNumber] ?? [],
            allahNameWordKeys: store.allahNameHighlightEnabled ? (store.pageAllahNameWordKeys[pageNumber] ?? []) : [],
            themeZebraVerses: store.showThemes ? (store.pageThemeZebraVerseKeys[pageNumber] ?? []) : [],
            basmalaText: store.pageBasmalaTexts[pageNumber],
            surahs: store.surahs,
            renderer: store.renderer,
            rewayah: store.rewayah,
            scriptOption: store.scriptOption,
            pageDesign: store.pageDesign,
            themeSpec: store.themeSpec,
            activePlayingVerse: store.activePlayingVerse,
            activeWordPosition: store.activeWordPosition,
            selectedVerse: store.selectedVerseForHighlight,
            selectedVerseKeys: store.selectedVerseKeysOnCanvas,
            searchHighlightedVerse: store.searchHighlightedVerse,
            searchHighlightedWordPosition: store.searchHighlightedWordPosition,
            highlightsByVerse: store.highlightsByVerse,
            bookmarkedVerses: store.bookmarkedVerses,
            tajweedEnabled: store.effectiveTajweedEnabled,
            showRewayahDiffs: store.effectiveRewayahDiffsEnabled,
            allahNameHighlightEnabled: store.allahNameHighlightEnabled,
            allahNamePalette: store.allahNamePalette,
            fontScale: store.fontScale,
            arabicTextWeight: store.arabicTextWeight,
            symmetricEdges: false,
            enablePinchZoom: false,
            isCompactLandscape: false,
            isCurrentPage: isActiveSpreadPage,
            isChromeVisible: store.isChromeVisible && !store.isSearchMode,
            recitationWordStatuses: recitationWordStatuses,
            recitationMarks: recitationMarks,
            recitationFlaggedAyahs: recitationFlaggedAyahs,
            recitationHideText: mask.hideText,
            recitationRevealedWords: mask.revealedWords,
            recitationRevealedThrough: mask.revealedThrough,
            dataSource: store.dataSource,
            downloadExecutor: store.downloadExecutor,
            onToggleChrome: { store.toggleImmersive() },
            onTapRecitationMark: { mark in store.openRecitationMistake(mark) },
            onDragSelectStart: { wordId, vk in
                store.handleDragSelectStart(pageNumber: pageNumber, wordId: wordId, fallbackVerseKey: vk)
            },
            onDragSelectUpdate: { wordId, _ in
                store.handleDragSelectUpdate(pageNumber: pageNumber, currentWordId: wordId)
            },
            onDragSelectEnd: {
                store.handleDragSelectEnd()
            },
            onDragSelectCancel: {
                store.handleDragSelectCancel()
            },
            onViewportMeasured: { widthPx, fontSizePx in
                store.updateViewportMetrics(widthPx: widthPx, fontSizePx: fontSizePx)
            }
        )
    }
}
