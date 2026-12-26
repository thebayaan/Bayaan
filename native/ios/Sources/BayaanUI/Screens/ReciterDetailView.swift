import BayaanCoreModels
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#endif

// MARK: - Exact 1:1 Reciter Profile (`develop-ref/components/reciter-profile/ReciterProfile.tsx`)

/// 1:1 native SwiftUI port of shipped `ReciterProfile.tsx`:
/// - Phone `ReciterHeader`: flat solid `theme.background` (NO gradient/blur overlay),
///   `ms(48)×ms(48)` `r:ms(12)` squircle avatar beside metadata line, `ms(32) Manrope-ExtraBold` title underneath
/// - Phone `ActionButtons`: full-width `ms(50)` solid `Play all` + 3 equal `ms(44)` outlined buttons (`Shuffle`, `Favorite` `#FFD700`, `Download` with progress ring)
/// - iPad `TabletReciterHero`: circular `240pt`/`200pt` avatar + `34pt` title + pill CTAs, pinned `448pt` column at `width >= 1168pt`
/// - Rust-sorted `RewayatTabBar` (`forceLTR`, Tab 0 = `My Uploads`, Tabs 1..N = Rust `sortReciterRewayatForProfile`)
/// - `UploadsTabContent` with `.fileImporter` audio import + organize/delete/play
/// - Rust `buildSurahListItems` + `SurahItemRowView` (`tableColumns` + `SurahTableHeaderView` at `width >= 720pt`)
/// - Loved-only heart filter toggle, persisted Rust preferences, `?t=<seconds>` deep-link jump support, and URL sharing
public struct ReciterDetailView: View {
    static let viewModePrefKey = "reciterProfileViewMode"
    static let sortOptionPrefKey = "reciterProfileSortOption"
    static let reciterPreferenceKeyPrefix = "reciterPreferences:"
    static let goldStarHex = "#FFD700"
    static let pinnedHeroMinWidth: CGFloat = 1168
    static let tableColumnsMinWidth: CGFloat = 720
    static let expandedHeroMinWidth: CGFloat = 900
    static let pageSpace = "reciterPage"
    static let contentTopId = "reciterContentTop"

    @Environment(\.bayaanTheme) var theme
    @Environment(\.bayaanLanguage) var language
    @Environment(\.bayaanSheetCoordinator) var sheetCoordinator
    @Environment(\.horizontalSizeClass) var sizeClass
    @Environment(\.dismiss) var dismiss

    public let reciter: CatalogReciter
    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenSurahInMushaf: ((UInt16) -> Void)?
    public let initialRewayatId: String?
    public let initialSurahId: UInt16?
    public let initialTimestampSec: Int?
    /// Asked before the surah of a link plays: false when the link was played already, by a page that has
    /// been built anew since.
    let claimsLinkedPlayback: @MainActor () -> Bool
    public let isNotFoundSlug: Bool

    @State var resolvedReciter: CatalogReciter
    @State var sortedRewayat: [CatalogRewayatStream] = []
    /// Tab `0` = My Uploads; Tabs `1...sortedRewayat.count` = Rust-sorted Rewayat streams.
    @State var selectedTabIndex: Int = 1
    /// The rewayah tab shown last, which the header buttons act on while My Uploads is open.
    @State var lastRewayatTabIndex: Int = 1
    @State var isSearchActive: Bool = false
    /// Search left My Uploads and no tab has been chosen since, so closing it goes back there.
    @State var returnsToUploads: Bool = false
    /// The tabs and controls sit at the top of the page because the hero has scrolled away.
    @State var isHeaderPinned: Bool = false
    @State var pinnedHeaderHeight: CGFloat = 0
    @State var swipeTapGuard = ReciterSwipeTapGuard()
    @State var searchText: String = ""
    @State var searchedSurahIds: [UInt16]? = nil
    @State var surahSearchTask: Task<Void, Never>?
    @State var activeSearchCancelToken: (any EngineCancellationToken)?
    @FocusState var isSearchFieldFocused: Bool
    @State var sortOption: SurahBrowseSortOption = .asc
    @State var viewMode: SurahBrowseViewMode = .list
    @State var lovedOnlyFilter: Bool = false
    @State var lovedHeartScale: CGFloat = 1.0
    @State var hasLoadedProfile: Bool = false
    @State var hasHandledInitialDeepLink: Bool = false
    @State var showUploadFileImporter: Bool = false
    @State var uploadImportError: String?
    @State var isImportingUploads: Bool = false
    @State var isPageVisible: Bool = false
    @State var downloadAllResult: ReciterDownloadResult?
    @State var editingUpload: UserAudioUpload?
    @State var deletingUpload: UserAudioUpload?
    /// Delete chosen in the options sheet, confirmed once that sheet has closed.
    @State var pendingDeleteUpload: UserAudioUpload?
    @State var removingDownloadSurah: SurahMeta?
    @State var selectPlaylistTrack: PlaylistTrackItem?
    @State var surahInfoTarget: SurahMeta?
    @State var cachedSurahById: [UInt16: SurahMeta] = [:]
    /// Surahs of the page itself. A search has its own, so that the page under it keeps its place.
    @State var pageList = ReciterSurahList()
    @State var searchList = ReciterSurahList()
    @State var cachedDownloadedSurahIds: Set<UInt16> = []
    @Namespace var tabUnderlineNamespace

