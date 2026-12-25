import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// iPad / Landscape Dual-Page Mushaf Spread (`[ Even Left Page | 12pt Spine Gutter | Odd Right Page ]`)
/// synchronized with Rust `getPageSpread`.
///
/// Follows authentic RTL Mushaf physical-book convention:
/// - Odd page (e.g. Page 1) sits on the physical RIGHT
/// - Even page (e.g. Page 2) sits on the physical LEFT
/// - Fixed-count paged `UICollectionView` (`numberOfItemsInSection = totalSpreads`, RTL item mapping
///   `item = totalSpreads - 1 - spreadIndex`) eliminates SwiftUI `TabView`/`ForEach` mid-scroll
///   `contentOffset` shifts (`RC-11`) while preserving `isScrollEnabled = (activeDragSelection == nil)`.
/// - Supports all 4 canonical 604p renderers (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`) + exact
///   `origin/develop` single-tap & 400ms long-press + forward drag gestures on both facing pages.
public struct MushafSpreadView: View {
    @Environment(\.bayaanLanguage) private var language

    @Bindable public var store: MushafReaderStore
    public let isRecitationActive: Bool
    public let recitationWordStatuses: [String: HifzWordStatus]
    public let recitationMarks: [RecitationMistakeSelection]
    public let recitationFlaggedAyahs: Set<VerseKey>
    public let recitationRevealedWords: Set<String>
    public let recitationRevealedThrough: HifzRevealedThrough?
    /// Verse the reader is reciting: banded in the player's place.
    public let recitedVerse: VerseKey?

    public init(
        store: MushafReaderStore,
        isRecitationActive: Bool = false,
        recitationWordStatuses: [String: HifzWordStatus] = [:],
        recitationMarks: [RecitationMistakeSelection] = [],
        recitationRevealedWords: Set<String> = [],
        recitationRevealedThrough: HifzRevealedThrough? = nil,
        recitationFlaggedAyahs: Set<VerseKey> = [],
        recitedVerse: VerseKey? = nil
    ) {
        self.store = store
        self.isRecitationActive = isRecitationActive
        self.recitationWordStatuses = recitationWordStatuses
        self.recitationMarks = recitationMarks
        self.recitationFlaggedAyahs = recitationFlaggedAyahs
        self.recitationRevealedWords = recitationRevealedWords
        self.recitationRevealedThrough = recitationRevealedThrough
        self.recitedVerse = recitedVerse
    }

    private var activeSpreadIndex: Int {
        MushafMetadata.spreadIndexForPage(store.currentPage, totalPages: store.totalPages)
    }

    /// Exact `origin/develop` (`components/mushaf/constants.ts:197`) max single page width on iPad landscape spread.
    public static let iPadMaxPageWidthLandscape: CGFloat = 640

    /// Bijective RTL mapping from logical `spreadIndex` (`0..<totalSpreads`) to fixed-LTR
    /// `UICollectionView` item index (`totalSpreads - 1` rightmost for Spread 0 `[2|1]`).
    nonisolated public static func collectionItemIndex(forSpreadIndex spreadIndex: Int, totalSpreads: Int) -> Int {
        let safeTotal = max(1, totalSpreads)
        let clamped = min(max(0, spreadIndex), safeTotal - 1)
        return safeTotal - 1 - clamped
    }

    /// Inverse mapping from fixed-LTR `UICollectionView` item index back to logical `spreadIndex`.
    nonisolated public static func spreadIndex(forCollectionItem item: Int, totalSpreads: Int) -> Int {
        let safeTotal = max(1, totalSpreads)
        let clamped = min(max(0, item), safeTotal - 1)
        return safeTotal - 1 - clamped
    }

