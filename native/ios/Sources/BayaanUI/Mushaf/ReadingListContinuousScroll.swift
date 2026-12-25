import BayaanCoreModels
import SwiftUI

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
                }
                if let page = failedPageAfter {
                    ReadingListPendingView(store: store, loader: loader, page: page)
                        .padding(.horizontal, horizontalPad)
                }
            }
            .scrollTargetLayout()
        }
        .scrollPosition(id: $topRowID, anchor: .top)
        .contentMargins(.top, topPad, for: .scrollContent)
        .contentMargins(.bottom, bottomPad, for: .scrollContent)
        .accessibilityIdentifier("reading_list_scroll")
        .contentShape(Rectangle())
        .onTapGesture {
            store.toggleImmersive()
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
            isPositioning: Date() < positioningUntil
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