    public init(
        reciter: CatalogReciter,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        onOpenSurahInMushaf: ((UInt16) -> Void)? = nil,
        initialRewayatId: String? = nil,
        initialSurahId: UInt16? = nil,
        initialTimestampSec: Int? = nil,
        isNotFoundSlug: Bool = false,
        claimsLinkedPlayback: @escaping @MainActor () -> Bool = { true }
    ) {
        self.reciter = reciter
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.onOpenSurahInMushaf = onOpenSurahInMushaf
        self.initialRewayatId = initialRewayatId
        self.initialSurahId = initialSurahId
        self.initialTimestampSec = initialTimestampSec
        self.isNotFoundSlug = isNotFoundSlug
        self.claimsLinkedPlayback = claimsLinkedPlayback
        self._resolvedReciter = State(initialValue: reciter)
    }

    var isUploadsTab: Bool {
        selectedTabIndex == 0
    }

    var activeRewayat: CatalogRewayatStream? {
        guard !isUploadsTab, !sortedRewayat.isEmpty else { return nil }
        let idx = max(0, min(selectedTabIndex - 1, sortedRewayat.count - 1))
        return sortedRewayat[idx]
    }

    /// The rewayah of Play all, Shuffle and Download: My Uploads leaves it as it was.
    var heroRewayat: CatalogRewayatStream? {
        guard !sortedRewayat.isEmpty else { return nil }
        let index = Self.heroTabIndex(selected: selectedTabIndex, lastRewayat: lastRewayatTabIndex) - 1
        return sortedRewayat[max(0, min(index, sortedRewayat.count - 1))]
    }

    static func heroTabIndex(selected: Int, lastRewayat: Int) -> Int {
        selected > 0 ? selected : lastRewayat
    }

    var reciterDisplayName: String {
        M5Formatting.reciterDisplayName(resolvedReciter, engine: engine, language: language)
    }

    var surahById: [UInt16: SurahMeta] {
        if !cachedSurahById.isEmpty {
            return cachedSurahById
        }
        return Dictionary(uniqueKeysWithValues: engine.surahs().map { ($0.id, $0) })
    }

    var allReciterUploads: [UserAudioUpload] {
        collectionStore.uploads.filter { $0.reciterId == resolvedReciter.id }
    }

