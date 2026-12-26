import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct ReadingListFlowRow: Identifiable {
    let page: UInt16
    let row: VerseByVerseRowItem

    /// Without the page, which changes for a verse over a page break once the page before is loaded.
    var id: String { row.rowKey }
}

/// One list of the whole mushaf without page breaks (RN `ContinuousListView.tsx`). The pages around the
/// reader are loaded; further ones join at either end while the reader scrolls.
struct ReadingListContinuousScroll<RowContent: View>: View {
    let store: MushafReaderStore
    let loader: ReadingListRowLoader
    /// Verse the reader is reciting to the app; it takes the player's place.
    let recitedVerse: VerseKey?
    let surahJump: ReadingListSurahJump?
    let topPad: CGFloat
    let bottomPad: CGFloat
    let horizontalPad: CGFloat
    let rowContent: (UInt16, VerseByVerseRowItem) -> RowContent

    /// Row at the top of the screen. SwiftUI keeps it in place when pages are added above it.
    @State private var topRowID: String?
    /// Page whose loaded surroundings are listed.
    @State private var anchorPage: UInt16?
    /// Page of a jump whose rows have not loaded yet.
    @State private var pendingPage: UInt16?
    /// Page this list itself has told the reader about.
    @State private var reportedPage: UInt16?
    @State private var positioningUntil = Date.distantPast
    /// The row of the last jump while it must keep its place.
    @State private var pin: ReadingListPin?
    @State private var touch = ReadingListTouch()
    /// Grows with every move to a row, to start looking after its pin.
    @State private var moveCount = 0

    init(
        store: MushafReaderStore,
        loader: ReadingListRowLoader,
        recitedVerse: VerseKey?,
        surahJump: ReadingListSurahJump?,
        topPad: CGFloat,
        bottomPad: CGFloat,
        horizontalPad: CGFloat,
        @ViewBuilder rowContent: @escaping (UInt16, VerseByVerseRowItem) -> RowContent
    ) {
        self.store = store
        self.loader = loader
        self.recitedVerse = recitedVerse
        self.surahJump = surahJump
        self.topPad = topPad
        self.bottomPad = bottomPad
        self.horizontalPad = horizontalPad
        self.rowContent = rowContent
    }

    var body: some View {
        observed(
            list
                .opacity(blockedPage == nil ? 1 : 0)
                .overlay { blockedView }
        )
    }

    /// The page to wait for in place of the list: a jump's page that could not be read, or any page
    /// while nothing is listed.
    private var blockedPage: UInt16? {
        if let pendingPage, loader.state(of: pendingPage) == .failed { return pendingPage }
        return listedPages == nil ? pendingPage ?? store.currentPage : nil
    }

    @ViewBuilder
    private var blockedView: some View {
        if let page = blockedPage {
            ReadingListPendingView(store: store, loader: loader, page: page)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture {
                    store.toggleImmersive()
                }
        }
    }

    /// The pages just before and after the listed ones that could not be read.
    private var failedPageBefore: UInt16? {
        guard let low = listedPages?.lowerBound, low > 1, loader.state(of: low - 1) == .failed else { return nil }
        return low - 1
    }

    private var failedPageAfter: UInt16? {
        guard let high = listedPages?.upperBound, high < store.totalPages, loader.state(of: high + 1) == .failed
        else { return nil }
        return high + 1
    }

    private var list: some View {
        ScrollViewReader { proxy in
            scroll
                .task(id: moveCount) { await holdPin(with: proxy) }
        }
    }

    private var scroll: some View {
        ScrollView(.vertical, showsIndicators: false) {
            // The margin is inside each row: a jump to a row that starts beside the edge also moves the
            // list sideways by that much.
            LazyVStack(spacing: 0) {
                if let page = failedPageBefore {
                    ReadingListPendingView(store: store, loader: loader, page: page)
                        .padding(.horizontal, horizontalPad)
                }
                ForEach(flowRows) { item in
                    rowContent(item.page, item.row)
                        .padding(.horizontal, horizontalPad)
                        .background { pinProbe(for: item.id) }
                }
                if let page = failedPageAfter {
                    ReadingListPendingView(store: store, loader: loader, page: page)
                        .padding(.horizontal, horizontalPad)
                }
            }
            .scrollTargetLayout()
            #if os(iOS)
            .background(alignment: .top) {
                ReadingListTouchProbe(touch: touch).frame(width: 0, height: 0)
            }
            #endif
        }
        .scrollPosition(id: $topRowID, anchor: .top)
        .contentMargins(.top, topPad, for: .scrollContent)
        .contentMargins(.bottom, bottomPad, for: .scrollContent)
        .modifier(ReaderScrollObserver { pin = nil })
        .accessibilityIdentifier("reading_list_scroll")
        .contentShape(Rectangle())
        .onTapGesture {
            store.toggleImmersive()
        }
    }

    /// Ends the pin when it is the reader's finger that moves the list.
    private func letGoIfHeld() -> Bool {
        guard touch.isHeld || touch.wasDragged else { return false }
        pin = nil
        return true
    }

