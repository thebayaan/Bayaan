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
    private static let viewModePrefKey = "reciterProfileViewMode"
    private static let sortOptionPrefKey = "reciterProfileSortOption"
    private static let reciterPreferenceKeyPrefix = "reciterPreferences:"
    private static let goldStarHex = "#FFD700"
    private static let pinnedHeroMinWidth: CGFloat = 1168
    private static let tableColumnsMinWidth: CGFloat = 720
    private static let expandedHeroMinWidth: CGFloat = 900

    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dismiss) private var dismiss

    public let reciter: CatalogReciter
    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenSurahInMushaf: ((UInt16) -> Void)?
    public let initialRewayatId: String?
    public let initialSurahId: UInt16?
    public let initialTimestampSec: Int?
    public let isNotFoundSlug: Bool

    @State private var resolvedReciter: CatalogReciter
    @State private var sortedRewayat: [CatalogRewayatStream] = []
    /// Tab `0` = My Uploads; Tabs `1...sortedRewayat.count` = Rust-sorted Rewayat streams.
    @State private var selectedTabIndex: Int = 1
    @State private var isSearchActive: Bool = false
    @State private var searchText: String = ""
    @State private var searchedSurahIds: [UInt16]? = nil
    @State private var surahSearchTask: Task<Void, Never>?
    @State private var activeSearchCancelToken: (any EngineCancellationToken)?
    @FocusState private var isSearchFieldFocused: Bool
    @State private var sortOption: SurahBrowseSortOption = .asc
    @State private var viewMode: SurahBrowseViewMode = .list
    @State private var lovedOnlyFilter: Bool = false
    @State private var lovedHeartScale: CGFloat = 1.0
    @State private var hasLoadedProfile: Bool = false
    @State private var hasHandledInitialDeepLink: Bool = false
    @State private var showUploadFileImporter: Bool = false
    @State private var uploadImportError: String?
    @State private var editingUpload: UserAudioUpload?
    @State private var cachedSurahById: [UInt16: SurahMeta] = [:]
    @State private var cachedFilteredSurahIds: [UInt16] = []
    @State private var cachedBuiltList: BuiltSurahListModel = BuiltSurahListModel(items: [], stickyIndices: [])
    @State private var cachedOrderedSurahs: [SurahMeta] = []
    @State private var cachedDownloadedSurahIds: Set<UInt16> = []
    @State private var downloadedScanTask: Task<Void, Never>?
    @Namespace private var tabUnderlineNamespace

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
        isNotFoundSlug: Bool = false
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
        self._resolvedReciter = State(initialValue: reciter)
    }

    private var isUploadsTab: Bool {
        selectedTabIndex == 0
    }

    private var activeRewayat: CatalogRewayatStream? {
        guard !isUploadsTab, !sortedRewayat.isEmpty else { return nil }
        let idx = max(0, min(selectedTabIndex - 1, sortedRewayat.count - 1))
        return sortedRewayat[idx]
    }

    private var reciterDisplayName: String {
        M5Formatting.reciterDisplayName(resolvedReciter, engine: engine, language: language)
    }

    private var surahById: [UInt16: SurahMeta] {
        if !cachedSurahById.isEmpty {
            return cachedSurahById
        }
        return Dictionary(uniqueKeysWithValues: engine.surahs().map { ($0.id, $0) })
    }

    private var reciterUploads: [UserAudioUpload] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return collectionStore.uploads.filter { upload in
            guard upload.reciterId == resolvedReciter.id else { return false }
            if lovedOnlyFilter {
                let isLoved = collectionStore.isLovedRecitation(
                    surahNumber: upload.surahId ?? 0,
                    reciterId: resolvedReciter.id,
                    rewayatId: upload.rewayahId,
                    userRecitationId: upload.id
                )
                guard isLoved else { return false }
            }
            guard !q.isEmpty else { return true }
            return upload.title.localizedCaseInsensitiveContains(q)
                || upload.originalFilename.localizedCaseInsensitiveContains(q)
        }
    }

    /// Eligible surah IDs for the active rewayah after search + loved-only filter (sorting/Juz layout delegated to Rust!).
    private var filteredSurahIdsForActiveRewayat: [UInt16] {
        let all = engine.surahs()
        let allowed: Set<UInt16>? = activeRewayat.flatMap { $0.surahList.isEmpty ? nil : Set($0.surahList) }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeRewId = activeRewayat?.id

        var matchedIds: [UInt16]
        if !q.isEmpty, let searchedSurahIds {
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
                    rewayatId: activeRewId
                )
            }
        }
        return matchedIds
    }

    private var completedDownloadTaskSignature: Int {
        guard let rew = activeRewayat else { return 0 }
        var count = 0
        for task in downloadExecutor.tasks.values
        where task.state == .completed
            && BayaanDownloadExecutor.matchesSurahTask(task, reciterId: resolvedReciter.id, rewayatId: rew.id)
        {
            count += 1
        }
        return count
    }

    private var activeDownloadStats: (isDownloading: Bool, progress: Double, allDownloaded: Bool) {
        guard let rew = activeRewayat else { return (false, 0, false) }
        let ids = cachedFilteredSurahIds.isEmpty ? filteredSurahIdsForActiveRewayat : cachedFilteredSurahIds
        guard !ids.isEmpty else { return (false, 0, false) }

        var activeTasks: [DownloadStatusModel] = []
        for task in downloadExecutor.tasks.values
        where (task.state == .downloading || task.state == .pending || task.state == .verifying)
            && BayaanDownloadExecutor.matchesSurahTask(task, reciterId: resolvedReciter.id, rewayatId: rew.id)
        {
            activeTasks.append(task)
        }

        let downloadedCount = ids.reduce(into: 0) { acc, sid in
            if cachedDownloadedSurahIds.contains(sid) {
                acc += 1
            }
        }

        if !activeTasks.isEmpty {
            let totalProgress = activeTasks.reduce(0.0) { $0 + $1.progress }
            let combined = (Double(downloadedCount) + totalProgress) / Double(ids.count)
            return (true, min(1.0, max(0.02, combined)), false)
        }
        return (false, downloadedCount == ids.count ? 1.0 : 0.0, downloadedCount == ids.count)
    }

    @MainActor
    private func rebuildCachedSurahList() {
        if cachedSurahById.isEmpty {
            cachedSurahById = Dictionary(uniqueKeysWithValues: engine.surahs().map { ($0.id, $0) })
        }
        let ids = filteredSurahIdsForActiveRewayat
        cachedFilteredSurahIds = ids

        let isSearching = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasActiveSearchResults = isSearching && searchedSurahIds != nil
        let showJuz = viewMode == .list
            && sortOption.sortModeKind.showsJuzHeaders
            && !isSearching
            && !lovedOnlyFilter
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
        cachedBuiltList = built
        let lookup = cachedSurahById
        cachedOrderedSurahs = built.items.flatMap { row -> [SurahMeta] in
            switch row {
            case .juzHeader: return []
            case let .surahRow(rowIds, _, _, _): return rowIds.compactMap { lookup[$0] }
            }
        }
    }

    /// Scans `Documents` once off `@MainActor` for `{padded3}_{reciterId}[_{rewayatId}].mp3` files
    /// so `body` / `rowStatus` / `activeDownloadStats` never execute 114x FFI + `stat()` calls per render (`D2-23`).
    @MainActor
    private func refreshDownloadedSurahsOffMain() {
        downloadedScanTask?.cancel()
        guard let rew = activeRewayat else {
            cachedDownloadedSurahIds = []
            return
        }
        let docsURL = downloadExecutor.documentsDirectory
        let recId = resolvedReciter.id
        let rewId = rew.id
        downloadedScanTask = Task { @MainActor in
            let found = await Task.detached(priority: .utility) { () -> Set<UInt16> in
                let files = (try? FileManager.default.contentsOfDirectory(atPath: docsURL.path)) ?? []
                let suffix = rewId.isEmpty ? "_\(recId).mp3" : "_\(recId)_\(rewId).mp3"
                var result: Set<UInt16> = []
                for filename in files where filename.hasSuffix(suffix) {
                    let prefixLen = filename.count - suffix.count
                    if prefixLen == 3,
                       let sid = UInt16(filename.prefix(3)),
                       (1...114).contains(sid)
                    {
                        result.insert(sid)
                    }
                }
                return result
            }.value
            guard !Task.isCancelled else { return }
            if resolvedReciter.id == recId && activeRewayat?.id == rewId {
                cachedDownloadedSurahIds = found
            }
        }
    }

    public var body: some View {
        Group {
            if isNotFoundSlug && sortedRewayat.isEmpty && resolvedReciter.rewayat.isEmpty {
                reciterNotFoundView
            } else {
                GeometryReader { proxy in
                    let width = max(320, proxy.size.width)
                    let isTablet = BayaanScale.isTablet || sizeClass == .regular || width >= Self.tableColumnsMinWidth
                    let usesHeroColumn = width >= Self.pinnedHeroMinWidth
                    let tableColumns = width >= Self.tableColumnsMinWidth

                    Group {
                        if usesHeroColumn {
                            HStack(alignment: .top, spacing: 0) {
                                ScrollView(.vertical, showsIndicators: false) {
                                    tabletHeroView(viewportWidth: width, layout: .column)
                                }
                                .frame(width: 448)
                                .background(theme.background)

                                Divider()
                                    .overlay(theme.border.opacity(0.12))

                                ScrollView(.vertical, showsIndicators: false) {
                                    contentColumn(
                                        viewportWidth: max(320, width - 448),
                                        isTablet: true,
                                        tableColumns: tableColumns,
                                        includeHero: false
                                    )
                                }
                                .frame(maxWidth: .infinity)
                                .background(theme.background)
                            }
                        } else {
                            ScrollView(.vertical, showsIndicators: false) {
                                contentColumn(
                                    viewportWidth: width,
                                    isTablet: isTablet,
                                    tableColumns: tableColumns,
                                    includeHero: true
                                )
                            }
                            .background(theme.background.ignoresSafeArea())
                        }
                    }
                    .background(theme.background.ignoresSafeArea())
                }
            }
        }
        #if os(iOS)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        #endif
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
            allowedContentTypes: [.audio, .mp3, .mpeg4Audio, .wav, .aiff],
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
            rebuildCachedSurahList()
        }
        .onChange(of: searchedSurahIds) { _, _ in
            rebuildCachedSurahList()
        }
        .onChange(of: selectedTabIndex) { _, _ in
            rebuildCachedSurahList()
            refreshDownloadedSurahsOffMain()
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
            refreshDownloadedSurahsOffMain()
        }
        .onChange(of: collectionStore.lovedTracks) { _, _ in
            if lovedOnlyFilter {
                rebuildCachedSurahList()
            }
        }
        .onChange(of: completedDownloadTaskSignature) { _, _ in
            refreshDownloadedSurahsOffMain()
        }
        .onDisappear {
            activeSearchCancelToken?.cancel()
            surahSearchTask?.cancel()
            downloadedScanTask?.cancel()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reciter_detail_screen")
    }

    @ViewBuilder
    private var toolbarActionButtons: some View {
        if !(isNotFoundSlug && sortedRewayat.isEmpty && resolvedReciter.rewayat.isEmpty) {
            Button {
                let url = engine.shareReciterUrl(slug: resolvedReciter.slug)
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
                withAnimation(.easeInOut(duration: 0.18)) {
                    isSearchActive.toggle()
                    if isSearchActive {
                        isSearchFieldFocused = true
                    } else {
                        searchText = ""
                        isSearchFieldFocused = false
                    }
                }
            } label: {
                M5FeatherIconView(
                    isSearchActive ? .x : .search,
                    size: BayaanScale.ms(20),
                    color: theme.text
                )
            }
            .accessibilityLabel(
                BayaanLocalizedText.t(
                    engine,
                    "player:reciterProfile.searchPlaceholder",
                    language: language,
                    en: "Search surahs",
                    ar: "ابحث في السور"
                )
            )
            .accessibilityIdentifier("reciter_search_button")
        }
    }

    private var reciterNotFoundView: some View {
        VStack(spacing: BayaanScale.ms(12)) {
            Spacer()
            BayaanExtendedIconView(.profileOutline, size: BayaanScale.ms(48), color: theme.textSecondary)
            Text(
                BayaanLocalizedText.t(
                    engine,
                    "player:reciterProfile.notFound",
                    language: language,
                    en: "Reciter not found",
                    ar: "تعذّر العثور على القارئ"
                )
            )
                .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                .foregroundStyle(theme.text)
            Text(
                BayaanLocalizedText.t(
                    engine,
                    "player:reciterProfile.notFoundHint",
                    language: language,
                    en: "This reciter is not available in the app right now.",
                    ar: "هذا القارئ غير متاح في التطبيق حاليًا."
                )
            )
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
                .foregroundStyle(theme.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                dismiss()
            } label: {
                Text(
                    BayaanLocalizedText.t(
                        engine,
                        "common:actions.back",
                        language: language,
                        en: "Back",
                        ar: "رجوع"
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                    .foregroundStyle(theme.background)
                    .padding(.horizontal, BayaanScale.ms(20))
                    .padding(.vertical, BayaanScale.ms(10))
                    .background(theme.text, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, BayaanScale.ms(8))
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, BayaanScale.ms(32))
        .background(theme.background.ignoresSafeArea())
        .accessibilityIdentifier("reciter_not_found_view")
    }

    private var inlineSearchBar: some View {
        HStack(spacing: BayaanScale.ms(8)) {
            M5FeatherIconView(.search, size: BayaanScale.ms(16), color: theme.textSecondary)
            TextField(
                BayaanLocalizedText.t(
                    engine,
                    "player:reciterProfile.searchPlaceholder",
                    language: language,
                    en: "Search surahs",
                    ar: "ابحث في السور"
                ),
                text: $searchText
            )
            .focused($isSearchFieldFocused)
            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
            .foregroundStyle(theme.text)
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif
            .accessibilityIdentifier("reciter_inline_search_field")

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    M5FeatherIconView(.x, size: BayaanScale.ms(14), color: theme.textSecondary)
                        .frame(width: BayaanScale.ms(24), height: BayaanScale.ms(24))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, BayaanScale.ms(12))
        .frame(height: BayaanScale.ms(40))
        .background(
            theme.text.opacity(0.06),
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
        )
        .padding(.horizontal, BayaanScale.ms(20))
        .padding(.top, BayaanScale.ms(8))
        .padding(.bottom, BayaanScale.ms(4))
    }

    // MARK: - Main Content Column

    @ViewBuilder
    private func contentColumn(
        viewportWidth: CGFloat,
        isTablet: Bool,
        tableColumns: Bool,
        includeHero: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if isSearchActive {
                inlineSearchBar
            }

            if includeHero {
                if isTablet {
                    tabletHeroView(viewportWidth: viewportWidth, layout: .row)
                } else {
                    phoneReciterHeader
                    phoneActionButtons
                        .padding(.horizontal, BayaanScale.ms(20))
                        .padding(.top, BayaanScale.ms(16))
                        .padding(.bottom, BayaanScale.ms(10))
                }
            }

            // RewayatTabBar (`forceLTR`: Tab 0 = My Uploads, Tabs 1..N = Rust-sorted rewayat)
            rewayatTabBar

            // Controls Bar (Asc / Desc / Rev + Loved Heart Filter + Grid/List toggle)
            controlsBar

            if isUploadsTab {
                uploadsTabContent(isTablet: isTablet)
            } else {
                surahContent(viewportWidth: viewportWidth, isTablet: isTablet, tableColumns: tableColumns)
            }
        }
        .padding(.bottom, 112)
    }

    // MARK: - Phone `ReciterHeader` (`ReciterHeader/index.tsx` 1:1 — Flat Solid Background, ZERO Gradient/Blur!)

    private var phoneReciterHeader: some View {
        let metaText = reciterMetaSummary

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: BayaanScale.ms(10)) {
                ReciterPortraitFillView(
                    name: resolvedReciter.name,
                    slug: resolvedReciter.slug,
                    imageUrl: resolvedReciter.imageUrl
                )
                .frame(width: BayaanScale.ms(48), height: BayaanScale.ms(48))
                .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))

                if !metaText.isEmpty {
                    Text(metaText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                }
            }

            Text(reciterDisplayName)
                .font(BayaanFont.ui(size: BayaanScale.ms(32), weight: .heavy, language: language))
                .tracking(BayaanTypographyRegistry.safeTracking(-0.5, for: language))
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.leading)
                .lineLimit(3)
                .padding(.top, BayaanScale.ms(8))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, BayaanScale.ms(20))
        .padding(.top, BayaanScale.ms(8))
        .padding(.bottom, BayaanScale.ms(4))
        .background(theme.background)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("reciter_header")
    }

    private var reciterMetaSummary: String {
        let surahCount = M5Formatting.countUniqueSurahs(for: resolvedReciter)
        let streams = sortedRewayat.isEmpty ? resolvedReciter.rewayat : sortedRewayat
        let rewayatCount = M5Formatting.countUniqueRewayat(in: streams)
        var parts: [String] = []
        if surahCount > 0 {
            parts.append(M5Formatting.surahCountLabel(surahCount, engine: engine, language: language))
        }
        if rewayatCount > 0 {
            parts.append(M5Formatting.rewayatCountLabel(rewayatCount, engine: engine, language: language))
        }
        return parts.joined(separator: " · ")
    }

    /// Exact 1:1 port of `ActionButtons/index.tsx:21-55` `StableLabel`:
    /// stacks hidden sizing copies of every label variant inside a centered `ZStack` so
    /// the slot width stays locked to the longest label and toggling never shifts icons.
    @ViewBuilder
    private func stableActionLabel(labels: [String], active: String) -> some View {
        ZStack {
            ForEach(labels, id: \.self) { candidate in
                Text(candidate)
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .bold, language: language))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .hidden()
                    .accessibilityHidden(true)
            }

            Text(active)
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .bold, language: language))
                .foregroundStyle(theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    // MARK: - Phone `ActionButtons` (`ActionButtons/index.tsx` 1:1)

    private var phoneActionButtons: some View {
        let isFav = collectionStore.favoriteReciterIds.contains(resolvedReciter.id)
        let dlStats = activeDownloadStats
        let playAllLabel = BayaanLocalizedText.t(
            engine,
            "player:reciterProfile.playAll",
            language: language,
            en: "Play all",
            ar: "تشغيل الكل"
        )
        let shuffleLabel = BayaanLocalizedText.t(
            engine,
            "common:actions.shuffle",
            language: language,
            en: "Shuffle",
            ar: "تشغيل عشوائي"
        )
        let favLabel = BayaanLocalizedText.t(
            engine,
            "player:reciterProfile.favorite",
            language: language,
            en: "Favorite",
            ar: "المفضلة"
        )
        let favdLabel = BayaanLocalizedText.t(
            engine,
            "player:reciterProfile.favorited",
            language: language,
            en: "Favorited",
            ar: "في المفضلة"
        )
        let dlLabel = BayaanLocalizedText.t(
            engine,
            "common:actions.download",
            language: language,
            en: "Download",
            ar: "تنزيل"
        )
        let dldLabel = BayaanLocalizedText.t(
            engine,
            "player:reciterProfile.downloaded",
            language: language,
            en: "Downloaded",
            ar: "تم التنزيل"
        )
        let pctValue = engine.formatNumber(Int64((dlStats.progress * 100).rounded()))
        let pctLabel = BayaanLocalizedText.tWith(
            engine,
            "sheets:percent",
            params: [TranslationParam(key: "value", value: pctValue)],
            language: language,
            en: "\(pctValue)%",
            ar: "\(pctValue)٪"
        )

        return VStack(spacing: BayaanScale.ms(8)) {
            // Full-width solid `Play all` button (`h = ms(50), r = ms(12)`)
            Button {
                playAll(shuffled: false)
            } label: {
                HStack(spacing: BayaanScale.ms(8)) {
                    BayaanIconView(.play, size: BayaanScale.ms(15), color: theme.background)
                    Text(playAllLabel)
                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .heavy, language: language))
                        .foregroundStyle(theme.background)
                }
                .frame(maxWidth: .infinity)
                .frame(height: BayaanScale.ms(50))
                .background(
                    theme.text,
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                )
            }
            .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.98))
            .accessibilityIdentifier("reciter_play_all_button")

            // 3 equal outlined secondary buttons (`h = ms(44), r = ms(12)`)
            HStack(spacing: BayaanScale.ms(8)) {
                // 1. Shuffle
                Button {
                    playAll(shuffled: true)
                } label: {
                    HStack(spacing: BayaanScale.ms(5)) {
                        BayaanIconView(.shuffle, size: BayaanScale.ms(15), color: theme.text)
                        Text(shuffleLabel)
                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .bold, language: language))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.horizontal, BayaanScale.ms(8))
                    .frame(maxWidth: .infinity)
                    .frame(height: BayaanScale.ms(44))
                    .overlay(
                        RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                            .strokeBorder(theme.text.opacity(0.16), lineWidth: 1)
                    )
                }
                .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.96))
                .accessibilityIdentifier("reciter_shuffle_button")

                // 2. Favorite (`#FFD700` active star)
                Button {
                    #if os(iOS)
                    BayaanHaptics.impact(.light)
                    #endif
                    collectionStore.toggleFavoriteReciter(resolvedReciter.id)
                } label: {
                    HStack(spacing: BayaanScale.ms(5)) {
                        BayaanExtendedIconView(
                            isFav ? .ioniconsStarFilled : .ioniconsStarOutline,
                            size: BayaanScale.ms(15),
                            color: isFav ? Color(bayaanHex: Self.goldStarHex) : theme.text
                        )
                        stableActionLabel(
                            labels: [favLabel, favdLabel],
                            active: isFav ? favdLabel : favLabel
                        )
                    }
                    .padding(.horizontal, BayaanScale.ms(8))
                    .frame(maxWidth: .infinity)
                    .frame(height: BayaanScale.ms(44))
                    .overlay(
                        RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                            .strokeBorder(theme.text.opacity(0.16), lineWidth: 1)
                    )
                }
                .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.96))
                .accessibilityValue(isFav ? favdLabel : favLabel)
                .accessibilityIdentifier("reciter_favorite_button")

                // 3. Download All (with `M5CircularProgressRing` / `Downloaded` state)
                if !isUploadsTab {
                    Button {
                        handleDownloadAllTap()
                    } label: {
                        HStack(spacing: BayaanScale.ms(5)) {
                            if dlStats.isDownloading {
                                M5CircularProgressRing(
                                    progress: dlStats.progress,
                                    size: BayaanScale.ms(15),
                                    strokeWidth: BayaanScale.ms(1.8),
                                    color: theme.text
                                )
                            } else if dlStats.allDownloaded {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: BayaanScale.ms(16)))
                                    .foregroundStyle(theme.text)
                            } else {
                                BayaanIconView(.download, size: BayaanScale.ms(16), color: theme.text)
                            }

                            stableActionLabel(
                                labels: dlStats.isDownloading
                                    ? [dlLabel, dldLabel, pctLabel]
                                    : [dlLabel, dldLabel],
                                active: dlStats.isDownloading ? pctLabel : (dlStats.allDownloaded ? dldLabel : dlLabel)
                            )
                        }
                        .padding(.horizontal, BayaanScale.ms(8))
                        .frame(maxWidth: .infinity)
                        .frame(height: BayaanScale.ms(44))
                        .overlay(
                            RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                .strokeBorder(theme.text.opacity(0.16), lineWidth: 1)
                        )
                    }
                    .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.96))
                    .accessibilityIdentifier("reciter_download_all_button")
                }
            }
        }
    }

    // MARK: - iPad `TabletReciterHero` (`TabletReciterHero.tsx` 1:1)

    private enum TabletHeroLayoutMode {
        case row
        case column
    }

    private func tabletHeroView(viewportWidth: CGFloat, layout: TabletHeroLayoutMode) -> some View {
        let photoSize: CGFloat = viewportWidth >= Self.expandedHeroMinWidth ? 240 : 200
        let isFav = collectionStore.favoriteReciterIds.contains(resolvedReciter.id)
        let dlStats = activeDownloadStats
        let metaText = reciterMetaSummary

        let avatar = ReciterPortraitFillView(
            name: resolvedReciter.name,
            slug: resolvedReciter.slug,
            imageUrl: resolvedReciter.imageUrl
        )
        .frame(width: photoSize, height: photoSize)
        .clipShape(Circle())
        .overlay(Circle().stroke(theme.text.opacity(0.08), lineWidth: 1))

        let reciterOverlineRaw = BayaanLocalizedText.t(
            engine,
            "common:terms.reciter",
            language: language,
            en: "Reciter",
            ar: "القارئ"
        )
        let reciterOverline = language.isRTL ? reciterOverlineRaw : reciterOverlineRaw.uppercased()
        let tabletPlayAllLabel = BayaanLocalizedText.t(
            engine,
            "player:reciterProfile.playAll",
            language: language,
            en: "Play all",
            ar: "تشغيل الكل"
        )
        let tabletShuffleLabel = BayaanLocalizedText.t(
            engine,
            "common:actions.shuffle",
            language: language,
            en: "Shuffle",
            ar: "تشغيل عشوائي"
        )
        let tabletFavoriteLabel = BayaanLocalizedText.t(
            engine,
            "player:reciterProfile.favorite",
            language: language,
            en: "Favorite",
            ar: "المفضلة"
        )
        let tabletDownloadAllLabel = BayaanLocalizedText.t(
            engine,
            "collection:lovedScreen.downloadAll",
            language: language,
            en: "Download All",
            ar: "تنزيل الكل"
        )

        let details = VStack(alignment: .leading, spacing: 6) {
            Text(reciterOverline)
                .font(BayaanFont.ui(size: 12, weight: .bold, language: language))
                .tracking(BayaanTypographyRegistry.safeTracking(0.8, for: language))
                .foregroundStyle(theme.textSecondary)

            Text(reciterDisplayName)
                .font(BayaanFont.ui(size: 34, weight: .heavy, language: language))
                .tracking(BayaanTypographyRegistry.safeTracking(-0.6, for: language))
                .foregroundStyle(theme.text)
                .lineLimit(2)

            if !metaText.isEmpty {
                Text(metaText)
                    .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
            }

            HStack(spacing: 10) {
                Button {
                    playAll(shuffled: false)
                } label: {
                    HStack(spacing: 8) {
                        BayaanIconView(.play, size: 15, color: theme.background)
                        Text(tabletPlayAllLabel)
                            .font(BayaanFont.ui(size: 15, weight: .bold, language: language))
                            .foregroundStyle(theme.background)
                    }
                    .padding(.horizontal, 22)
                    .frame(minWidth: 140, minHeight: 44)
                    .background(theme.text, in: Capsule())
                }
                .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.96))
                .accessibilityIdentifier("reciter_play_all_button")

                Button {
                    playAll(shuffled: true)
                } label: {
                    HStack(spacing: 8) {
                        BayaanIconView(.shuffle, size: 15, color: theme.text)
                        Text(tabletShuffleLabel)
                            .font(BayaanFont.ui(size: 15, weight: .bold, language: language))
                            .foregroundStyle(theme.text)
                    }
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .background(theme.text.opacity(0.06), in: Capsule())
                    .overlay(Capsule().stroke(theme.text.opacity(0.16), lineWidth: 1))
                }
                .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.96))
                .accessibilityIdentifier("reciter_shuffle_button")

                Button {
                    collectionStore.toggleFavoriteReciter(resolvedReciter.id)
                } label: {
                    BayaanExtendedIconView(
                        isFav ? .ioniconsStarFilled : .ioniconsStarOutline,
                        size: 20,
                        color: isFav ? Color(bayaanHex: Self.goldStarHex) : theme.text
                    )
                    .frame(width: 44, height: 44)
                    .background(theme.text.opacity(0.06), in: Circle())
                    .overlay(Circle().stroke(theme.text.opacity(0.16), lineWidth: 1))
                }
                .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.95))
                .accessibilityLabel(tabletFavoriteLabel)
                .accessibilityIdentifier("reciter_favorite_button")

                if !isUploadsTab {
                    Button {
                        handleDownloadAllTap()
                    } label: {
                        Group {
                            if dlStats.isDownloading {
                                M5CircularProgressRing(
                                    progress: dlStats.progress,
                                    size: 20,
                                    strokeWidth: 2,
                                    color: theme.text
                                )
                            } else if dlStats.allDownloaded {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 21))
                                    .foregroundStyle(theme.text)
                            } else {
                                BayaanIconView(.download, size: 19, color: theme.text)
                            }
                        }
                        .frame(width: 44, height: 44)
                        .background(theme.text.opacity(0.06), in: Circle())
                        .overlay(Circle().stroke(theme.text.opacity(0.16), lineWidth: 1))
                    }
                    .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.95))
                    .accessibilityLabel(tabletDownloadAllLabel)
                    .accessibilityIdentifier("reciter_download_all_button")
                }
            }
            .padding(.top, 10)
        }

        return Group {
            if layout == .column {
                VStack(alignment: .leading, spacing: 20) {
                    avatar
                    details
                }
                .padding(.horizontal, 28)
                .padding(.top, 20)
                .padding(.bottom, 24)
            } else {
                HStack(alignment: .center, spacing: 28) {
                    avatar
                    details
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 24)
                .padding(.top, 14)
                .padding(.bottom, 20)
            }
        }
        .background(theme.background)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reciter_header")
    }

    // MARK: - `RewayatTabBar` (`RewayatTabBar.tsx` 1:1 — `forceLTR`, Tab 0 = My Uploads, Tabs 1..N = Rust-Sorted Rewayat)

    private func localizedRewayatTabTitle(_ rew: CatalogRewayatStream) -> String {
        let fallback = rew.displayName.isEmpty ? rew.rawName : rew.displayName
        let base = M5Formatting.localizedRewayahName(
            slug: rew.slug,
            fallback: fallback,
            engine: engine,
            language: language
        )
        let trimmedRaw = rew.rawStyle.trimmingCharacters(in: .whitespacesAndNewlines)
        let styleLabel: String
        if trimmedRaw.lowercased().hasPrefix("hadr") {
            styleLabel = M5Formatting.localizedRecitationStyleRaw(
                trimmedRaw,
                engine: engine,
                language: language
            )
        } else {
            styleLabel = M5Formatting.localizedRecitationStyle(
                rew.style,
                engine: engine,
                language: language
            )
        }
        return styleLabel.isEmpty ? base : "\(base) · \(styleLabel)"
    }

    private var rewayatTabBar: some View {
        let myUploadsTitle = BayaanLocalizedText.t(
            engine,
            "player:reciterProfile.myUploads",
            language: language,
            en: "My Uploads",
            ar: "تلاواتي"
        )
        let rewayatInfoTitle = BayaanLocalizedText.t(
            engine,
            "sheets:rewayatInfo.title",
            language: language,
            en: "About Rewayat",
            ar: "عن الروايات"
        )
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: BayaanScale.ms(4)) {
                // Index 0: My Uploads tab
                rewayatTabItem(
                    index: 0,
                    title: myUploadsTitle,
                    accessibilityId: "reciter_tab_uploads"
                )

                // Indices 1..N: Rust-sorted Rewayat streams
                ForEach(Array(sortedRewayat.enumerated()), id: \.element.id) { idx, rew in
                    rewayatTabItem(
                        index: idx + 1,
                        title: localizedRewayatTabTitle(rew),
                        accessibilityId: "reciter_tab_\(rew.id)"
                    )
                    .contextMenu {
                        if let sheetCoordinator, !sortedRewayat.isEmpty {
                            Button {
                                sheetCoordinator.present(
                                    .rewayatInfo(
                                        rewayat: sortedRewayat,
                                        selectedId: activeRewayat?.id,
                                        onSelect: { selectedId in
                                            if let matchIdx = sortedRewayat.firstIndex(where: { $0.id == selectedId }) {
                                                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                                    selectedTabIndex = matchIdx + 1
                                                }
                                                persistSelectedRewayatTab(index: matchIdx + 1)
                                            }
                                        }
                                    )
                                )
                            } label: {
                                Label(rewayatInfoTitle, systemImage: "info.circle")
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, BayaanScale.ms(16))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reciter_rewayat_tab_bar")
    }

    private func rewayatTabItem(index: Int, title: String, accessibilityId: String) -> some View {
        let isSelected = selectedTabIndex == index

        return Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                selectedTabIndex = index
            }
            persistSelectedRewayatTab(index: index)
        } label: {
            ZStack {
                Text(title)
                    .font(BayaanFont.ui(
                        size: BayaanScale.ms(13),
                        weight: .bold,
                        language: language
                    ))
                    .lineLimit(1)
                    .hidden()
                    .accessibilityHidden(true)

                Text(title)
                    .font(BayaanFont.ui(
                        size: BayaanScale.ms(13),
                        weight: isSelected ? .bold : .medium,
                        language: language
                    ))
                    .foregroundStyle(isSelected ? theme.text : theme.textSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, BayaanScale.ms(12))
                .padding(.top, BayaanScale.ms(10))
                .padding(.bottom, BayaanScale.ms(12))
                .overlay(alignment: .bottom) {
                    if isSelected {
                        GeometryReader { geo in
                            let targetWidth = max(1, geo.size.width * 0.80)
                            RoundedRectangle(cornerRadius: 0.5, style: .circular)
                                .fill(theme.text)
                                .frame(width: 1, height: BayaanScale.ms(2.5))
                                .scaleEffect(x: targetWidth, y: 1, anchor: .center)
                                .frame(width: targetWidth, height: BayaanScale.ms(2.5))
                                .matchedGeometryEffect(id: "reciterRewayatUnderline", in: tabUnderlineNamespace)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                                .padding(.bottom, max(0, BayaanScale.ms(2) - 0.34))
                        }
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(accessibilityId)
    }

    // MARK: - Controls Bar (`h: ms(40)` — Asc/Desc/Rev text-only + Loved Heart Filter + Grid/List Toggle)

    private var controlsBar: some View {
        HStack(spacing: 0) {
            if !isUploadsTab {
                HStack(spacing: BayaanScale.ms(8)) {
                    ForEach(SurahBrowseSortOption.allCases) { option in
                        let isActive = sortOption == option
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                sortOption = option
                            }
                            persistSortOption(option)
                        } label: {
                            Text(option.localizedLabel(language: language))
                                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                                .foregroundStyle(isActive ? theme.text : theme.textSecondary)
                                .padding(.leading, BayaanScale.ms(4))
                                .padding(.horizontal, BayaanScale.ms(6))
                                .padding(.vertical, BayaanScale.ms(6))
                                .background(
                                    isActive ? theme.text.opacity(0.08) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("reciter_sort_\(option.rawValue)")
                    }
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 0) {
                // Loved-only Heart Filter Toggle (outline when inactive, filled red when active)
                Button {
                    #if os(iOS)
                    BayaanHaptics.impact(.light)
                    #endif
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.55)) {
                        lovedOnlyFilter.toggle()
                        lovedHeartScale = 1.2
                    }
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 140_000_000)
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.7)) {
                            lovedHeartScale = 1.0
                        }
                    }
                } label: {
                    BayaanIconView(
                        .heart,
                        size: BayaanScale.ms(22),
                        color: lovedOnlyFilter ? theme.error : theme.textSecondary,
                        filled: lovedOnlyFilter
                    )
                    .scaleEffect(lovedHeartScale)
                    .padding(.horizontal, BayaanScale.ms(6))
                    .padding(.vertical, BayaanScale.ms(6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, BayaanScale.ms(4))
                .padding(.trailing, BayaanScale.ms(15))
                .accessibilityLabel(
                    BayaanLocalizedText.t(
                        engine,
                        "collection:collectionScreen.loved",
                        language: language,
                        en: "Loved",
                        ar: "المحبّبة"
                    )
                )
                .accessibilityValue(
                    lovedOnlyFilter
                        ? (language == .ar ? "مفعّل" : "On")
                        : (language == .ar ? "متوقف" : "Off")
                )
                .accessibilityIdentifier("reciter_loved_filter_button")

                // Card / List View Mode Toggle (`ms(16)` flush with `ms(16)` trailing margin matching `ReciterProfile.tsx:1456`)
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        let next: SurahBrowseViewMode = (viewMode == .card) ? .list : .card
                        viewMode = next
                        persistViewMode(next)
                    }
                } label: {
                    M5FeatherIconView(
                        viewMode == .card ? .list : .grid,
                        size: BayaanScale.ms(16),
                        color: theme.text
                    )
                    .padding(.vertical, BayaanScale.ms(6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    viewMode == .card
                        ? (language == .ar ? "التبديل إلى عرض القائمة" : "Switch to list view")
                        : (language == .ar ? "التبديل إلى عرض البطاقات" : "Switch to card grid")
                )
                .accessibilityIdentifier("reciter_view_mode_toggle")
            }
        }
        .frame(height: BayaanScale.ms(40))
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.vertical, BayaanScale.ms(2))
    }

    // MARK: - Surah Content (Rust `buildSurahListItems` + `SurahItemRowView` / `SurahGridCardView`)

    @ViewBuilder
    private func surahContent(viewportWidth: CGFloat, isTablet: Bool, tableColumns: Bool) -> some View {
        let ids = cachedFilteredSurahIds
        let lookup = cachedSurahById
        let built = cachedBuiltList
        let orderedSurahs = cachedOrderedSurahs

        if ids.isEmpty {
            VStack(spacing: BayaanScale.ms(8)) {
                M5FeatherIconView(
                    lovedOnlyFilter ? .heart : .search,
                    size: BayaanScale.ms(32),
                    color: theme.textSecondary.opacity(0.28)
                )
                Text(
                    lovedOnlyFilter
                        ? BayaanLocalizedText.t(
                            engine,
                            "collection:collectionScreen.empty.loved",
                            language: language,
                            en: "No loved surahs yet",
                            ar: "لا توجد سور محبّبة بعد"
                        )
                        : BayaanLocalizedText.t(
                            engine,
                            "player:reciterProfile.noSurahsFound",
                            language: language,
                            en: "No surahs found",
                            ar: "لم يُعثر على سور"
                        )
                )
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                .foregroundStyle(theme.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, BayaanScale.ms(56))
        } else if viewMode == .card {
            let cols: [GridItem] = isTablet
                ? [GridItem(.adaptive(minimum: BayaanScale.ms(150)), spacing: BayaanScale.ms(12))]
                : [
                    GridItem(.flexible(), spacing: BayaanScale.ms(12)),
                    GridItem(.flexible(), spacing: BayaanScale.ms(12)),
                ]

            LazyVGrid(columns: cols, spacing: BayaanScale.ms(12)) {
                ForEach(orderedSurahs) { surah in
                    let status = rowStatus(for: surah)
                    SurahGridCardView(
                        surah: surah,
                        theme: theme,
                        language: language,
                        engine: engine,
                        isCurrentTrack: status.isCurrentTrack,
                        isPlaying: status.isPlaying,
                        isLoved: status.isLoved,
                        isDownloaded: status.isDownloaded,
                        isDownloading: status.isDownloading,
                        downloadProgress: status.downloadProgress,
                        onTap: { playSurah(surah, orderedSurahs: orderedSurahs) },
                        onPlayAudio: { playSurah(surah, orderedSurahs: orderedSurahs) }
                    )
                }
            }
            .padding(.horizontal, BayaanScale.ms(16))
        } else {
            if tableColumns {
                SurahTableHeaderView(horizontalInset: 18)
            }

            LazyVStack(alignment: .leading, spacing: BayaanScale.ms(4)) {
                ForEach(built.items) { row in
                    switch row {
                    case let .juzHeader(juz, _, labelEn, labelAr, _):
                        let headerLabel = M5Formatting.juzLabel(
                            juz: juz,
                            labelEn: labelEn,
                            labelAr: labelAr,
                            language: language
                        )
                        Text(language == .ar ? headerLabel : headerLabel.uppercased())
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                            .tracking(BayaanTypographyRegistry.safeTracking(0.8, for: language))
                            .foregroundStyle(theme.textSecondary)
                            .padding(.horizontal, BayaanScale.ms(16))
                            .padding(.top, BayaanScale.ms(14))
                            .padding(.bottom, BayaanScale.ms(6))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(theme.background)
                            .accessibilityIdentifier("reciter_juz_header_\(juz)")

                    case let .surahRow(rowIds, _, _, _):
                        ForEach(rowIds, id: \.self) { sid in
                            if let surah = lookup[sid] {
                                surahRowView(surah, orderedSurahs: orderedSurahs, tableColumns: tableColumns)
                            }
                        }
                    }
                }
            }
        }
    }

    private struct SurahRowStatus {
        let isCurrentTrack: Bool
        let isPlaying: Bool
        let isLoved: Bool
        let isDownloaded: Bool
        let isDownloading: Bool
        let downloadProgress: Double
    }

    private func rowStatus(for surah: SurahMeta) -> SurahRowStatus {
        let rew = activeRewayat
        let rewayahId = rew?.id ?? "hafs"
        let isDownloaded = cachedDownloadedSurahIds.contains(surah.id)
        let activeTask = downloadExecutor.tasks.values.first {
            ($0.state == .downloading || $0.state == .pending || $0.state == .verifying)
                && BayaanDownloadExecutor.matchesSurahTask(
                    $0,
                    reciterId: resolvedReciter.id,
                    rewayatId: rew?.id,
                    surah: surah.id
                )
        }
        let activeTrack = player.currentTrackSummary
        let isCurrent: Bool = {
            guard let activeTrack, activeTrack.source == .main else { return false }
            if activeTrack.id == "\(resolvedReciter.id)-\(rewayahId)-\(surah.id)" {
                return true
            }
            guard activeTrack.surah == surah.id,
                  activeTrack.reciterId == resolvedReciter.id
            else { return false }
            if let activeRw = activeTrack.rewayahId, !activeRw.isEmpty, let rew {
                return activeRw == rew.id
            }
            return rew == nil || (activeTrack.rewayahId ?? "").isEmpty
        }()
        let isLoved = collectionStore.isLovedRecitation(
            surahNumber: surah.id,
            reciterId: resolvedReciter.id,
            rewayatId: rew?.id
        )
        return SurahRowStatus(
            isCurrentTrack: isCurrent,
            isPlaying: isCurrent && player.isActivelyPlaying,
            isLoved: isLoved,
            isDownloaded: isDownloaded,
            isDownloading: activeTask != nil,
            downloadProgress: activeTask?.progress ?? 0
        )
    }

    private func surahRowView(
        _ surah: SurahMeta,
        orderedSurahs: [SurahMeta],
        tableColumns: Bool
    ) -> some View {
        let status = rowStatus(for: surah)
        let rew = activeRewayat

        return SurahItemRowView(
            surah: surah,
            engine: engine,
            isCurrentTrack: status.isCurrentTrack,
            isPlaying: status.isPlaying,
            isLoved: status.isLoved,
            isDownloaded: status.isDownloaded,
            isDownloading: status.isDownloading,
            downloadProgress: status.downloadProgress,
            tableColumns: tableColumns,
            horizontalInset: tableColumns ? 18 : BayaanScale.ms(12),
            accessibilityIdPrefix: "reciter_surah_row",
            onPress: { playSurah(surah, orderedSurahs: orderedSurahs) },
            onLongPress: { onOpenSurahInMushaf?(surah.id) }
        ) {
            Button {
                playSurah(surah, orderedSurahs: orderedSurahs)
            } label: {
                Label(
                    BayaanLocalizedText.t(
                        engine,
                        "sheets:options.playNow",
                        language: language,
                        en: "Play Now",
                        ar: "تشغيل الآن"
                    ),
                    systemImage: "play.fill"
                )
            }

            if let onOpenSurahInMushaf {
                Button {
                    onOpenSurahInMushaf(surah.id)
                } label: {
                    Label(
                        BayaanLocalizedText.t(
                            engine,
                            "sheets:whichAyah.openMushaf",
                            language: language,
                            en: "Open in mushaf",
                            ar: "افتح في المصحف"
                        ),
                        systemImage: "book.pages"
                    )
                }
            }

            if let rew {
                Button {
                    _ = collectionStore.toggleLovedRecitation(
                        surahNumber: surah.id,
                        reciterId: resolvedReciter.id,
                        rewayatId: rew.id
                    )
                } label: {
                    Label(
                        status.isLoved
                            ? BayaanLocalizedText.t(
                                engine,
                                "sheets:options.removeFromLoved",
                                language: language,
                                en: "Remove from Loved",
                                ar: "إزالة من المحبّبة"
                            )
                            : BayaanLocalizedText.t(
                                engine,
                                "sheets:options.addToLoved",
                                language: language,
                                en: "Add to Loved",
                                ar: "إضافة إلى المحبّبة"
                            ),
                        systemImage: status.isLoved ? "heart.slash" : "heart"
                    )
                }

                if status.isDownloaded {
                    Button(role: .destructive) {
                        _ = collectionStore.deleteDownloadedSurah(
                            reciterId: resolvedReciter.id,
                            rewayatId: rew.id,
                            surahNumber: surah.id
                        )
                        cachedDownloadedSurahIds.remove(surah.id)
                        downloadExecutor.refreshTasksFromEngine()
                        refreshDownloadedSurahsOffMain()
                    } label: {
                        Label(
                            BayaanLocalizedText.t(
                                engine,
                                "sheets:downloadOptions.removeTitle",
                                language: language,
                                en: "Remove Download",
                                ar: "حذف التنزيل"
                            ),
                            systemImage: "trash"
                        )
                    }
                } else {
                    Button {
                        _ = try? downloadExecutor.downloadSurah(
                            serverUrl: rew.serverUrl,
                            reciterId: resolvedReciter.id,
                            rewayatId: rew.id,
                            surah: surah.id
                        )
                    } label: {
                        Label(
                            BayaanLocalizedText.t(
                                engine,
                                "common:actions.download",
                                language: language,
                                en: "Download",
                                ar: "تنزيل"
                            ),
                            systemImage: "arrow.down.circle"
                        )
                    }
                }

                Button {
                    let url = engine.shareRecitationUrl(
                        reciterSlug: resolvedReciter.slug,
                        surahNum: surah.id,
                        rewayahId: rew.id,
                        timestampSec: nil
                    )
                    M5ShareSheetPresenter.present(items: [url])
                } label: {
                    Label(
                        BayaanLocalizedText.t(
                            engine,
                            "common:actions.share",
                            language: language,
                            en: "Share",
                            ar: "مشاركة"
                        ),
                        systemImage: "square.and.arrow.up"
                    )
                }
            }
        }
    }

    // MARK: - Tab 0: `UploadsTabContent` (`UploadsTabContent.tsx` 1:1)

    @ViewBuilder
    private func uploadsTabContent(isTablet: Bool) -> some View {
        let uploads = reciterUploads

        VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
            // `Add Recitation` Button
            Button {
                showUploadFileImporter = true
            } label: {
                HStack(spacing: BayaanScale.ms(8)) {
                    M5FeatherIconView(.plus, size: BayaanScale.ms(16), color: theme.text)
                    Text(
                        BayaanLocalizedText.t(
                            engine,
                            "player:uploads.addRecitation",
                            language: language,
                            en: "Add Recitation",
                            ar: "إضافة تلاوة"
                        )
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                }
                .frame(maxWidth: .infinity)
                .frame(height: BayaanScale.ms(44))
                .background(
                    theme.text.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                        .stroke(theme.text.opacity(0.10), lineWidth: 1)
                )
            }
            .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.98))
            .padding(.horizontal, BayaanScale.ms(16))
            .accessibilityIdentifier("reciter_uploads_add_button")

            if uploads.isEmpty {
                VStack(spacing: BayaanScale.ms(8)) {
                    M5FeatherIconView(.music, size: BayaanScale.ms(32), color: theme.textSecondary.opacity(0.30))
                    Text(
                        BayaanLocalizedText.t(
                            engine,
                            "player:uploads.emptyTitle",
                            language: language,
                            en: "No uploads yet",
                            ar: "لا توجد تلاوات مرفوعة بعد"
                        )
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                        .foregroundStyle(theme.textSecondary)
                    Text(
                        BayaanLocalizedText.t(
                            engine,
                            "player:uploads.emptySubtitle",
                            language: language,
                            en: "Upload recitations to see them here",
                            ar: "ارفع تلاواتك لتظهر هنا"
                        )
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                        .foregroundStyle(theme.textSecondary.opacity(0.7))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, BayaanScale.ms(28))
                .padding(.vertical, BayaanScale.ms(48))
                .accessibilityIdentifier("reciter_uploads_empty")
            } else if viewMode == .card {
                let cols: [GridItem] = isTablet
                    ? [GridItem(.adaptive(minimum: BayaanScale.ms(150)), spacing: BayaanScale.ms(12))]
                    : [
                        GridItem(.flexible(), spacing: BayaanScale.ms(12)),
                        GridItem(.flexible(), spacing: BayaanScale.ms(12)),
                    ]
                LazyVGrid(columns: cols, spacing: BayaanScale.ms(12)) {
                    ForEach(uploads) { upload in
                        uploadCardTile(upload, allUploads: uploads)
                    }
                }
                .padding(.horizontal, BayaanScale.ms(16))
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(uploads) { upload in
                        uploadListRow(upload, allUploads: uploads)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reciter_uploads_tab_content")
    }

    private func uploadListRow(_ upload: UserAudioUpload, allUploads: [UserAudioUpload]) -> some View {
        let isCurrent = player.playbackState.currentTrack?.id == "upload-\(upload.id)"
        let isLoved = collectionStore.isLovedRecitation(
            surahNumber: upload.surahId ?? 0,
            reciterId: resolvedReciter.id,
            rewayatId: upload.rewayahId,
            userRecitationId: upload.id
        )
        let durationLabel = M5Formatting.formatUploadDuration(ms: upload.durationMs)

        return HStack(spacing: BayaanScale.ms(12)) {
            ZStack {
                RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                    .fill(theme.text.opacity(0.08))
                M5FeatherIconView(.music, size: BayaanScale.ms(18), color: theme.text)
            }
            .frame(width: BayaanScale.ms(40), height: BayaanScale.ms(40))

            VStack(alignment: .leading, spacing: BayaanScale.ms(3)) {
                HStack(spacing: BayaanScale.ms(6)) {
                    Text(upload.title)
                        .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .bold, language: language))
                        .foregroundStyle(isCurrent ? theme.readableAccent() : theme.text)
                        .lineLimit(1)

                    if isLoved {
                        M5FeatherIconView(.heart, size: BayaanScale.ms(12), color: theme.text, filled: true)
                    }
                }

                // Tag pills: verse range, recording type, category, duration
                HStack(spacing: BayaanScale.ms(5)) {
                    if let s = upload.surahId, let start = upload.startAyah {
                        let endPart = upload.endAyah.map { "-\($0)" } ?? ""
                        uploadTagPill("\(s):\(start)\(endPart)")
                    }
                    if let recType = upload.recordingType {
                        uploadTagPill(
                            recType == .salah
                                ? BayaanLocalizedText.t(
                                    engine,
                                    "player:uploads.recordingType.salah",
                                    language: language,
                                    en: "Salah",
                                    ar: "صلاة"
                                )
                                : BayaanLocalizedText.t(
                                    engine,
                                    "player:uploads.recordingType.studio",
                                    language: language,
                                    en: "Studio",
                                    ar: "استوديو"
                                )
                        )
                    }
                    if let cat = upload.category {
                        let catAr: String = {
                            switch cat.rawValue.lowercased() {
                            case "dua": return "دعاء"
                            case "lecture": return "محاضرة"
                            case "tafsir": return "تفسير"
                            default: return "أخرى"
                            }
                        }()
                        uploadTagPill(
                            BayaanLocalizedText.t(
                                engine,
                                "sheets:uploads.categories.\(cat.rawValue.lowercased())",
                                language: language,
                                en: cat.rawValue.capitalized,
                                ar: catAr
                            )
                        )
                    }
                    if let durationLabel {
                        Text(durationLabel)
                            .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isCurrent {
                PlayerNowPlayingIndicator(isPlaying: player.isActivelyPlaying, surahId: Int(upload.surahId ?? 1))
            } else {
                Menu {
                    Button {
                        playUpload(upload, in: allUploads)
                    } label: {
                        Label(
                            BayaanLocalizedText.t(
                                engine,
                                "common:actions.play",
                                language: language,
                                en: "Play",
                                ar: "تشغيل"
                            ),
                            systemImage: "play.fill"
                        )
                    }
                    Button {
                        presentOrganizeUpload(upload)
                    } label: {
                        Label(
                            BayaanLocalizedText.t(
                                engine,
                                "sheets:options.editDetails",
                                language: language,
                                en: "Edit Details",
                                ar: "تعديل التفاصيل"
                            ),
                            systemImage: "slider.horizontal.3"
                        )
                    }
                    Button {
                        _ = collectionStore.toggleLovedRecitation(
                            surahNumber: upload.surahId ?? 0,
                            reciterId: resolvedReciter.id,
                            rewayatId: upload.rewayahId,
                            userRecitationId: upload.id
                        )
                    } label: {
                        Label(
                            isLoved
                                ? BayaanLocalizedText.t(
                                    engine,
                                    "sheets:options.removeFromLoved",
                                    language: language,
                                    en: "Remove from Loved",
                                    ar: "إزالة من المحبّبة"
                                )
                                : BayaanLocalizedText.t(
                                    engine,
                                    "sheets:options.addToLoved",
                                    language: language,
                                    en: "Add to Loved",
                                    ar: "إضافة إلى المحبّبة"
                                ),
                            systemImage: isLoved ? "heart.slash" : "heart"
                        )
                    }
                    Button(role: .destructive) {
                        let filePath = collectionStore.uploadsDirectory.appendingPathComponent(upload.localFilename).path
                        _ = try? engine.deleteUserUploadsCascade(uploadIds: [upload.id])
                        player.purgeDeletedUploads(uploadIds: [upload.id], filePaths: [filePath])
                        collectionStore.refreshFromEngine()
                    } label: {
                        Label(
                            BayaanLocalizedText.t(
                                engine,
                                "common:actions.delete",
                                language: language,
                                en: "Delete",
                                ar: "حذف"
                            ),
                            systemImage: "trash"
                        )
                    }
                } label: {
                    M5FeatherIconView(.moreHorizontal, size: BayaanScale.ms(18), color: theme.text)
                        .frame(width: BayaanScale.ms(34), height: BayaanScale.ms(34))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.vertical, BayaanScale.ms(10))
        .contentShape(Rectangle())
        .onTapGesture {
            playUpload(upload, in: allUploads)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reciter_upload_row_\(upload.id)")
    }

    private func uploadCardTile(_ upload: UserAudioUpload, allUploads: [UserAudioUpload]) -> some View {
        let palette = SurahMeshPalettes.palette(forKey: upload.id)
        return Button {
            playUpload(upload, in: allUploads)
        } label: {
            ZStack {
                SurahGradientMesh(palette: palette, isDark: theme.isDarkMode)
                VStack(spacing: BayaanScale.ms(6)) {
                    M5FeatherIconView(.music, size: BayaanScale.ms(22), color: theme.text)
                    Text(upload.title)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .bold, language: language))
                        .foregroundStyle(theme.text)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    if let dur = M5Formatting.formatUploadDuration(ms: upload.durationMs) {
                        Text(dur)
                            .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)
                    }
                }
                .padding(BayaanScale.ms(12))
            }
            .frame(height: BayaanScale.ms(116))
            .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(18), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: BayaanScale.ms(18), style: .continuous)
                    .stroke(theme.text.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.96))
        .accessibilityIdentifier("reciter_upload_card_\(upload.id)")
    }

    private func uploadTagPill(_ text: String) -> some View {
        Text(text)
            .font(BayaanFont.ui(size: BayaanScale.ms(9.5), weight: .semibold, language: language))
            .foregroundStyle(theme.textSecondary)
            .padding(.horizontal, BayaanScale.ms(6))
            .padding(.vertical, BayaanScale.ms(2))
            .background(
                theme.text.opacity(0.06),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(5), style: .continuous)
            )
    }

    // MARK: - Rust Profile Hydration, Off-Main Surah Search & Deep-Link `?t=<seconds>` Jump

    private func runProfileSurahSearch(_ raw: String) {
        activeSearchCancelToken?.cancel()
        surahSearchTask?.cancel()
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchedSurahIds = nil
            return
        }
        let eng = engine
        let token = eng.createCancellationToken()
        activeSearchCancelToken = token
        surahSearchTask = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: 120_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled, !token.isCancelled else { return }
            let ids: [UInt16]? = await Task.detached(priority: .userInitiated) {
                guard !Task.isCancelled, !token.isCancelled else { return nil }
                do {
                    let ranked = try eng.searchSurahs(query: trimmed, limit: nil, cancel: token)
                    return ranked.map(\.surahId)
                } catch BayaanError.cancelled {
                    return nil
                } catch {
                    return nil
                }
            }.value
            guard !Task.isCancelled, !token.isCancelled, let ids else { return }
            self.searchedSurahIds = ids
        }
    }

    /// Resolves a `?rewayah=<uuid_or_slug>` parameter or saved preference against `sortedRewayat`
    /// using exact ID, case-insensitive slug/`RewayahId`, and Rust canonical `resolveRewayatInput`.
    public static func findRewayatIndex(
        matching target: String,
        in streams: [CatalogRewayatStream],
        preferringSurah surahId: UInt16? = nil,
        engine: any BayaanEngineProtocol
    ) -> Int? {
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. Exact catalog stream UUID match
        if let exact = streams.firstIndex(where: { $0.id == trimmed }) {
            return exact
        }

        // Helper to prefer a stream containing `surahId` when multiple styles share the same rewayah
        func pickBest(_ matchingIndices: [Int]) -> Int? {
            guard !matchingIndices.isEmpty else { return nil }
            if let surahId,
               let withSurah = matchingIndices.first(where: {
                   let list = streams[$0].surahList
                   return list.isEmpty || list.contains(surahId)
               }) {
                return withSurah
            }
            return matchingIndices.first
        }

        // 2. Direct slug or Mushaf RewayahId match
        let lower = trimmed.lowercased()
        let directMatches = streams.indices.filter { idx in
            let rew = streams[idx]
            return rew.slug.lowercased() == lower
                || rew.mushafRewayah?.rawValue.lowercased() == lower
        }
        if let chosen = pickBest(directMatches) {
            return chosen
        }

        // 3. Canonical Rust registry resolution (`warsh`, `hafs`, `qalun`, aliases, raw API names)
        if let canonical = engine.resolveRewayatInput(rawOrSlug: trimmed) {
            let canonicalMatches = streams.indices.filter { idx in
                let rew = streams[idx]
                if rew.slug.caseInsensitiveCompare(canonical.slug) == .orderedSame
                    || rew.slug.caseInsensitiveCompare(canonical.rewayatId) == .orderedSame {
                    return true
                }
                if let cid = canonical.canonicalRewayahId,
                   rew.mushafRewayah?.rawValue.caseInsensitiveCompare(cid) == .orderedSame {
                    return true
                }
                if let mushaf = canonical.mushafRewayah, rew.mushafRewayah == mushaf {
                    return true
                }
                if engine.resolveRewayatInput(rawOrSlug: rew.rawName)?.rewayatId == canonical.rewayatId {
                    return true
                }
                if engine.resolveRewayatInput(rawOrSlug: rew.slug)?.rewayatId == canonical.rewayatId {
                    return true
                }
                return false
            }
            if let chosen = pickBest(canonicalMatches) {
                return chosen
            }
        }

        return nil
    }

    /// Computes the initial selected tab index (`0` = Uploads, `1...N` = `sortedRewayat`) honoring
    /// `?rewayah=<uuid_or_slug>`, overriding saved `"uploads"` preference during recitation deep links.
    public static func resolveInitialTabIndex(
        sortedRewayat: [CatalogRewayatStream],
        initialRewayatId: String?,
        deepLinkSurahId: UInt16?,
        savedPreference: String?,
        engine: any BayaanEngineProtocol
    ) -> Int {
        if let targetRew = initialRewayatId,
           let idx = findRewayatIndex(
               matching: targetRew,
               in: sortedRewayat,
               preferringSurah: deepLinkSurahId,
               engine: engine
           ) {
            return idx + 1
        }
        if let targetSurahId = deepLinkSurahId {
            // Deep-link recitation playback must never stay on `"uploads"` (tab 0) when streams exist.
            if let savedPref = savedPreference,
               savedPref != "uploads",
               let idx = findRewayatIndex(
                   matching: savedPref,
                   in: sortedRewayat,
                   preferringSurah: targetSurahId,
                   engine: engine
               ) {
                return idx + 1
            }
            if !sortedRewayat.isEmpty {
                let matchingIdx = sortedRewayat.firstIndex(where: {
                    $0.surahList.isEmpty || $0.surahList.contains(targetSurahId)
                }) ?? 0
                return matchingIdx + 1
            }
            return 0
        }
        if let savedPref = savedPreference {
            if savedPref == "uploads" {
                return 0
            }
            if let idx = findRewayatIndex(matching: savedPref, in: sortedRewayat, engine: engine) {
                return idx + 1
            }
            return sortedRewayat.isEmpty ? 0 : 1
        }
        return sortedRewayat.isEmpty ? 0 : 1
    }

    private func loadProfileFromRust() async {
        let eng = engine
        let rid = reciter.id
        let slug = reciter.slug
        let loaded = await Task.detached(priority: .userInitiated) { () -> (CatalogReciter?, [CatalogRewayatStream]) in
            let fresh = (try? eng.reciter(id: rid)) ?? (try? eng.reciterBySlug(slug: slug))
            let targetId = fresh?.id ?? rid
            let sorted = (try? eng.sortReciterRewayatForProfile(reciterId: targetId)) ?? (fresh?.rewayat ?? [])
            return (fresh, sorted)
        }.value

        guard !Task.isCancelled else { return }
        if let fresh = loaded.0 {
            resolvedReciter = fresh
        }
        sortedRewayat = loaded.1.isEmpty ? resolvedReciter.rewayat : loaded.1

        let deepLinkSurahId: UInt16? = {
            guard let sid = initialSurahId, (1...114).contains(sid) else { return nil }
            return sid
        }()

        if !hasLoadedProfile {
            hasLoadedProfile = true
            if let rawMode = try? engine.getPreference(key: Self.viewModePrefKey),
               let parsedMode = SurahBrowseViewMode(rawValue: rawMode) {
                viewMode = parsedMode
            }
            if let rawSort = try? engine.getPreference(key: Self.sortOptionPrefKey),
               let parsedSort = SurahBrowseSortOption(rawValue: rawSort) {
                sortOption = parsedSort
            }

            let savedPref = try? engine.getPreference(key: Self.reciterPreferenceKeyPrefix + resolvedReciter.id)
            selectedTabIndex = Self.resolveInitialTabIndex(
                sortedRewayat: sortedRewayat,
                initialRewayatId: initialRewayatId,
                deepLinkSurahId: deepLinkSurahId,
                savedPreference: savedPref,
                engine: engine
            )
        }

        rebuildCachedSurahList()
        refreshDownloadedSurahsOffMain()

        // Handle `?t=<seconds>` deep-link recitation jump once (`app/reciter/[slug]/[surah].tsx:95-104`)
        if !hasHandledInitialDeepLink, let targetSurahId = deepLinkSurahId {
            hasHandledInitialDeepLink = true
            // Ensure a valid rewayah tab (never `"uploads"`) is active when streams exist.
            if selectedTabIndex == 0, !sortedRewayat.isEmpty {
                let fallbackIdx = sortedRewayat.firstIndex(where: {
                    $0.surahList.isEmpty || $0.surahList.contains(targetSurahId)
                }) ?? 0
                selectedTabIndex = fallbackIdx + 1
            }
            // Ensure active rewayah contains `targetSurahId`; fall back to a rewayah on this reciter that contains it.
            if let active = activeRewayat, !active.surahList.isEmpty, !active.surahList.contains(targetSurahId),
               let fallbackIdx = sortedRewayat.firstIndex(where: { $0.surahList.isEmpty || $0.surahList.contains(targetSurahId) }) {
                selectedTabIndex = fallbackIdx + 1
            }
            guard let active = activeRewayat else { return }
            let canPlaySurah = active.surahList.isEmpty || active.surahList.contains(targetSurahId)
            if canPlaySurah, let surah = try? engine.surah(number: targetSurahId) {
                let lookup = surahById
                let sortedIds = engine.sortSurahIds(
                    filteredSurahIdsForActiveRewayat,
                    mode: sortOption.sortModeKind
                )
                let ordered = sortedIds.compactMap { lookup[$0] }
                let seekMs: UInt64 = (initialTimestampSec.map { max(0, $0) } ?? 0) > 0
                    ? UInt64(max(0, initialTimestampSec ?? 0)) * 1000
                    : 0
                playSurah(
                    surah,
                    orderedSurahs: ordered.isEmpty ? [surah] : ordered,
                    startPositionMs: seekMs
                )
            }
        }
    }

    // MARK: - Playback, Downloads & Upload Import Handlers

    private func trackForSurah(_ surah: SurahMeta, rewayat: CatalogRewayatStream) -> AudioTrack? {
        let urlString: String
        if let localURL = downloadExecutor.localSurahAudioURLIfDownloaded(
            reciterId: resolvedReciter.id,
            rewayatId: rewayat.id,
            surah: surah.id
        ) {
            urlString = localURL.absoluteString
        } else if let remote = try? engine.buildSurahAudioUrlFromServer(
            serverUrl: rewayat.serverUrl,
            rewayatId: rewayat.id,
            surah: surah.id
        ) {
            urlString = remote
        } else {
            return nil
        }
        return AudioTrack(
            id: "\(resolvedReciter.id)-\(rewayat.id)-\(surah.id)",
            source: .main,
            title: M5Formatting.surahDisplayName(surah, language: language),
            subtitle: "\(reciterDisplayName) · \(rewayat.displayName)",
            artist: reciterDisplayName,
            artworkUrl: resolvedReciter.imageUrl,
            url: urlString,
            surah: surah.id,
            reciterId: resolvedReciter.id,
            rewayahId: rewayat.id
        )
    }

    private func playSurah(_ surah: SurahMeta, orderedSurahs: [SurahMeta], startPositionMs: UInt64 = 0) {
        guard let rew = activeRewayat else { return }
        let tracks = orderedSurahs.compactMap { trackForSurah($0, rewayat: rew) }
        guard !tracks.isEmpty else { return }
        let startIdx = tracks.firstIndex(where: { $0.surah == surah.id }) ?? 0
        let safeIdx = min(startIdx, tracks.count - 1)

        player.loadQueue(
            source: .main,
            tracks: tracks,
            startIndex: UInt32(safeIdx),
            autoPlay: true,
            startPositionMs: startPositionMs
        )
        let rewayahName = rew.displayName.isEmpty ? rew.rawName : rew.displayName
        player.loadLiveTimestamps(rewayahId: rew.id, surah: surah.id, reciterRewayahName: rewayahName)

        // `BayaanAudioPlayer.loadQueue(source: .main)` asynchronously persists the track into Rust
        // `listening_history` while preserving saved `positionMs` (zero main-thread DB hitch, no clobber to 0).
    }

    private func playAll(shuffled: Bool) {
        #if os(iOS)
        BayaanHaptics.impact(.medium)
        #endif

        if isUploadsTab {
            let uploads = reciterUploads
            guard let first = shuffled ? uploads.randomElement() : uploads.first else { return }
            let list = shuffled ? uploads.shuffled() : uploads
            playUpload(first, in: list)
            return
        }

        guard let rew = activeRewayat else { return }
        let lookup = surahById
        let hasActiveSearchResults = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && searchedSurahIds != nil
        let built: BuiltSurahListModel = hasActiveSearchResults
            ? engine.buildSurahListItemsPreservingOrder(
                surahIds: filteredSurahIdsForActiveRewayat,
                isListView: true,
                numColumns: 1,
                juzHeaders: false
            )
            : engine.buildSurahListItems(
                mode: sortOption.sortModeKind,
                surahIdsOverride: filteredSurahIdsForActiveRewayat,
                isListView: true,
                numColumns: 1,
                juzHeaders: false
            )
        let orderedSurahs = built.items.flatMap { row -> [SurahMeta] in
            if case let .surahRow(ids, _, _, _) = row {
                return ids.compactMap { lookup[$0] }
            }
            return []
        }
        var tracks = orderedSurahs.compactMap { trackForSurah($0, rewayat: rew) }
        if shuffled { tracks.shuffle() }
        guard let first = tracks.first else { return }
        player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true)
        if let sid = first.surah {
            let rewayahName = rew.displayName.isEmpty ? rew.rawName : rew.displayName
            player.loadLiveTimestamps(rewayahId: rew.id, surah: sid, reciterRewayahName: rewayahName)
        }
    }

    private func playUpload(_ upload: UserAudioUpload, in uploads: [UserAudioUpload]) {
        let tracks: [AudioTrack] = uploads.map { item in
            let url = collectionStore.uploadsDirectory.appendingPathComponent(item.localFilename)
            return AudioTrack(
                id: "upload-\(item.id)",
                source: .main,
                title: item.title,
                subtitle: reciterDisplayName,
                artist: reciterDisplayName,
                artworkUrl: resolvedReciter.imageUrl,
                url: url.absoluteString,
                durationMs: item.durationMs,
                surah: item.surahId,
                localPath: item.localFilename,
                reciterId: resolvedReciter.id,
                rewayahId: item.rewayahId
            )
        }
        let idx = uploads.firstIndex(where: { $0.id == upload.id }) ?? 0
        guard !tracks.isEmpty else { return }
        player.loadQueue(source: .main, tracks: tracks, startIndex: UInt32(min(idx, tracks.count - 1)), autoPlay: true)
    }

    private func handleDownloadAllTap() {
        guard let rew = activeRewayat else { return }
        let stats = activeDownloadStats
        if stats.isDownloading {
            // Cancel in-flight downloads strictly for this reciter + active rewayah (`D2-15`)
            for task in downloadExecutor.tasks.values
            where !task.state.isTerminal
                && BayaanDownloadExecutor.matchesSurahTask(task, reciterId: resolvedReciter.id, rewayatId: rew.id)
            {
                downloadExecutor.cancel(taskId: task.taskId)
            }
            return
        }
        if stats.allDownloaded { return }

        let idsToCheck = cachedFilteredSurahIds.isEmpty ? filteredSurahIdsForActiveRewayat : cachedFilteredSurahIds
        for sid in idsToCheck where !cachedDownloadedSurahIds.contains(sid) {
            _ = try? downloadExecutor.downloadSurah(
                serverUrl: rew.serverUrl,
                reciterId: resolvedReciter.id,
                rewayatId: rew.id,
                surah: sid
            )
        }
    }

    private func downloadJuz(_ juzSection: JuzHeaderSectionModel) {
        guard let rew = activeRewayat else { return }
        let available = Set(filteredSurahIdsForActiveRewayat)
        for sid in juzSection.surahIds where available.contains(sid) {
            _ = try? downloadExecutor.downloadSurah(
                serverUrl: rew.serverUrl,
                reciterId: resolvedReciter.id,
                rewayatId: rew.id,
                surah: sid
            )
        }
    }

    private func handleImportedAudioFiles(_ result: Result<[URL], Error>) {
        switch result {
        case let .success(urls):
            var lastImported: UserAudioUpload?
            for url in urls {
                do {
                    let imported = try collectionStore.importAudioFile(from: url, reciterId: resolvedReciter.id)
                    lastImported = imported
                } catch {
                    uploadImportError = error.localizedDescription
                }
            }
            if urls.count == 1, let single = lastImported {
                presentOrganizeUpload(single)
            }
        case let .failure(error):
            uploadImportError = error.localizedDescription
        }
    }

    private func presentOrganizeUpload(_ upload: UserAudioUpload) {
        if let sheetCoordinator {
            sheetCoordinator.present(
                .organizeRecitation(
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
            )
        } else {
            editingUpload = upload
        }
    }

    private func persistViewMode(_ mode: SurahBrowseViewMode) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: Self.viewModePrefKey, value: mode.rawValue, updatedAtMs: nowMs)
    }

    private func persistSortOption(_ option: SurahBrowseSortOption) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: Self.sortOptionPrefKey, value: option.rawValue, updatedAtMs: nowMs)
    }

    private func persistSelectedRewayatTab(index: Int) {
        let value: String
        if index == 0 {
            value = "uploads"
        } else if index - 1 >= 0, index - 1 < sortedRewayat.count {
            value = sortedRewayat[index - 1].id
        } else {
            return
        }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(
            key: Self.reciterPreferenceKeyPrefix + resolvedReciter.id,
            value: value,
            updatedAtMs: nowMs
        )
    }
}