    /// The uploads a search lists. The heart filter leaves them all, as in RN.
    var searchedUploads: [UserAudioUpload] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return allReciterUploads }
        return allReciterUploads.filter { upload in
            ReciterUploadText.matches(
                upload,
                query: q,
                displayTitle: uploadDisplayTitle(upload),
                engine: engine
            )
        }
    }

    /// Eligible surah IDs for `heroRewayat` after loved-only filter and, when `searching`, the search
    /// (sorting/Juz layout delegated to Rust!).
    func surahIdsForHeroRewayat(searching: Bool) -> [UInt16] {
        let all = engine.surahs()
        let allowed: Set<UInt16>? = heroRewayat.flatMap { $0.surahList.isEmpty ? nil : Set($0.surahList) }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let heroRewId = heroRewayat?.id

        var matchedIds: [UInt16]
        if searching, !q.isEmpty, let searchedSurahIds {
            matchedIds = searchedSurahIds.filter { sid in
                allowed == nil || allowed?.contains(sid) == true
            }
        } else {
            matchedIds = all.compactMap { surah in
                guard allowed == nil || allowed?.contains(surah.id) == true else { return nil }
                return surah.id
            }
        }

        if lovedOnlyFilter {
            matchedIds = matchedIds.filter { sid in
                collectionStore.isLovedRecitation(
                    surahNumber: sid,
                    reciterId: resolvedReciter.id,
                    rewayatId: heroRewId
                )
            }
        }
        return matchedIds
    }

    private var completedDownloadTaskSignature: Int {
        guard let rew = heroRewayat else { return 0 }
        var count = 0
        for task in downloadExecutor.tasks.values
        where task.state == .completed
            && BayaanDownloadExecutor.matchesSurahTask(task, reciterId: resolvedReciter.id, rewayatId: rew.id)
        {
            count += 1
        }
        return count
    }

    /// State of the Download button. Only a running Download all counts as downloading: a surah picked
    /// on its own shows its progress in its row.
    var activeDownloadStats: (isDownloading: Bool, progress: Double, allDownloaded: Bool) {
        guard let rew = heroRewayat else { return (false, 0, false) }
        if let batch = ReciterDownloadTracker.shared.batches[downloadKey(for: rew)] {
            return (true, batch.progress(in: downloadExecutor.tasks), false)
        }
        let ids = pageList.ids.isEmpty ? surahIdsForHeroRewayat(searching: false) : pageList.ids
        let allDownloaded = !ids.isEmpty && ids.allSatisfy { cachedDownloadedSurahIds.contains($0) }
        return (false, allDownloaded ? 1 : 0, allDownloaded)
    }

    func downloadKey(for rewayat: CatalogRewayatStream) -> ReciterDownloadTracker.Key {
        ReciterDownloadTracker.Key(reciterId: resolvedReciter.id, rewayatId: rewayat.id)
    }

    /// The loved filter only narrows the list, so it keeps its headers. Search results are in
    /// relevance order and have none.
    static func showsJuzHeaders(
        viewMode: SurahBrowseViewMode,
        sort: SurahBrowseSortOption,
        isSearching: Bool
    ) -> Bool {
        viewMode == .list && sort.sortModeKind.showsJuzHeaders && !isSearching
    }

    @MainActor
    func rebuildCachedSurahList() {
        if cachedSurahById.isEmpty {
            cachedSurahById = Dictionary(uniqueKeysWithValues: engine.surahs().map { ($0.id, $0) })
        }
        pageList = surahList(searching: false)
        if isSearchActive { rebuildSearchList() }
    }

    @MainActor
    func rebuildSearchList() {
        searchList = surahList(searching: true)
    }

    @MainActor
    private func surahList(searching: Bool) -> ReciterSurahList {
        let ids = surahIdsForHeroRewayat(searching: searching)
        let isSearching = searching && !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasActiveSearchResults = isSearching && searchedSurahIds != nil
        let showJuz = Self.showsJuzHeaders(viewMode: viewMode, sort: sortOption, isSearching: isSearching)
        let built: BuiltSurahListModel = hasActiveSearchResults
            ? engine.buildSurahListItemsPreservingOrder(
                surahIds: ids,
                isListView: viewMode == .list,
                numColumns: 1,
                juzHeaders: false
            )
            : engine.buildSurahListItems(
                mode: sortOption.sortModeKind,
                surahIdsOverride: ids,
                isListView: viewMode == .list,
                numColumns: 1,
                juzHeaders: showJuz
            )
        let lookup = cachedSurahById
        let orderedSurahs = built.items.flatMap { row -> [SurahMeta] in
            switch row {
            case .juzHeader: return []
            case let .surahRow(rowIds, _, _, _): return rowIds.compactMap { lookup[$0] }
            }
        }
        return ReciterSurahList(ids: ids, built: built, orderedSurahs: orderedSurahs)
    }

    /// Kept in state so that `body` does not look up 114 files on every render.
    @MainActor
    func refreshDownloadedSurahs() {
        guard let rew = heroRewayat else {
            cachedDownloadedSurahIds = []
            return
        }
        cachedDownloadedSurahIds = downloadExecutor.downloadedSurahIds(
            reciterId: resolvedReciter.id,
            rewayatId: rew.id
        )
    }

    public var body: some View {
        Group {
            if isNotFoundSlug && sortedRewayat.isEmpty && resolvedReciter.rewayat.isEmpty {
                reciterNotFoundView
            } else {
                ZStack {
                    GeometryReader { proxy in
                        pageLayout(proxy)
                    }
                    // The page has no text field; the keyboard of the search must not resize it.
                    .ignoresSafeArea(.keyboard)
                    .allowsHitTesting(!isSearchActive)
                    .accessibilityHidden(isSearchActive)

                    // Over the page, which keeps its place meanwhile (`ReciterProfile.tsx`).
                    if isSearchActive {
                        GeometryReader { proxy in
                            searchLayout(proxy)
                        }
                    }
                }
                .modifier(uploadPresentations)
                .modifier(removeDownloadPresentation)
                .modifier(downloadResultPresentation)
            }
        }
        .modifier(
            ReciterNavigationBarModifier(
                title: reciterDisplayName,
                isOpaque: isHeaderPinned || isSearchActive,
                background: theme.background
            )
        )
        .legacyNavigationBar()
        .toolbar {
            #if os(iOS)
            ToolbarItemGroup(placement: .topBarTrailing) {
                toolbarActionButtons
            }
            #else
            ToolbarItemGroup(placement: .automatic) {
                toolbarActionButtons
            }
            #endif
        }
        .fileImporter(
            isPresented: $showUploadFileImporter,
            allowedContentTypes: BayaanUploadMetadataOptions.importContentTypes,
            allowsMultipleSelection: true
        ) { result in
            handleImportedAudioFiles(result)
        }
        .sheet(
            item: Binding(
                get: { sheetCoordinator == nil ? editingUpload : nil },
                set: { if sheetCoordinator == nil { editingUpload = $0 } }
            )
        ) { upload in
            OrganizeRecitationSheetView(
                engine: engine,
                collectionStore: collectionStore,
                upload: upload,
                onSaved: {
                    collectionStore.refreshFromEngine()
                },
                onDeleted: {
                    player.purgeDeletedUploads(
                        uploadIds: [upload.id],
                        filePaths: [collectionStore.uploadsDirectory.appendingPathComponent(upload.localFilename).path]
                    )
                    collectionStore.refreshFromEngine()
                }
            )
        }
        .alert(
            BayaanLocalizedText.t(
                engine,
                "content:errors.title",
                language: language,
                en: "Error",
                ar: "خطأ"
            ),
            isPresented: Binding(
                get: { uploadImportError != nil },
                set: { if !$0 { uploadImportError = nil } }
            )
        ) {
            Button(
                BayaanLocalizedText.t(
                    engine,
                    "common:actions.ok",
                    language: language,
                    en: "OK",
                    ar: "حسنًا"
                ),
                role: .cancel
            ) {
                uploadImportError = nil
            }
        } message: {
            Text(uploadImportError ?? "")
        }
        .task(id: reciter.id) {
            await loadProfileFromRust()
        }
        .onChange(of: searchText) { _, newValue in
            runProfileSurahSearch(newValue)
            rebuildSearchList()
        }
        .onChange(of: searchedSurahIds) { _, _ in
            rebuildSearchList()
        }
        .onChange(of: selectedTabIndex) { _, index in
            if index > 0 { lastRewayatTabIndex = index }
            rebuildCachedSurahList()
            refreshDownloadedSurahs()
        }
        .onChange(of: sortOption) { _, _ in
            rebuildCachedSurahList()
        }
        .onChange(of: viewMode) { _, _ in
            rebuildCachedSurahList()
        }
        .onChange(of: lovedOnlyFilter) { _, _ in
            rebuildCachedSurahList()
        }
        .onChange(of: sortedRewayat) { _, _ in
            rebuildCachedSurahList()
            refreshDownloadedSurahs()
        }
        .onChange(of: collectionStore.lovedTracks) { _, _ in
            if lovedOnlyFilter {
                rebuildCachedSurahList()
            }
        }
        .onChange(of: completedDownloadTaskSignature) { _, _ in
            refreshDownloadedSurahs()
        }
        .onDisappear {
            activeSearchCancelToken?.cancel()
            surahSearchTask?.cancel()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reciter_detail_screen")
    }

    @ViewBuilder
    private var toolbarActionButtons: some View {
        if !(isNotFoundSlug && sortedRewayat.isEmpty && resolvedReciter.rewayat.isEmpty) {
            Button {
                let url = engine.shareReciterUrl(slug: resolvedReciter.slug)
                BayaanAnalytics.track(.shareCreated(url: url))
                M5ShareSheetPresenter.present(items: [url])
            } label: {
                BayaanExtendedIconView(.featherShare, size: BayaanScale.ms(20), color: theme.text)
            }
            .accessibilityLabel(
                BayaanLocalizedText.t(
                    engine,
                    "common:actions.share",
                    language: language,
                    en: "Share",
                    ar: "مشاركة"
                )
            )
            .accessibilityIdentifier("reciter_share_button")

            Button {
                toggleSearch()
            } label: {
                M5FeatherIconView(
                    isSearchActive ? .x : .search,
                    size: BayaanScale.ms(20),
                    color: theme.text
                )
            }
            .accessibilityLabel(searchButtonLabel)
            .accessibilityIdentifier("reciter_search_button")
        }
    }
}