    /// Marks the pinned row, so that its place can be asked for at any time.
    @ViewBuilder
    private func pinProbe(for rowID: String) -> some View {
        #if os(iOS)
        if pin?.rowID == rowID {
            ReadingListRowProbe(rowID: rowID, topPad: topPad, touch: touch)
        }
        #else
        EmptyView()
        #endif
    }

    /// Scrolls to the pinned row until it stands in its place, and goes on looking while the pin lasts.
    /// Rows that join above can push it off the screen, where it is not drawn and cannot tell.
    private func holdPin(with proxy: ScrollViewProxy) async {
        while true {
            // Its place means nothing before the new rows are laid out.
            try? await Task.sleep(for: .milliseconds(50))
            guard !Task.isCancelled, !letGoIfHeld(), var held = pin, Date() < held.until else { return }
            guard held.shouldCorrect(offset: touch.offset(of: held.rowID), at: Date()) else { continue }
            // Another rewayah can number its rows otherwise, and a row that is gone must not become the top one.
            guard flowRows.contains(where: { $0.id == held.rowID }) else { continue }
            pin = held
            // SwiftUI keeps the binding's row in place when rows join, and that can be another one by now.
            topRowID = held.rowID
            proxy.scrollTo(held.rowID, anchor: .top)
        }
    }

    private func observed(_ content: some View) -> some View {
        content
            .onAppear {
                // Coming back from another screen leaves the reader where the list was.
                if topRowID != nil, anchorPage == store.currentPage {
                    loadPages(around: store.currentPage)
                } else {
                    jump(to: store.currentPage)
                }
            }
            .onChange(of: store.currentPage) { _, page in
                guard page != reportedPage else { return }
                jump(to: page)
            }
            .onChange(of: store.searchHighlightNonce) { _, _ in
                jump(to: store.currentPage)
            }
            .onChange(of: store.jumpNonce) { _, _ in
                // Also a jump to the page the list is on.
                jump(to: store.currentPage)
            }
            .onChange(of: surahJump) { _, next in
                guard let next else { return }
                jump(to: next.page)
            }
            .onChange(of: recitation) { old, next in
                // A take that ends leaves the list where it is, unless the player is reciting.
                guard next.isReader || !old.isReader || store.isAudioPlaying else { return }
                follow(next)
            }
            .onChange(of: store.isAudioPlaying) { _, isPlaying in
                // Resumed after the reader scrolled away.
                if isPlaying { follow(recitation) }
            }
            .onChange(of: loader.revision) { _, _ in
                handleLoadedPages()
            }
            .onChange(of: topRowID) { _, rowID in
                reportPage(ofTopRow: rowID)
            }
    }

    private var recitation: ReadingListRecitation {
        ReadingListRecitation(store: store, recitedVerse: recitedVerse)
    }

    private var listedPages: ClosedRange<UInt16>? {
        guard let anchorPage else { return nil }
        return ReadingListPaging.contiguousPages(around: anchorPage, loaded: loader.loadedPages)
    }

    private var flowRows: [ReadingListFlowRow] {
        guard let listedPages else { return [] }
        return ReadingListPaging.flowRows(on: listedPages) { loader.rows(on: $0) }
    }

    // MARK: - Moving to a page or verse

    private func jump(to page: UInt16) {
        pendingPage = page
        reportedPage = nil
        loadPages(around: page)
        finishJumpIfLoaded()
    }

    private func finishJumpIfLoaded() {
        guard let page = pendingPage, loader.isCurrent(page) else { return }
        pendingPage = nil
        anchorPage = page
        let rows = loader.rows(on: page)
        let recitation = recitation
        let startRow = ReadingListTargets.startRowKey(
            page: page,
            rows: rows,
            searchVerse: store.searchHighlightedVerse,
            searchUnitKey: store.searchHighlightedUnitKey,
            surahJump: surahJump,
            recitedBand: recitation.band(rows: rows, store: store),
            followedVerse: recitation.verse
        )
        if let rowKey = startRow {
            moveToRow(rowKey, animated: false)
        }
        if let kept = ReadingListPaging.contiguousPages(around: page, loaded: loader.loadedPages) {
            loader.prune { kept.contains($0) }
        }
    }

    private func moveToRow(_ rowID: ReadingListFlowRow.ID, animated: Bool) {
        positioningUntil = Date().addingTimeInterval(0.6)
        pin = animated
            ? nil
            : ReadingListPin(rowID: rowID, until: Date().addingTimeInterval(ReaderScrollObserver.pinDuration))
        touch.wasDragged = false
        moveCount += 1
        if animated {
            withAnimation(.easeInOut(duration: 0.25)) { topRowID = rowID }
        } else {
            topRowID = rowID
        }
    }

