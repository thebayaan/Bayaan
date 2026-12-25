#if os(iOS)
import BayaanCoreModels
import Observation
import SwiftUI
import UIKit

/// Turns the reading list's pages with a sideways swipe, in the page order of the mushaf view:
/// page 1 is rightmost, in every app language.
struct ReadingListPager: UIViewControllerRepresentable {
    let store: MushafReaderStore
    let loader: ReadingListRowLoader
    let currentPage: UInt16
    let totalPages: UInt16
    let recitedVerse: VerseKey?

    func makeUIViewController(context: Context) -> ReadingListPagerController {
        ReadingListPagerController(
            store: store,
            loader: loader,
            initialPage: currentPage,
            totalPages: Int(totalPages),
            recitedVerse: recitedVerse
        )
    }

    func updateUIViewController(_ controller: ReadingListPagerController, context: Context) {
        controller.sync(targetPage: currentPage, totalPages: Int(totalPages), recitedVerse: recitedVerse)
    }
}

@MainActor
@Observable
private final class ReadingListPagerCellState {
    var page: UInt16

    init(page: UInt16) {
        self.page = page
    }
}

/// Verse the reader is reciting to the app, shared by the pages of the pager.
@MainActor
@Observable
private final class ReadingListPagerRecitation {
    var verse: VerseKey?

    init(verse: VerseKey?) {
        self.verse = verse
    }
}

private struct ReadingListPagerCellView: View {
    let store: MushafReaderStore
    let loader: ReadingListRowLoader
    let state: ReadingListPagerCellState
    let recitation: ReadingListPagerRecitation

    var body: some View {
        // A new identity for each page: a reused cell must not keep the last page's scroll offset.
        ReadingListSurfaceView(
            store: store,
            loader: loader,
            fixedPage: state.page,
            recitedVerse: recitation.verse
        )
            .id(state.page)
            .environment(\.bayaanLanguage, store.language)
    }
}

private final class ReadingListPagerCell: UICollectionViewCell {
    static let reuseIdentifier = "ReadingListPagerCell"
    private var state: ReadingListPagerCellState?
    private var host: UIHostingController<ReadingListPagerCellView>?

    func configure(
        page: UInt16,
        store: MushafReaderStore,
        loader: ReadingListRowLoader,
        recitation: ReadingListPagerRecitation,
        parent: UIViewController
    ) {
        if let state {
            if state.page != page { state.page = page }
            return
        }
        let state = ReadingListPagerCellState(page: page)
        let host = UIHostingController(
            rootView: ReadingListPagerCellView(
                store: store,
                loader: loader,
                state: state,
                recitation: recitation
            )
        )
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.insetsLayoutMarginsFromSafeArea = false
        host.view.frame = contentView.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.insetsLayoutMarginsFromSafeArea = false
        insetsLayoutMarginsFromSafeArea = false
        parent.addChild(host)
        contentView.addSubview(host.view)
        host.didMove(toParent: parent)
        self.state = state
        self.host = host
    }
}

