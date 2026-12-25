import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

extension MushafReaderView {
    @ViewBuilder
    var classicPageReader: some View {
        #if os(iOS)
        let resolvedLanguage: LanguageCode = language == .en ? store.language : language
        MushafPagedCollectionHost(
            store: store,
            language: resolvedLanguage,
            currentPage: store.currentPage,
            jumpNonce: store.jumpNonce,
            totalPages: store.totalPages,
            isScrollEnabled: store.activeDragSelection == nil,
            isVerticalScroll: store.isVerticalScroll,
            isRegularWidth: isRegularWidth,
            isCompactLandscape: isCompactLandscape,
            isRecitationListening: canHideRecitationText,
            recitationWordStatuses: recitationWordStatuses,
            recitationMarks: activeRecitationMarks,
            recitationFlaggedAyahs: recitationFlaggedAyahs,
            recitationRevealedWords: recitationRevealedWords,
            recitationRevealedThrough: recitationRevealedThrough,
            recitedVerse: recitedVerse
        )
        .ignoresSafeArea()
        #else
        pageFrame(for: store.currentPage)
            .environment(\.layoutDirection, .rightToLeft)
        #endif
    }

    private func pageFrame(for pageNum: UInt16) -> some View {
        let isRecitationPage = pageNum == store.currentPage
        let mask = Self.resolveCanvasRecitationMask(
            hideTextSetting: store.recitationHideText,
            isRecitationActive: canHideRecitationText,
            isRecitationAvailable: store.isRecitationAvailable,
            revealedWords: recitationRevealedWords,
            revealedThrough: recitationRevealedThrough
        )
        return MushafPageFrameView(
            pageNumber: pageNum,
            pageLayout: store.loadedPages[pageNum],
            loadFailure: store.loadFailure(ofPage: pageNum),
            shapedPage: store.shapedPages[pageNum],
            decorations: store.pageDecorations[pageNum],
            rustTajweedSpans: store.pageTajweedSpans[pageNum] ?? [],
            rewayahDiffs: store.pageRewayahDiffs[pageNum],
            allahNameSpans: store.pageAllahNameSpans[pageNum] ?? [],
            allahNameWordKeys: store.allahNameHighlightEnabled ? (store.pageAllahNameWordKeys[pageNum] ?? []) : [],
            themeZebraVerses: store.showThemes ? (store.pageThemeZebraVerseKeys[pageNum] ?? []) : [],
            basmalaText: store.pageBasmalaTexts[pageNum],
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
            symmetricEdges: isRegularWidth,
            enablePinchZoom: true,
            isCompactLandscape: isCompactLandscape,
            isCurrentPage: isRecitationPage,
            isChromeVisible: store.isChromeVisible && !store.isSearchMode,
            recitationWordStatuses: recitationWordStatuses,
            recitationMarks: activeRecitationMarks,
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
                store.updateViewportMetrics(widthPx: widthPx, fontSizePx: fontSizePx)
            }
        )
        .environment(\.bayaanLanguage, language == .en ? store.language : language)
    }
}

#if os(iOS)
// MARK: - Fixed-604-Page Lazy RTL `UICollectionView` Paging Host (`int_01_mushaf_page_turn`)

/// Observable container for non-store inputs shared across live Mushaf pager cells without
/// triggering `UICollectionView.reloadData()` or recreating `UIHostingController` instances.
@MainActor
@Observable
private final class MushafPagerRenderState {
    var language: LanguageCode
    var isRegularWidth: Bool
    var isCompactLandscape: Bool
    var isRecitationListening: Bool
    var recitationWordStatuses: [String: HifzWordStatus]
    var recitationMarks: [RecitationMistakeSelection]
    var recitationFlaggedAyahs: Set<VerseKey>
    var recitationRevealedWords: Set<String>
    var recitationRevealedThrough: HifzRevealedThrough?
    var recitedVerse: VerseKey?
    /// Set by the pager in the vertical scroll, `nil` for the paged pages.
    var continuousGeometry: ContinuousMushafGeometry?