    public var body: some View {
        let bg = store.pageDesign == .book ? store.themeSpec.edgeBackground : store.themeSpec.background

        Group {
            #if os(iOS)
            MushafSpreadPagedCollectionHost(
                store: store,
                language: language == .en ? store.language : language,
                currentSpreadIndex: activeSpreadIndex,
                totalPages: store.totalPages,
                isScrollEnabled: store.activeDragSelection == nil,
                isRecitationActive: isRecitationActive,
                recitationWordStatuses: recitationWordStatuses,
                recitationMarks: recitationMarks,
                recitationFlaggedAyahs: recitationFlaggedAyahs,
                recitationRevealedWords: recitationRevealedWords,
                recitationRevealedThrough: recitationRevealedThrough,
                recitedVerse: recitedVerse
            )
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

    #if !os(iOS)
    private func facingSpreadItem(pair: MushafSpreadPair, spreadBg: Color) -> some View {
        MushafSpreadFacingContentView(
            store: store,
            pair: pair,
            isRecitationActive: isRecitationActive,
            recitationWordStatuses: recitationWordStatuses,
            recitationMarks: recitationMarks,
            recitationFlaggedAyahs: recitationFlaggedAyahs,
            recitationRevealedWords: recitationRevealedWords,
            recitationRevealedThrough: recitationRevealedThrough,
            recitedVerse: recitedVerse
        )
    }
    #endif
}

private struct MushafSpreadFacingContentView: View {
    let store: MushafReaderStore
    let pair: MushafSpreadPair
    let isRecitationActive: Bool
    let recitationWordStatuses: [String: HifzWordStatus]
    let recitationMarks: [RecitationMistakeSelection]
    let recitationFlaggedAyahs: Set<VerseKey>
    let recitationRevealedWords: Set<String>
    let recitationRevealedThrough: HifzRevealedThrough?
    let recitedVerse: VerseKey?

    var body: some View {
        let spreadBg = store.pageDesign == .book ? store.themeSpec.edgeBackground : store.themeSpec.background
        let gutterWidth = CGFloat(store.currentSpread.facingGap > 0 ? store.currentSpread.facingGap : 12)

        GeometryReader { proxy in
            let availableForPages = max(1, proxy.size.width - gutterWidth)
            let cappedPageWidth = min(MushafSpreadView.iPadMaxPageWidthLandscape, floor(availableForPages / 2.0))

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

    private func spreadPageFrame(pageNumber: UInt16) -> some View {
        let isActiveSpreadPage = MushafSpreadView.isPageInActiveSpread(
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
            loadFailure: store.loadFailure(ofPage: pageNumber),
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
            searchHighlightedWords: store.searchHighlightedWords,
            searchHighlightedWordIds: store.searchHighlightedWordIds,
            highlightsByVerse: store.highlightsByVerse,
            bookmarkedVerses: store.bookmarkedVerses,
            verseBands: store.verseBands.reciting(recitedVerse),
            playingBasmalaSurah: store.playingBasmalaSurah,
            tajweedEnabled: store.effectiveTajweedEnabled,
            showRewayahDiffs: store.effectiveRewayahDiffsEnabled,
            allahNameHighlightEnabled: store.allahNameHighlightEnabled,
            allahNamePalette: store.allahNamePalette,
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
            onToggleChrome: {
                withAnimation(.easeInOut(duration: 0.30)) {
                    store.toggleImmersive()
                }
            },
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
                store.updateViewportMetrics(widthPx: widthPx, fontSizePx: fontSizePx, inSpread: true)
            }
        )
    }
}

#if os(iOS)
// MARK: - Fixed-Count Lazy RTL `UICollectionView` Dual-Spread Paging Host (`RC-11`)

@MainActor
@Observable
private final class MushafSpreadPagerRenderState {
    var language: LanguageCode
    var isRecitationActive: Bool
    var recitationWordStatuses: [String: HifzWordStatus]
    var recitationMarks: [RecitationMistakeSelection]
    var recitationFlaggedAyahs: Set<VerseKey>
    var recitationRevealedWords: Set<String>
    var recitationRevealedThrough: HifzRevealedThrough?
    var recitedVerse: VerseKey?

    init(
        language: LanguageCode,
        isRecitationActive: Bool,
        recitationWordStatuses: [String: HifzWordStatus],
        recitationMarks: [RecitationMistakeSelection],
        recitationFlaggedAyahs: Set<VerseKey>,
        recitationRevealedWords: Set<String>,
        recitationRevealedThrough: HifzRevealedThrough?,
        recitedVerse: VerseKey?
    ) {
        self.language = language
        self.isRecitationActive = isRecitationActive
        self.recitationWordStatuses = recitationWordStatuses
        self.recitationMarks = recitationMarks
        self.recitationFlaggedAyahs = recitationFlaggedAyahs
        self.recitationRevealedWords = recitationRevealedWords
        self.recitationRevealedThrough = recitationRevealedThrough
        self.recitedVerse = recitedVerse
    }
}

@MainActor
@Observable
private final class MushafSpreadPagerCellState {
    var spreadIndex: Int

    init(spreadIndex: Int) {
        self.spreadIndex = spreadIndex
    }
}

private struct MushafSpreadPagedCellContentView: View {
    let store: MushafReaderStore
    let renderState: MushafSpreadPagerRenderState
    let cellState: MushafSpreadPagerCellState

    var body: some View {
        let pair = MushafMetadata.spreadForIndex(cellState.spreadIndex, totalPages: store.totalPages)
        MushafSpreadFacingContentView(
            store: store,
            pair: pair,
            isRecitationActive: renderState.isRecitationActive,
            recitationWordStatuses: renderState.recitationWordStatuses,
            recitationMarks: renderState.recitationMarks,
            recitationFlaggedAyahs: renderState.recitationFlaggedAyahs,
            recitationRevealedWords: renderState.recitationRevealedWords,
            recitationRevealedThrough: renderState.recitationRevealedThrough,
            recitedVerse: renderState.recitedVerse
        )
        .environment(\.bayaanLanguage, renderState.language)
    }
}

private final class MushafSpreadPagedCell: UICollectionViewCell {
    static let reuseIdentifier = "MushafSpreadPagedCell"
    private var cellState: MushafSpreadPagerCellState?
    private var hostingController: UIHostingController<MushafSpreadPagedCellContentView>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        contentView.insetsLayoutMarginsFromSafeArea = false
        insetsLayoutMarginsFromSafeArea = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        spreadIndex: Int,
        store: MushafReaderStore,
        renderState: MushafSpreadPagerRenderState,
        parent: UIViewController
    ) {
        if let cellState {
            if cellState.spreadIndex != spreadIndex {
                cellState.spreadIndex = spreadIndex
            }
            return
        }
        let state = MushafSpreadPagerCellState(spreadIndex: spreadIndex)
        let rootView = MushafSpreadPagedCellContentView(
            store: store,
            renderState: renderState,
            cellState: state
        )
        let host = UIHostingController(rootView: rootView)
        if #available(iOS 16.4, *) {
            host.safeAreaRegions = []
        }
        host.view.backgroundColor = .clear
        host.view.insetsLayoutMarginsFromSafeArea = false
        host.view.translatesAutoresizingMaskIntoConstraints = false

        parent.addChild(host)
        contentView.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: contentView.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])
        host.didMove(toParent: parent)