final class ReadingListPagerController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private let store: MushafReaderStore
    private let loader: ReadingListRowLoader
    private let recitation: ReadingListPagerRecitation
    private var currentPage: UInt16
    private var totalPages: Int
    private var isUserSwiping = false
    private var isRelayingOut = false
    private var laidOutSize: CGSize = .zero
    private let slide = MushafPageSlide()
    private let flowLayout = UICollectionViewFlowLayout()
    private var collectionView: UICollectionView?

    init(
        store: MushafReaderStore,
        loader: ReadingListRowLoader,
        initialPage: UInt16,
        totalPages: Int,
        recitedVerse: VerseKey?
    ) {
        self.store = store
        self.loader = loader
        self.recitation = ReadingListPagerRecitation(verse: recitedVerse)
        self.currentPage = initialPage
        self.totalPages = max(1, totalPages)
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

        flowLayout.scrollDirection = .horizontal
        flowLayout.minimumLineSpacing = 0
        flowLayout.minimumInteritemSpacing = 0
        flowLayout.sectionInset = .zero
        flowLayout.estimatedItemSize = .zero

        let pager = UICollectionView(frame: view.bounds, collectionViewLayout: flowLayout)
        pager.backgroundColor = .clear
        pager.semanticContentAttribute = .forceLeftToRight
        pager.isPagingEnabled = true
        pager.isPrefetchingEnabled = false
        pager.isDirectionalLockEnabled = true
        pager.alwaysBounceHorizontal = true
        pager.showsHorizontalScrollIndicator = false
        pager.showsVerticalScrollIndicator = false
        pager.scrollsToTop = false
        pager.contentInsetAdjustmentBehavior = .never
        pager.insetsLayoutMarginsFromSafeArea = false
        pager.accessibilityIdentifier = "reading_list_pager"
        pager.dataSource = self
        pager.delegate = self
        pager.register(ReadingListPagerCell.self, forCellWithReuseIdentifier: ReadingListPagerCell.reuseIdentifier)
        view.addSubview(pager)
        collectionView = pager
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = view.bounds.size
        guard let collectionView, size.width > 0, size.height > 0, size != laidOutSize else { return }
        isRelayingOut = true
        defer { isRelayingOut = false }
        laidOutSize = size
        flowLayout.itemSize = size
        flowLayout.invalidateLayout()
        collectionView.frame = view.bounds
        collectionView.layoutIfNeeded()
        showPage(currentPage)
    }

    func sync(targetPage: UInt16, totalPages: Int, recitedVerse: VerseKey?) {
        if recitation.verse != recitedVerse { recitation.verse = recitedVerse }
        let total = max(1, totalPages)
        if total != self.totalPages {
            self.totalPages = total
            currentPage = targetPage
            isUserSwiping = false
            isRelayingOut = true
            defer { isRelayingOut = false }
            collectionView?.reloadData()
            collectionView?.layoutIfNeeded()
            showPage(targetPage)
            return
        }
        let isMoving = collectionView?.isDragging == true || collectionView?.isDecelerating == true
        guard targetPage != currentPage, !(isUserSwiping && isMoving) else { return }
        isUserSwiping = false
        let slides = MushafPageTurn.slides(
            isTurn: store.takePageTurn(),
            from: Int(currentPage),
            to: Int(targetPage),
            isOnScreen: viewIfLoaded?.window != nil,
            reduceMotion: UIAccessibility.isReduceMotionEnabled
        )
        currentPage = targetPage
        showPage(targetPage, animated: slides)
    }

    private func showPage(_ page: UInt16, animated: Bool = false) {
        guard let collectionView, laidOutSize.width > 0 else { return }
        let index = ReadingListPaging.pagerIndex(ofPage: page, totalPages: totalPages)
        let target = CGPoint(x: CGFloat(index) * laidOutSize.width, y: 0)
        if animated && abs(collectionView.contentOffset.x - target.x) > 0.5 {
            slide.start(collectionView, to: target) { [weak self] in self?.landSlide() }
        } else {
            slide.stop()
            collectionView.setContentOffset(target, animated: false)
        }
    }

    private func landSlide() {
        guard slide.isRunning else { return }
        showPage(currentPage)
    }

    private func reportVisiblePage(_ scrollView: UIScrollView) {
        guard !isRelayingOut, !slide.isRunning, scrollView.bounds.width > 0 else { return }
        let index = Int((scrollView.contentOffset.x / scrollView.bounds.width).rounded())
        let page = ReadingListPaging.page(atPagerIndex: index, totalPages: totalPages)
        guard page != currentPage || page != store.currentPage else { return }
        currentPage = page
        store.onPageSettled(page)
    }

    // MARK: - UICollectionViewDataSource

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        totalPages
    }

    func collectionView(
        _ collectionView: UICollectionView,
        cellForItemAt indexPath: IndexPath
    ) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: ReadingListPagerCell.reuseIdentifier,
            for: indexPath
        )
        let page = ReadingListPaging.page(atPagerIndex: indexPath.item, totalPages: totalPages)
        (cell as? ReadingListPagerCell)?.configure(
            page: page,
            store: store,
            loader: loader,
            recitation: recitation,
            parent: self
        )
        return cell
    }

    // MARK: - UIScrollViewDelegate

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        slide.stop()
        isUserSwiping = true
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard isUserSwiping else { return }
        reportVisiblePage(scrollView)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { finishSwipe(scrollView) }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        finishSwipe(scrollView)
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        // A finger on the page has taken over: the drag, or the slide's fallback, brings it to rest.
        guard !scrollView.isTracking else { return }
        if slide.isRunning {
            landSlide()
        } else {
            finishSwipe(scrollView)
        }
    }

    private func finishSwipe(_ scrollView: UIScrollView) {
        isUserSwiping = false
        reportVisiblePage(scrollView)
    }
}
#endif