    init(
        language: LanguageCode,
        isRegularWidth: Bool,
        isCompactLandscape: Bool,
        isRecitationListening: Bool,
        recitationWordStatuses: [String: HifzWordStatus],
        recitationMarks: [RecitationMistakeSelection],
        recitationFlaggedAyahs: Set<VerseKey>,
        recitationRevealedWords: Set<String>,
        recitationRevealedThrough: HifzRevealedThrough?,
        recitedVerse: VerseKey?
    ) {
        self.language = language
        self.isRegularWidth = isRegularWidth
        self.isCompactLandscape = isCompactLandscape
        self.isRecitationListening = isRecitationListening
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
private final class MushafPagerCellState {
    var pageNumber: UInt16

    init(pageNumber: UInt16) {
        self.pageNumber = pageNumber
    }
}

private struct MushafPagedCellContentView: View {
    let store: MushafReaderStore
    let renderState: MushafPagerRenderState
    let cellState: MushafPagerCellState

    private var recitationMask: MushafReaderView.CanvasRecitationMask {
        MushafReaderView.resolveCanvasRecitationMask(
            hideTextSetting: store.recitationHideText,
            isRecitationActive: renderState.isRecitationListening,
            isRecitationAvailable: store.isRecitationAvailable,
            revealedWords: renderState.recitationRevealedWords,
            revealedThrough: renderState.recitationRevealedThrough
        )
    }

    var body: some View {
        Group {
            if let geometry = renderState.continuousGeometry {
                continuousPage(geometry)
            } else {
                framedPage
            }
        }
        .environment(\.bayaanLanguage, renderState.language)
    }

    private func continuousPage(_ geometry: ContinuousMushafGeometry) -> some View {
        MushafContinuousPageView(
            store: store,
            pageNumber: cellState.pageNumber,
            geometry: geometry,
            recitationWordStatuses: renderState.recitationWordStatuses,
            recitationMarks: renderState.recitationMarks,
            recitationFlaggedAyahs: renderState.recitationFlaggedAyahs,
            recitedVerse: renderState.recitedVerse,
            mask: recitationMask
        )
    }

    private var framedPage: some View {
        let pageNum = cellState.pageNumber
        let isRecitationPage = pageNum == store.currentPage
        let mask = recitationMask
        return MushafPageFrameView(
            pageNumber: pageNum,
            pageLayout: store.loadedPages[pageNum],
            loadFailure: store.loadFailure(ofPage: pageNum),
            shapedPage: store.shapedPages[pageNum],
            decorations: store.pageDecorations[pageNum],
            rustTajweedSpans: store.pageTajweedSpans[pageNum] ?? [],
            rewayahDiffs: store.pageRewayahDiffs[pageNum],
            allahNameSpans: store.pageAllahNameSpans[pageNum] ?? [],
            allahNameWordKeys: store.allahNameHighlightEnabled ? (store.pageAllahNameWordKeys[pageNum] ?? []) : [],
            themeZebraVerses: store.showThemes ? (store.pageThemeZebraVerseKeys[pageNum] ?? []) : [],
            basmalaText: store.pageBasmalaTexts[pageNum],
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
            verseBands: store.verseBands.reciting(renderState.recitedVerse),
            playingBasmalaSurah: store.playingBasmalaSurah,
            tajweedEnabled: store.effectiveTajweedEnabled,
            showRewayahDiffs: store.effectiveRewayahDiffsEnabled,
            allahNameHighlightEnabled: store.allahNameHighlightEnabled,
            allahNamePalette: store.allahNamePalette,
            arabicTextWeight: store.arabicTextWeight,
            symmetricEdges: renderState.isRegularWidth,
            enablePinchZoom: true,
            isCompactLandscape: renderState.isCompactLandscape,
            isCurrentPage: isRecitationPage,
            isChromeVisible: store.isChromeVisible && !store.isSearchMode,
            recitationWordStatuses: renderState.recitationWordStatuses,
            recitationMarks: renderState.recitationMarks,
            recitationFlaggedAyahs: renderState.recitationFlaggedAyahs,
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
                store.updateViewportMetrics(widthPx: widthPx, fontSizePx: fontSizePx)
            }
        )
    }
}

private final class MushafPagedPageCell: UICollectionViewCell {
    static let reuseIdentifier = "MushafPagedPageCell"
    private var cellState: MushafPagerCellState?
    private var hostingController: UIHostingController<MushafPagedCellContentView>?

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
        pageNumber: UInt16,
        store: MushafReaderStore,
        renderState: MushafPagerRenderState,
        parent: UIViewController
    ) {
        if let cellState {
            if cellState.pageNumber != pageNumber {
                cellState.pageNumber = pageNumber
            }
            return
        }
        let state = MushafPagerCellState(pageNumber: pageNumber)
        let rootView = MushafPagedCellContentView(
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

private final class MushafPagedReaderController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private let store: MushafReaderStore
    private let renderState: MushafPagerRenderState
    private var totalPages: Int
    private var currentPage: UInt16
    private var isVerticalScroll: Bool
    private var jumpNonce: UInt64
    private var isUserInteracting: Bool = false
    private var isReconfiguringLayout: Bool = false
    private var hasAppliedInitialOffset: Bool = false
    private var lastLayoutSize: CGSize = .zero
    private let slide = MushafPageSlide()
    private var flowLayout: UICollectionViewFlowLayout!
    private var collectionView: UICollectionView!

    init(
        store: MushafReaderStore,
        renderState: MushafPagerRenderState,
        totalPages: UInt16,
        initialPage: UInt16,
        isVerticalScroll: Bool = false
    ) {
        self.store = store
        self.renderState = renderState
        let clampedTotal = max(1, Int(totalPages))
        self.totalPages = clampedTotal
        self.currentPage = min(max(1, initialPage), UInt16(clampedTotal))
        self.isVerticalScroll = isVerticalScroll
        self.jumpNonce = store.jumpNonce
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
        layout.scrollDirection = isVerticalScroll ? .vertical : .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        layout.sectionInset = .zero
        layout.estimatedItemSize = .zero
        self.flowLayout = layout

        let cv = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        cv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cv.backgroundColor = .clear
        // Fixed physical LTR index space:
        // - Horizontal mode uses reversed RTL page mapping (`index = totalPages - page`), so Page 1 sits
        //   rightmost (`index 603`) and swiping left-to-right advances deterministically to Page 2.
        // - Vertical mode uses ascending page mapping (`index = page - 1`), so scrolling downward advances
        //   naturally from Page 1 -> Page 2 -> ... -> Page 604.
        cv.semanticContentAttribute = .forceLeftToRight
        // The vertical scroll runs on and rests anywhere; only the horizontal pager snaps.
        cv.isPagingEnabled = !isVerticalScroll
        cv.isPrefetchingEnabled = false
        cv.isDirectionalLockEnabled = true
        cv.alwaysBounceVertical = isVerticalScroll
        cv.alwaysBounceHorizontal = !isVerticalScroll
        cv.showsHorizontalScrollIndicator = false
        cv.showsVerticalScrollIndicator = false
        cv.scrollsToTop = scrollsToTopOnStatusBarTap
        cv.contentInsetAdjustmentBehavior = .never
        cv.insetsLayoutMarginsFromSafeArea = false
        cv.dataSource = self
        cv.delegate = self
        cv.register(MushafPagedPageCell.self, forCellWithReuseIdentifier: MushafPagedPageCell.reuseIdentifier)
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
            updateContinuousGeometry()
            flowLayout.invalidateLayout()
            collectionView.frame = view.bounds
            collectionView.layoutIfNeeded()
            applyPageOffset(currentPage)
            hasAppliedInitialOffset = true
        }
    }

    /// Only the vertical scroll goes to page 1 on a status bar tap, and not on iPad, where the reader's
    /// toolbar is close to the status bar (`main.tsx`).
    private var scrollsToTopOnStatusBarTap: Bool {
        isVerticalScroll && !BayaanScale.isTablet
    }

    private func indexForPage(_ page: UInt16) -> Int {
        let clamped = min(max(1, Int(page)), totalPages)
        return isVerticalScroll ? (clamped - 1) : (totalPages - clamped)
    }

    private func pageForIndex(_ index: Int) -> UInt16 {
        let clamped = min(max(0, index), totalPages - 1)
        return isVerticalScroll ? UInt16(clamped + 1) : UInt16(totalPages - clamped)
    }

    /// Sizes the vertical scroll's pages for the view as it is now. The safe area is read here only:
    /// hiding the status bar must not move the text.
    private func updateContinuousGeometry() {
        guard isVerticalScroll, view.bounds.width > 0, view.bounds.height > 0 else {
            renderState.continuousGeometry = nil
            return
        }
        let insets = view.window?.safeAreaInsets ?? view.safeAreaInsets
        renderState.continuousGeometry = ContinuousMushafGeometry(
            viewport: view.bounds.size,
            safeTop: insets.top,
            safeBottom: insets.bottom,
            safeLeft: insets.left,
            safeRight: insets.right,
            isTablet: BayaanScale.isTablet,
            topGap: BayaanScale.vs(60),
            bottomGap: BayaanScale.vs(80)
        )
    }

    /// The page the vertical scroll shows now.
    private func visibleContinuousPage() -> UInt16? {
        let viewport = collectionView.bounds
        let pages = (flowLayout.layoutAttributesForElements(in: viewport) ?? []).map { item in
            (page: pageForIndex(item.indexPath.item), top: item.frame.minY, bottom: item.frame.maxY)
        }
        return ContinuousMushafGeometry.currentPage(
            among: pages,
            viewportTop: viewport.minY,
            viewportHeight: viewport.height
        )
    }

    private func applyPageOffset(_ page: UInt16, animated: Bool = false) {
        let target: CGPoint
        if isVerticalScroll {
            let indexPath = IndexPath(item: indexForPage(page), section: 0)
            guard let item = flowLayout.layoutAttributesForItem(at: indexPath) else { return }
            let targetY = ContinuousMushafGeometry.scrollOffset(
                toPage: page,
                pageTop: item.frame.minY,
                contentHeight: flowLayout.collectionViewContentSize.height,
                viewportHeight: collectionView.bounds.height
            )
            target = CGPoint(x: 0, y: targetY)
        } else {
            let w = collectionView.bounds.width
            guard w > 0 else { return }
            target = CGPoint(x: CGFloat(indexForPage(page)) * w, y: 0)
        }
        let offset = collectionView.contentOffset
        let isAway = abs(offset.x - target.x) > 0.5 || abs(offset.y - target.y) > 0.5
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
        applyPageOffset(currentPage)
    }

    func sync(
        language: LanguageCode,
        totalPages: UInt16,
        targetPage: UInt16,
        jumpNonce: UInt64,
        isScrollEnabled: Bool,
        isVerticalScroll: Bool,
        isRegularWidth: Bool,
        isCompactLandscape: Bool,
        isRecitationListening: Bool,
        recitationWordStatuses: [String: HifzWordStatus],
        recitationMarks: [RecitationMistakeSelection],
        recitationFlaggedAyahs: Set<VerseKey>,
        recitationRevealedWords: Set<String>,
        recitationRevealedThrough: HifzRevealedThrough?,
        recitedVerse: VerseKey?
    ) {
        if renderState.language != language { renderState.language = language }
        if renderState.isRegularWidth != isRegularWidth { renderState.isRegularWidth = isRegularWidth }
        if renderState.isCompactLandscape != isCompactLandscape { renderState.isCompactLandscape = isCompactLandscape }
        if renderState.isRecitationListening != isRecitationListening { renderState.isRecitationListening = isRecitationListening }
        if renderState.recitationWordStatuses != recitationWordStatuses { renderState.recitationWordStatuses = recitationWordStatuses }
        if renderState.recitationMarks != recitationMarks { renderState.recitationMarks = recitationMarks }
        if renderState.recitationFlaggedAyahs != recitationFlaggedAyahs { renderState.recitationFlaggedAyahs = recitationFlaggedAyahs }
        if renderState.recitationRevealedWords != recitationRevealedWords { renderState.recitationRevealedWords = recitationRevealedWords }
        if renderState.recitationRevealedThrough != recitationRevealedThrough { renderState.recitationRevealedThrough = recitationRevealedThrough }
        if renderState.recitedVerse != recitedVerse { renderState.recitedVerse = recitedVerse }

        if let cv = collectionView, cv.isScrollEnabled != isScrollEnabled {
            cv.isScrollEnabled = isScrollEnabled
        }

        let nextTotal = max(1, Int(totalPages))
        let clampedTarget = min(max(1, targetPage), UInt16(nextTotal))
        let directionChanged = self.isVerticalScroll != isVerticalScroll
        let totalChanged = nextTotal != self.totalPages
        let jumped = jumpNonce != self.jumpNonce
        self.jumpNonce = jumpNonce

        if directionChanged || totalChanged {
            isReconfiguringLayout = true
            defer { isReconfiguringLayout = false }
            self.isVerticalScroll = isVerticalScroll
            self.totalPages = nextTotal
            self.isUserInteracting = false
            self.currentPage = clampedTarget
            if let layout = flowLayout, let cv = collectionView {
                layout.scrollDirection = isVerticalScroll ? .vertical : .horizontal
                cv.alwaysBounceVertical = isVerticalScroll
                cv.alwaysBounceHorizontal = !isVerticalScroll
                cv.isPagingEnabled = !isVerticalScroll
                cv.scrollsToTop = scrollsToTopOnStatusBarTap
                updateContinuousGeometry()
                layout.invalidateLayout()
                cv.reloadData()
                if hasAppliedInitialOffset {
                    cv.layoutIfNeeded()
                    applyPageOffset(clampedTarget)
                }
            }
            return
        }

        let activelyDragging = isUserInteracting
            && (collectionView?.isDragging == true || collectionView?.isDecelerating == true)
        // In the vertical scroll a jump also lands on the page already current, at its first line
        // (RN `scrollToPage`), and stops a scroll still running.
        let turned = !activelyDragging && clampedTarget != currentPage
        if turned || (jumped && isVerticalScroll) {
            isUserInteracting = false
            let slides = turned && MushafPageTurn.slides(
                isTurn: store.takePageTurn() && !jumped,
                from: Int(currentPage),
                to: Int(clampedTarget),
                isOnScreen: viewIfLoaded?.window != nil,
                reduceMotion: UIAccessibility.isReduceMotionEnabled
            )
            currentPage = clampedTarget
            if hasAppliedInitialOffset {
                applyPageOffset(clampedTarget, animated: slides)
            }
        }
    }

    // MARK: - UICollectionViewDataSource

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        totalPages
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: MushafPagedPageCell.reuseIdentifier,
            for: indexPath
        ) as! MushafPagedPageCell
        let page = pageForIndex(indexPath.item)
        cell.configure(pageNumber: page, store: store, renderState: renderState, parent: self)
        return cell
    }

    // MARK: - UICollectionViewDelegateFlowLayout

    func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        guard let geometry = renderState.continuousGeometry else { return collectionView.bounds.size }
        let height = geometry.height(ofPage: pageForIndex(indexPath.item))
        return CGSize(width: collectionView.bounds.width, height: height)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        insetForSectionAt section: Int
    ) -> UIEdgeInsets {
        guard let geometry = renderState.continuousGeometry else { return .zero }
        return UIEdgeInsets(top: geometry.topInset, left: 0, bottom: geometry.bottomInset, right: 0)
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
        guard let midpointPage = pageUnderScroll(scrollView) else { return }
        if midpointPage != currentPage {
            currentPage = midpointPage
            store.onPageSettled(midpointPage)
        }
    }

    private func pageUnderScroll(_ scrollView: UIScrollView) -> UInt16? {
        if isVerticalScroll { return visibleContinuousPage() }
        let width = scrollView.bounds.width
        guard width > 0 else { return nil }
        return pageForIndex(Int((scrollView.contentOffset.x / width).rounded()))
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            finishPageSettle(scrollView)
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        finishPageSettle(scrollView)
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        // A finger on the page has taken over: the drag, or the slide's fallback, brings it to rest.
        guard !scrollView.isTracking else { return }
        if slide.isRunning {
            landSlide()
        } else {
            finishPageSettle(scrollView)
        }
    }

    /// A tap on the status bar scrolls the vertical Mushaf to its top.
    func scrollViewDidScrollToTop(_ scrollView: UIScrollView) {
        slide.stop()
        finishPageSettle(scrollView)
    }

    /// Reports the page the scroll came to rest on; the offset stays where the reader left it.
    private func finishPageSettle(_ scrollView: UIScrollView) {
        guard !isReconfiguringLayout, !slide.isRunning else { return }
        isUserInteracting = false
        guard let settledPage = pageUnderScroll(scrollView) else { return }
        if settledPage != currentPage || store.currentPage != settledPage {
            currentPage = settledPage
            store.onPageSettled(settledPage)
        }
    }
}