    /// Scrolls to the recited verse when it is listed; for one further away the reader turns the page first.
    private func follow(_ recitation: ReadingListRecitation) {
        guard pendingPage == nil else { return }
        let listed = flowRows
        let rows = listed.map(\.row)
        let band = recitation.band(rows: rows, store: store)
        guard let index = ReadingListTargets.followedRowIndex(in: rows, band: band, verse: recitation.verse)
        else { return }
        let item = listed[index]
        moveToRow(item.id, animated: true)
        if item.page != store.currentPage { settle(on: item.page) }
    }

    private func handleLoadedPages() {
        if pendingPage != nil {
            finishJumpIfLoaded()
            return
        }
        // Pages may have joined above the pinned row. They can go on arriving for longer than one pin lasts.
        let now = Date()
        pin?.rowsChanged(at: now, holdingUntil: now.addingTimeInterval(ReaderScrollObserver.pinDuration))
        // After a change of riwayah the row being read may no longer exist.
        guard let topRowID, !flowRows.contains(where: { $0.id == topRowID }) else { return }
        jump(to: store.currentPage)
    }

    // MARK: - Following the reader

    private func reportPage(ofTopRow rowID: String?) {
        guard pendingPage == nil else { return }
        let page = ReadingListPaging.pageToReport(
            topRowPage: rowID.flatMap { id in flowRows.first { $0.id == id }?.page },
            currentPage: store.currentPage,
            isPositioning: Date() < positioningUntil || pin?.isActive(at: Date()) == true
        )
        guard let page else { return }
        settle(on: page)
    }

    /// Makes `page` the reader's page without moving the list, which is already there.
    private func settle(on page: UInt16) {
        reportedPage = page
        anchorPage = page
        store.onPageSettled(page)
        loadPages(around: page)
    }

    private func loadPages(around page: UInt16) {
        loader.focus(on: page, radius: ReadingListSurfaceView.continuousPageRadius, totalPages: store.totalPages)
    }
}

/// The list's scroll view as UIKit has it: whether the reader is moving it, and where the pinned row is
/// drawn. It adds no gesture, so it cannot get in the way of scrolling.
@MainActor
private final class ReadingListTouch {
    /// A drag has begun since the last jump. It can be over before the list looks again.
    var wasDragged = false

    #if os(iOS)
    weak var scrollView: UIScrollView?
    weak var pinnedRow: ReadingListRowProbe.RowView?

    var isHeld: Bool {
        guard let scrollView else { return false }
        return scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating
    }

    /// How far the row is drawn from its place, `nil` while it is not drawn.
    func offset(of rowID: String) -> CGFloat? {
        guard let scrollView, let row = pinnedRow, row.rowID == rowID, row.window != nil else { return nil }
        // A lazy row that has left the screen can be kept, hidden, at its old place.
        var view: UIView? = row
        while let shown = view {
            if shown.isHidden { return nil }
            view = shown.superview
        }
        return row.convert(row.bounds.origin, to: scrollView).y - scrollView.bounds.minY - row.topPad
    }
    #else
    let isHeld = false

    func offset(of rowID: String) -> CGFloat? { nil }
    #endif
}

#if os(iOS)
/// An empty view in the list's content that finds the scroll view around it.
private struct ReadingListTouchProbe: UIViewRepresentable {
    let touch: ReadingListTouch

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.touch = touch
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        view.touch = touch
    }

    final class ProbeView: UIView {
        weak var touch: ReadingListTouch?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            touch?.scrollView?.panGestureRecognizer.removeTarget(self, action: #selector(dragged))
            guard window != nil else { return }
            var ancestor = superview
            while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
            touch?.scrollView = ancestor as? UIScrollView
            touch?.scrollView?.panGestureRecognizer.addTarget(self, action: #selector(dragged))
        }

        @objc private func dragged(_ pan: UIPanGestureRecognizer) {
            if pan.state == .began { touch?.wasDragged = true }
        }
    }
}

/// An empty view behind the pinned row, as large as the row.
private struct ReadingListRowProbe: UIViewRepresentable {
    let rowID: String
    let topPad: CGFloat
    let touch: ReadingListTouch

    func makeUIView(context: Context) -> RowView {
        let view = RowView()
        view.isUserInteractionEnabled = false
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ view: RowView, context: Context) {
        view.rowID = rowID
        view.topPad = topPad
        touch.pinnedRow = view
    }

    final class RowView: UIView {
        var rowID = ""
        var topPad: CGFloat = 0
    }
}
#endif

/// Tells when the reader takes hold of the list, also while the pinned row is not drawn. Before iOS 18
/// only a drag is told (`ReadingListTouchProbe`); the pin is short there.
private struct ReaderScrollObserver: ViewModifier {
    let onTouch: () -> Void

    static var pinDuration: TimeInterval {
        if #available(iOS 18.0, macOS 15.0, *) { 5 } else { 1.5 }
    }

    init(_ onTouch: @escaping () -> Void) {
        self.onTouch = onTouch
    }

    func body(content: Content) -> some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            content.onScrollPhaseChange { _, phase in
                if phase == .tracking || phase == .interacting { onTouch() }
            }
        } else {
            content
        }
    }
}