        self.cellState = state
        self.hostingController = host
    }
}

private final class MushafSpreadPagedReaderController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private let store: MushafReaderStore
    private let renderState: MushafSpreadPagerRenderState
    private var totalPages: UInt16
    private var totalSpreads: Int
    private var currentSpreadIndex: Int
    private var isUserInteracting: Bool = false
    private var isReconfiguringLayout: Bool = false
    private var hasAppliedInitialOffset: Bool = false
    private var lastLayoutSize: CGSize = .zero
    private let slide = MushafPageSlide()
    private var flowLayout: UICollectionViewFlowLayout!
    private var collectionView: UICollectionView!

    init(
        store: MushafReaderStore,
        renderState: MushafSpreadPagerRenderState,
        totalPages: UInt16,
        initialSpreadIndex: Int
    ) {
        self.store = store
        self.renderState = renderState
        let clampedPages = max(1, totalPages)
        let count = max(1, MushafMetadata.spreadCount(totalPages: clampedPages))
        self.totalPages = clampedPages
        self.totalSpreads = count
        self.currentSpreadIndex = min(max(0, initialSpreadIndex), count - 1)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.insetsLayoutMarginsFromSafeArea = false

        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        layout.sectionInset = .zero
        layout.estimatedItemSize = .zero
        self.flowLayout = layout

        let cv = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        cv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cv.backgroundColor = .clear
        // Fixed physical LTR index space with deterministic reversed RTL spread mapping:
        // Spread 0 (`[2 | 1]`) sits at `item = totalSpreads - 1` so swiping left-to-right advances
        // cleanly to Spread 1 (`[4 | 3]`), Spread 2 (`[6 | 5]`), ... with ZERO item-window shifts.
        cv.semanticContentAttribute = .forceLeftToRight
        cv.isPagingEnabled = true
        cv.isPrefetchingEnabled = false
        cv.isDirectionalLockEnabled = true
        cv.alwaysBounceHorizontal = true
        cv.alwaysBounceVertical = false
        cv.showsHorizontalScrollIndicator = false
        cv.showsVerticalScrollIndicator = false
        cv.scrollsToTop = false
        cv.contentInsetAdjustmentBehavior = .never
        cv.insetsLayoutMarginsFromSafeArea = false
        cv.dataSource = self
        cv.delegate = self
        cv.register(MushafSpreadPagedCell.self, forCellWithReuseIdentifier: MushafSpreadPagedCell.reuseIdentifier)
        view.addSubview(cv)
        self.collectionView = cv
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let boundsSize = view.bounds.size
        guard boundsSize.width > 0, boundsSize.height > 0 else { return }
        if boundsSize != lastLayoutSize || !hasAppliedInitialOffset {
            isReconfiguringLayout = true
            defer { isReconfiguringLayout = false }
            lastLayoutSize = boundsSize
            if flowLayout.itemSize != boundsSize {
                flowLayout.itemSize = boundsSize
                flowLayout.invalidateLayout()
            }
            collectionView.frame = view.bounds
            collectionView.layoutIfNeeded()
            applySpreadOffset(currentSpreadIndex)
            hasAppliedInitialOffset = true
        }
    }

    private func itemForSpread(_ spreadIndex: Int) -> Int {
        MushafSpreadView.collectionItemIndex(forSpreadIndex: spreadIndex, totalSpreads: totalSpreads)
    }

    private func spreadForItem(_ item: Int) -> Int {
        MushafSpreadView.spreadIndex(forCollectionItem: item, totalSpreads: totalSpreads)
    }

    private func applySpreadOffset(_ spreadIndex: Int, animated: Bool = false) {
        let w = collectionView.bounds.width
        guard w > 0 else { return }
        let target = CGPoint(x: CGFloat(itemForSpread(spreadIndex)) * w, y: 0)
        let offset = collectionView.contentOffset
        let isAway = abs(offset.x - target.x) > 0.5 || abs(offset.y) > 0.5
        // A slide still running is stopped even while it passes the target.
        guard isAway || slide.isRunning else { return }
        if animated && isAway {
            slide.start(collectionView, to: target) { [weak self] in self?.landSlide() }
        } else {
            slide.stop()
            collectionView.setContentOffset(target, animated: false)
        }
    }

    private func landSlide() {
        guard slide.isRunning else { return }
        applySpreadOffset(currentSpreadIndex)
    }

    func sync(
        language: LanguageCode,
        totalPages: UInt16,
        targetSpreadIndex: Int,
        isScrollEnabled: Bool,
        isRecitationActive: Bool,
        recitationWordStatuses: [String: HifzWordStatus],
        recitationMarks: [RecitationMistakeSelection],
        recitationFlaggedAyahs: Set<VerseKey>,
        recitationRevealedWords: Set<String>,
        recitationRevealedThrough: HifzRevealedThrough?,
        recitedVerse: VerseKey?
    ) {
        if renderState.language != language { renderState.language = language }
        if renderState.isRecitationActive != isRecitationActive { renderState.isRecitationActive = isRecitationActive }
        if renderState.recitationWordStatuses != recitationWordStatuses { renderState.recitationWordStatuses = recitationWordStatuses }
        if renderState.recitationMarks != recitationMarks { renderState.recitationMarks = recitationMarks }
        if renderState.recitationFlaggedAyahs != recitationFlaggedAyahs { renderState.recitationFlaggedAyahs = recitationFlaggedAyahs }
        if renderState.recitationRevealedWords != recitationRevealedWords { renderState.recitationRevealedWords = recitationRevealedWords }
        if renderState.recitationRevealedThrough != recitationRevealedThrough { renderState.recitationRevealedThrough = recitationRevealedThrough }
        if renderState.recitedVerse != recitedVerse { renderState.recitedVerse = recitedVerse }

        if let cv = collectionView, cv.isScrollEnabled != isScrollEnabled {
            cv.isScrollEnabled = isScrollEnabled
        }

        let clampedPages = max(1, totalPages)
        let nextTotalSpreads = max(1, MushafMetadata.spreadCount(totalPages: clampedPages))
        let clampedTarget = min(max(0, targetSpreadIndex), nextTotalSpreads - 1)

        if nextTotalSpreads != self.totalSpreads || clampedPages != self.totalPages {
            isReconfiguringLayout = true
            defer { isReconfiguringLayout = false }
            self.totalPages = clampedPages
            self.totalSpreads = nextTotalSpreads
            self.isUserInteracting = false
            self.currentSpreadIndex = clampedTarget
            if let layout = flowLayout, let cv = collectionView {
                layout.invalidateLayout()
                cv.reloadData()
                if hasAppliedInitialOffset {
                    cv.layoutIfNeeded()
                    applySpreadOffset(clampedTarget)
                }
            }
            return
        }

        let activelyDragging = isUserInteracting
            && (collectionView?.isDragging == true || collectionView?.isDecelerating == true)
        if !activelyDragging && clampedTarget != currentSpreadIndex {
            isUserInteracting = false
            let slides = MushafPageTurn.slides(
                isTurn: store.takePageTurn(),
                from: currentSpreadIndex,
                to: clampedTarget,
                isOnScreen: viewIfLoaded?.window != nil,
                reduceMotion: UIAccessibility.isReduceMotionEnabled
            )
            currentSpreadIndex = clampedTarget
            if hasAppliedInitialOffset {
                applySpreadOffset(clampedTarget, animated: slides)
            }
        }
    }

    // MARK: - UICollectionViewDataSource

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        totalSpreads
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: MushafSpreadPagedCell.reuseIdentifier,
            for: indexPath
        ) as! MushafSpreadPagedCell
        let spreadIdx = spreadForItem(indexPath.item)
        cell.configure(spreadIndex: spreadIdx, store: store, renderState: renderState, parent: self)
        return cell
    }

    // MARK: - UIScrollViewDelegate

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        slide.stop()
        isUserInteracting = true
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isReconfiguringLayout,
              hasAppliedInitialOffset,
              !slide.isRunning,
              isUserInteracting || scrollView.isDragging || scrollView.isDecelerating
        else {
            return
        }
        let width = scrollView.bounds.width
        guard width > 0 else { return }
        let idx = Int((scrollView.contentOffset.x / width).rounded())
        let midpointSpread = spreadForItem(idx)
        if midpointSpread != currentSpreadIndex {
            currentSpreadIndex = midpointSpread
            let pair = MushafMetadata.spreadForIndex(midpointSpread, totalPages: totalPages)
            store.onPageSettled(pair.rightPage)
        }
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            finishSpreadSettle(scrollView)
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        finishSpreadSettle(scrollView)
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        // A finger on the page has taken over: the drag, or the slide's fallback, brings it to rest.
        guard !scrollView.isTracking else { return }
        if slide.isRunning {
            landSlide()
        } else {
            finishSpreadSettle(scrollView)
        }
    }

    private func finishSpreadSettle(_ scrollView: UIScrollView) {
        guard !isReconfiguringLayout, !slide.isRunning else { return }
        isUserInteracting = false
        let width = scrollView.bounds.width
        guard width > 0 else { return }
        let idx = Int((scrollView.contentOffset.x / width).rounded())
        let settledSpread = spreadForItem(idx)
        let storeSpread = MushafMetadata.spreadIndexForPage(store.currentPage, totalPages: totalPages)
        if settledSpread != currentSpreadIndex || storeSpread != settledSpread {
            currentSpreadIndex = settledSpread
            let pair = MushafMetadata.spreadForIndex(settledSpread, totalPages: totalPages)
            store.onPageSettled(pair.rightPage)
        }
    }
}