private struct MushafPagedCollectionHost: UIViewControllerRepresentable {
    let store: MushafReaderStore
    let language: LanguageCode
    let currentPage: UInt16
    let jumpNonce: UInt64
    let totalPages: UInt16
    let isScrollEnabled: Bool
    let isVerticalScroll: Bool
    let isRegularWidth: Bool
    let isCompactLandscape: Bool
    let isRecitationListening: Bool
    let recitationWordStatuses: [String: HifzWordStatus]
    let recitationMarks: [RecitationMistakeSelection]
    let recitationFlaggedAyahs: Set<VerseKey>
    let recitationRevealedWords: Set<String>
    let recitationRevealedThrough: HifzRevealedThrough?
    let recitedVerse: VerseKey?

    func makeUIViewController(context: Context) -> MushafPagedReaderController {
        let state = MushafPagerRenderState(
            language: language,
            isRegularWidth: isRegularWidth,
            isCompactLandscape: isCompactLandscape,
            isRecitationListening: isRecitationListening,
            recitationWordStatuses: recitationWordStatuses,
            recitationMarks: recitationMarks,
            recitationFlaggedAyahs: recitationFlaggedAyahs,
            recitationRevealedWords: recitationRevealedWords,
            recitationRevealedThrough: recitationRevealedThrough,
            recitedVerse: recitedVerse
        )
        return MushafPagedReaderController(
            store: store,
            renderState: state,
            totalPages: totalPages,
            initialPage: currentPage,
            isVerticalScroll: isVerticalScroll
        )
    }

    func updateUIViewController(_ uiViewController: MushafPagedReaderController, context: Context) {
        uiViewController.sync(
            language: language,
            totalPages: totalPages,
            targetPage: currentPage,
            jumpNonce: jumpNonce,
            isScrollEnabled: isScrollEnabled,
            isVerticalScroll: isVerticalScroll,
            isRegularWidth: isRegularWidth,
            isCompactLandscape: isCompactLandscape,
            isRecitationListening: isRecitationListening,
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