private struct MushafSpreadPagedCollectionHost: UIViewControllerRepresentable {
    let store: MushafReaderStore
    let language: LanguageCode
    let currentSpreadIndex: Int
    let totalPages: UInt16
    let isScrollEnabled: Bool
    let isRecitationActive: Bool
    let recitationWordStatuses: [String: HifzWordStatus]
    let recitationMarks: [RecitationMistakeSelection]
    let recitationFlaggedAyahs: Set<VerseKey>
    let recitationRevealedWords: Set<String>
    let recitationRevealedThrough: HifzRevealedThrough?
    let recitedVerse: VerseKey?

    func makeUIViewController(context: Context) -> MushafSpreadPagedReaderController {
        let state = MushafSpreadPagerRenderState(
            language: language,
            isRecitationActive: isRecitationActive,
            recitationWordStatuses: recitationWordStatuses,
            recitationMarks: recitationMarks,
            recitationFlaggedAyahs: recitationFlaggedAyahs,
            recitationRevealedWords: recitationRevealedWords,
            recitationRevealedThrough: recitationRevealedThrough,
            recitedVerse: recitedVerse
        )
        return MushafSpreadPagedReaderController(
            store: store,
            renderState: state,
            totalPages: totalPages,
            initialSpreadIndex: currentSpreadIndex
        )
    }

    func updateUIViewController(_ uiViewController: MushafSpreadPagedReaderController, context: Context) {
        uiViewController.sync(
            language: language,
            totalPages: totalPages,
            targetSpreadIndex: currentSpreadIndex,
            isScrollEnabled: isScrollEnabled,
            isRecitationActive: isRecitationActive,
            recitationWordStatuses: recitationWordStatuses,
            recitationMarks: recitationMarks,
            recitationFlaggedAyahs: recitationFlaggedAyahs,
            recitationRevealedWords: recitationRevealedWords,
            recitationRevealedThrough: recitationRevealedThrough,
            recitedVerse: recitedVerse
        )
    }
}
#endif
