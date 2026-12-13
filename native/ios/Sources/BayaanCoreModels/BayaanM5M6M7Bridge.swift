import Foundation

/// Extended M5, M6, M7, and Share Card Studio bridge implemented directly on
/// `UniFfiBayaanEngine` (`BayaanRustBridge/UniFfiBayaanEngine.swift`) backed 1:1 by Rust
/// `BayaanFFI.BayaanEngine` and stateless `BayaanFFI` Studio Share Card / URL builders.
///
/// Zero silent protocol fallback defaults: every concrete `BayaanEngineProtocol` implementation
/// must satisfy every requirement explicitly.
public protocol BayaanM5M6M7Bridge: AnyObject, Sendable {
    // MARK: - Cooperative Cancellation Token

    /// Creates a new cooperative Rust cancellation token (`FfiCancellationToken`) for search passes.
    func createCancellationToken() -> any EngineCancellationToken

    // MARK: - M5: Surahs, 30 Juz Sections, Universal Search, Reciters & System Playlists

    func allJuzSections() -> [JuzHeaderSectionModel]
    func surahJuzSections(mode: SurahSortModeKind) -> [JuzHeaderSectionModel]
    func buildSurahListItems(
        mode: SurahSortModeKind,
        surahIdsOverride: [UInt16]?,
        isListView: Bool,
        numColumns: UInt32,
        juzHeaders: Bool
    ) -> BuiltSurahListModel
    func buildSurahListItemsPreservingOrder(
        surahIds: [UInt16],
        isListView: Bool,
        numColumns: UInt32,
        juzHeaders: Bool
    ) -> BuiltSurahListModel
    func sortSurahIds(_ surahIds: [UInt16], mode: SurahSortModeKind) -> [UInt16]
    func surahOfTheDay(time: LocalTimeContext) throws -> UInt16
    func lastReadSurahForPage(_ page: UInt16, savedSurahId: UInt16?) -> UInt16
    func rootQueryString(root: String, keyword: String?) -> String
    func juzDisplayName(juz: UInt8, arabic: Bool) -> String

    func searchQuranOutcome(
        query: String,
        cancel: (any EngineCancellationToken)?
    ) throws -> QuranSearchOutcomeModel
    func searchRootById(rootId: UInt32, lemmaId: UInt32?) throws -> QuranRootSearchHitsModel
    func searchRoot(rootText: String) throws -> QuranRootSearchHitsModel?
    func searchQuranPrefix(
        prefix: String,
        limit: UInt32,
        cancel: (any EngineCancellationToken)?
    ) throws -> [SearchHit]
    func searchSurahs(
        query: String,
        limit: UInt32?,
        cancel: (any EngineCancellationToken)?
    ) throws -> [CatalogSearchHitSurahModel]
    func rankReciters(
        query: String,
        limit: UInt32?,
        cancel: (any EngineCancellationToken)?
    ) throws -> [CatalogSearchHitReciterModel]
    func searchUniversalCatalog(
        query: String,
        cancel: (any EngineCancellationToken)?
    ) throws -> [UnifiedCatalogHitModel]
    func searchUniversal(
        query: String,
        cancel: (any EngineCancellationToken)?
    ) throws -> UniversalSearchResultModel

    func isQuranQuery(_ query: String) -> Bool
    func mayBeRootQuery(_ query: String) -> Bool
    func swappedQuranQuery(_ query: String, catalogHitCount: UInt32) -> String?

    func reciterBySlug(slug: String) throws -> CatalogReciter?
    func reciterDisplayName(reciterId: String, arabic: Bool) throws -> String?
    func listRecitersSortedByName(arabic: Bool) throws -> [CatalogReciter]
    func sortReciterRewayatForProfile(reciterId: String) throws -> [CatalogRewayatStream]
    func qiraatTeachers() -> [QiraatTeacherInfoModel]
    func canonicalRewayatRegistry() -> [CanonicalRewayahEntryModel]
    func resolveRewayatTeacherStudent(rawName: String) -> ResolvedRewayatTeacherStudentModel?
    func resolveRewayatInput(rawOrSlug: String) -> CanonicalRewayahEntryModel?
    func qiraatPersonLabel(name: String, arabic: Bool) -> String
    func qiraatStudentsForTeacher(_ teacher: String) throws -> [String]
    func availableRewayatChips() throws -> [AvailableRewayatChipModel]
    func browseReciters(
        filter: BrowseRecitersFilterModel,
        arabic: Bool,
        cancel: (any EngineCancellationToken)?
    ) throws -> [CatalogReciter]
    func listSystemPlaylistsLocalized() -> [SystemPlaylistLocalizedMetaModel]
    func getSystemPlaylist(id: String) -> SystemPlaylistLocalizedMetaModel?
    func resolveReciterForSystemPlaylist(playlistId: String) throws -> ResolvedPlaylistReciterModel?
    func remapMergedReciterJson(_ json: String) -> String

    func searchHistoryEntries(scope: String) throws -> [SearchHistoryEntryModel]
    @discardableResult
    func searchHistoryRemove(scope: String, query: String) throws -> Bool
    func recentSearchItemsList() throws -> [RecentSearchItemModel]
    @discardableResult
    func recentSearchItemsPush(_ item: RecentSearchItemModel) throws -> [RecentSearchItemModel]
    @discardableResult
    func recentSearchItemsRemove(kind: RecentSearchItemKindModel, targetId: String) throws -> Bool
    @discardableResult
    func recentSearchItemsClear() throws -> UInt32

    // MARK: - M6: Rich 12-Shelf Home Feed, Hero Cards, Situational Picks & Adhkar v9

    func buildRichHomeFeed(
        time: LocalTimeContext,
        options: HomeFeedOptionsModel
    ) throws -> HomeRichFeedModel
    func pickRandomRecitations(count: UInt32, seed: Int64) throws -> [RandomRecitationPickModel]
    func computeIpadShelfLayout(paneWidth: Double) -> IpadShelfLayoutModel
    func resolveHomeCardOptions(_ input: HomeCardOptionsInputModel) -> HomeCardOptionsPlanModel
    func pickHeroTheme(sessionSeed: Int64) -> HeroColorThemeModel
    func meshPaletteForSurah(_ surahId: UInt16) -> SurahMeshPaletteModel
    func meshPaletteForKey(_ key: String) -> SurahMeshPaletteModel
    func formatRemainingTime(remainingSeconds: Double, effectiveDurationSeconds: Double) -> String

    @discardableResult
    func loadAdhkarJsonVerifiedV9(_ json: String) throws -> UInt32
    func adhkarIsVerifiedV9() throws -> Bool
    func adhkarBentoInterleaved(section: SuperCategorySectionModel) throws -> [AdhkarSuperCategoryModel]
    func adhkarIllustrationForSuperCategory(_ superId: String) -> AdhkarIllustrationSetModel?
    func adhkarAllIllustrations() -> [AdhkarIllustrationSetModel]
    func resolveAdhkarAudioDetailed(
        superId: String?,
        dhikrId: String
    ) throws -> ResolvedAdhkarAudioModel?
    func auditAdhkarBundledAudio() throws -> AdhkarAudioAuditModel
    func adhkarQuranPassagesForDhikr(_ dhikrId: String) throws -> AdhkarQuranPassagesModel?
    func adhkarResolvedQuranPassages(dhikrId: String) throws -> ResolvedAdhkarQuranPassagesModel?
    func adhkarJoinQuranSpanText(_ span: AdhkarQuranSpanModel) throws -> String
    func getAdhkarForSuperCategory(superId: String) throws -> SuperCategoryAdhkarModel
    func getAdhkarByIds(_ ids: [String]) throws -> [DhikrItem]
    func adhkarShortenCategoryTitle(_ title: String) -> String
    func adhkarCountKey(dhikrId: String, superCategoryId: String?) throws -> String
    func resetTasbih(
        dhikrId: String,
        superCategoryId: String?,
        dateYmd: String,
        nowMs: Int64
    ) throws
    func resetAdhkarProgress(dhikrKey: String, time: LocalTimeContext) throws
    @discardableResult
    func removeListeningHistoryEntry(id: String) throws -> Bool
    func adhkarRestoreSession(
        _ session: AdhkarPlaybackSessionModel,
        tzOffsetSeconds: Int32,
        nowMs: Int64
    ) throws -> AdhkarPlaybackSessionModel?
    func adhkarSegmentTranslation(_ translation: String) -> [AdhkarTranslationSegmentModel]
    func adhkarTranslationCopyText(_ translation: String) -> String
    func adhkarCardLabel(arabic: String, translation: String?) -> String
    func adhkarParseArabicSegments(
        arabic: String,
        quranRanges: [AdhkarTextRangeModel]
    ) -> [AdhkarArabicSegmentModel]
    func adhkarCopyText(_ arabic: String) -> String
    func adhkarPreviewText(_ arabic: String) -> String
    func adhkarBuildPlayAllQueueForSuperCategory(_ superId: String) throws -> AdhkarPlayAllQueueModel
    func adhkarBuildPlayAllQueueForTimeWindow(time: LocalTimeContext) throws -> AdhkarPlayAllQueueModel
    func adhkarBuildPlayAllQueueForSaved() throws -> AdhkarPlayAllQueueModel
    func adhkarWidgetPeriod(time: LocalTimeContext) throws -> AdhkarTimeWindowKind
    func adhkarPeriodSpec(_ period: AdhkarTimeWindowKind) -> AdhkarPeriodSpecModel
    func adhkarNextWindowBoundaryMs(time: LocalTimeContext) throws -> Int64
    func adhkarIsSessionExpired(
        listId: String,
        lastActiveAtMs: Int64,
        tzOffsetSeconds: Int32,
        nowMs: Int64
    ) -> Bool
    func adhkarPlayAllButtonState(
        session: AdhkarPlaybackSessionModel?,
        listId: String
    ) -> PlayAllButtonStateModel
    func adhkarReduceSession(
        state: AdhkarPlaybackSessionModel?,
        event: AdhkarSessionEventModel,
        nowMs: Int64
    ) -> AdhkarPlaybackSessionModel?

    // MARK: - M7: Strict Flat Bookmarks, 5-Color Highlights, Multi-Verse Notes, Collection & Loved

    @discardableResult
    func addFlatBookmark(_ bookmark: FlatBookmarkModel) throws -> Bool
    @discardableResult
    func removeFlatBookmark(anchor: String) throws -> Bool
    func isFlatBookmarked(anchor: String) throws -> Bool
    func listFlatBookmarks() throws -> [FlatBookmarkModel]
    func flatBookmarksForSurah(_ surah: UInt16) throws -> [FlatBookmarkModel]

    @discardableResult
    func upsertAnnotatedHighlight(_ highlight: AnnotatedHighlightModel) throws -> AnnotatedHighlightModel
    @discardableResult
    func removeHighlightByAnchor(_ anchor: String) throws -> Bool
    func listAnnotatedHighlights() throws -> [AnnotatedHighlightModel]
    func annotatedHighlightsForSurah(_ surah: UInt16) throws -> [AnnotatedHighlightModel]
    func applyAnnotationChanges(_ changes: AnnotationBatchChangesModel, nowMs: Int64) throws

    func addMultiVerseNote(_ note: MultiVerseNoteModel) throws
    @discardableResult
    func updateNoteContent(id: String, content: String, updatedAtMs: Int64) throws -> Bool
    @discardableResult
    func deleteNote(id: String) throws -> Bool
    func getMultiVerseNote(id: String) throws -> MultiVerseNoteModel?
    func listMultiVerseNotes() throws -> [MultiVerseNoteModel]
    func multiVerseNotesForVerse(anchor: String) throws -> [MultiVerseNoteModel]
    func multiVerseNotesCountForVerse(anchor: String) throws -> UInt32
    func multiVerseNotesForSurah(_ surah: UInt16) throws -> [MultiVerseNoteModel]
    func annotationsForSurah(_ surah: UInt16) throws -> SurahAnnotationsBundleModel

    func collectionCounts() throws -> CollectionCountsModel
    func setFavoriteRecitersBatch(reciterIds: [String], nowMs: Int64) throws
    @discardableResult
    func remapReciterId(oldId: String, newId: String) throws -> ReciterRemapReportModel
    func isLovedRecitation(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?
    ) throws -> Bool
    @discardableResult
    func toggleLovedRecitation(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Int64
    ) throws -> Bool
    @discardableResult
    func clearFavoriteSurahs() throws -> UInt32

    func pickNextPlaylistColor(existingColors: [String]) -> String
    func validatePlaylistName(_ name: String) throws -> String
    @discardableResult
    func addPlaylistTrackDedup(_ track: PlaylistTrackRecord, nowMs: Int64) throws -> Bool

    // MARK: - M7: Downloads View Grouping, Queues, Deletion & 5-Segment Storage Bar

    func listDownloadedSurahs() throws -> [DownloadedSurahModel]
    func upsertDownloadedSurah(_ download: DownloadedSurahModel) throws
    @discardableResult
    func removeDownloadedSurah(
        reciterId: String,
        rewayatId: String,
        surahNumber: UInt16
    ) throws -> Bool
    func groupDownloadsForView() throws -> [DownloadsListRowModel]
    func downloadsForReciterSorted(reciterId: String) throws -> [DownloadedSurahModel]
    func buildDownloadsPlayAllQueue(documentsDir: String) throws -> [DownloadQueueItemModel]
    func buildReciterDownloadsPlayAllQueue(
        reciterId: String,
        documentsDir: String
    ) throws -> [DownloadQueueItemModel]
    func buildReciterDownloadsQueueFromTrack(
        reciterId: String,
        surahNumber: UInt16,
        rewayatId: String,
        documentsDir: String
    ) throws -> [DownloadQueueItemModel]
    func buildDownloadsShuffleQueue(
        reciterId: String?,
        documentsDir: String,
        seed: UInt64
    ) throws -> [DownloadQueueItemModel]
    @discardableResult
    func deleteDownloadedSurahAndFiles(
        reciterId: String,
        rewayatId: String,
        surahNumber: UInt16,
        documentsDir: String
    ) throws -> DownloadDeleteReportModel
    @discardableResult
    func deleteReciterDownloadsAndFiles(
        reciterId: String,
        documentsDir: String
    ) throws -> DownloadDeleteReportModel
    @discardableResult
    func deleteAllDownloadsAndFiles(documentsDir: String) throws -> DownloadDeleteReportModel
    func computeDownloadsStorageBytes(documentsDir: String) throws -> UInt64
    func computeCacheStorageBytes(cachesDir: String) -> UInt64
    @discardableResult
    func clearCacheDirectorySafe(cachesDir: String) throws -> UInt64
    func computeStorageBarSegments(
        _ breakdown: StorageUsageBreakdownInputModel
    ) -> StorageBarSegmentsModel

    // MARK: - M7: Uploaded Audio Organize, Deletion Cascade, Orphans, Custom Reciters & ShareExtension

    func listCustomReciters() throws -> [CustomReciterRecord]
    func upsertCustomReciter(_ reciter: CustomReciterRecord) throws
    @discardableResult
    func deleteCustomReciter(id: String) throws -> Bool
    func listUserUploadsByCustomReciter(_ customReciterId: String) throws -> [UserUploadRecord]
    func listUserUploadsByType(_ uploadType: UserUploadTypeKind) throws -> [UserUploadRecord]
    func listOtherUserUploads() throws -> [UserUploadRecord]
    @discardableResult
    func organizeUserUpload(
        uploadId: String,
        update: UserUploadOrganizeUpdateModel,
        nowMs: Int64
    ) throws -> UserUploadRecord?
    @discardableResult
    func deleteUserUploadsCascade(uploadIds: [String]) throws -> UploadDeletionCascadeReportModel
    @discardableResult
    func deleteAllUserUploadsCascade() throws -> UploadDeletionCascadeReportModel
    func shouldRunUploadOrphanCheck(nowMs: Int64) throws -> Bool
    func markUploadOrphanCheckRan(nowMs: Int64) throws
    func detectOrphanUploadFiles(documentsDir: String) throws -> UploadOrphanReportModel
    func computeUploadsStorageBytes(documentsDir: String) throws -> UInt64
    func uploadRequiresLargeFileWarning(fileSizeBytes: UInt64) -> Bool

    func parseShareExtensionHandoff(
        handoffUrl: String?,
        payloadJson: String
    ) throws -> ShareExtensionHandoffModel
    @discardableResult
    func recordShareExtensionHandoff(
        id: String,
        handoff: ShareExtensionHandoffModel,
        receivedAtMs: Int64
    ) throws -> Bool
    func listPendingShareExtensionHandoffs() throws -> [ShareExtensionHandoffRecordModel]
    @discardableResult
    func markShareExtensionHandoffProcessed(id: String, processedAtMs: Int64) throws -> Bool
    func shareExtensionPostImportAction(
        importedUploadIds: [String]
    ) -> ShareExtensionPostImportActionModel

    // MARK: - M7: Share Card Studio (2-Theme Dynamic-Height 1080px) & App-Wide URL/Text Sharing

    func verseShareText(rewayah: RewayahId, verseKey: VerseKey) throws -> String
    func studioFontFilenameForRewayah(rewayah: RewayahId, script: MushafScript?) -> String
    func planStudioShareCard(_ request: StudioShareCardRequestModel) -> StudioShareCardPlanModel
    func planStudioShareCardForRewayah(
        rewayah: RewayahId,
        request: StudioShareCardRequestModel
    ) -> StudioShareCardPlanModel
    func studioShareCardColors(isDarkMode: Bool) -> StudioCardColorsModel
    func studioQcfSurahNameChar(surahNumber: UInt16) -> String?
    func studioAddVerseMarker(_ text: String) -> String
    func shareStarburstPathData() -> String

    func shareReciterUrl(slug: String) -> String
    func shareRecitationUrl(
        reciterSlug: String,
        surahNum: UInt16,
        rewayahId: String?,
        timestampSec: UInt64?
    ) -> String
    func shareSurahUrl(surah: UInt16, ayah: UInt16?) -> String
    func shareVerseUrl(
        surah: UInt16,
        ayah: UInt16,
        isLightTheme: Bool,
        rewayah: String?
    ) -> String
    func shareAnchorUrl(
        anchorKey: String,
        isLightTheme: Bool,
        rewayah: String?
    ) -> String?
    func shareMushafUrl(page: UInt16, isLightTheme: Bool) -> String
    func shareAdhkarUrl(superId: String) -> String
    func shareDhikrUrl(superId: String, dhikrId: String) -> String
    func shareInferContentType(url: String) -> ShareUrlContentTypeKind
    func shareExtractSurahIdFromUrl(_ url: String) -> UInt16?
    func shareFormatQuranTextCitation(
        verseRef: String,
        rewayahSlug: String?,
        rewayahShortLabel: String?
    ) -> String
    func shareFormatAsTextMessage(
        verseTexts: [String],
        translation: String?,
        verseRef: String,
        rewayahSlug: String?,
        rewayahShortLabel: String?
    ) -> String
}

// MARK: - DEBUG Preview-Only Conformance (`#Preview` Blocks Only)

#if DEBUG
private final class PreviewCancellationToken: EngineCancellationToken, @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.withLock { cancelled = true }
    }

    var isCancelled: Bool {
        lock.withLock { cancelled }
    }
}

extension PreviewBayaanEngine: BayaanM5M6M7Bridge {
    public func createCancellationToken() -> any EngineCancellationToken {
        PreviewCancellationToken()
    }

    public func allJuzSections() -> [JuzHeaderSectionModel] {
        (1 ... 30).map { (juz: Int) -> JuzHeaderSectionModel in
            let page = UInt16(max(1, (juz - 1) * 20 + 2))
            let labelEn = juz == 30 ? "Juz 'Amma" : "Juz \(juz)"
            let labelAr = juz == 30 ? "جزء عمّ" : "الجزء \(juz)"
            return JuzHeaderSectionModel(
                juz: UInt8(juz),
                startPage: page,
                labelEn: labelEn,
                labelAr: labelAr,
                surahIds: []
            )
        }
    }

    public func surahJuzSections(mode: SurahSortModeKind) -> [JuzHeaderSectionModel] {
        mode == .revelation ? [] : allJuzSections()
    }

    public func buildSurahListItems(
        mode: SurahSortModeKind,
        surahIdsOverride: [UInt16]?,
        isListView: Bool,
        numColumns: UInt32,
        juzHeaders: Bool
    ) -> BuiltSurahListModel {
        let baseIds = surahIdsOverride ?? surahs().map(\.id)
        let ids = sortSurahIds(baseIds, mode: mode)
        return buildSurahListItemsPreservingOrder(
            surahIds: ids,
            isListView: isListView,
            numColumns: numColumns,
            juzHeaders: juzHeaders
        )
    }

    public func buildSurahListItemsPreservingOrder(
        surahIds: [UInt16],
        isListView: Bool,
        numColumns: UInt32,
        juzHeaders: Bool
    ) -> BuiltSurahListModel {
        let rows = surahIds.map { id in
            SurahListRowModel.surahRow(
                surahIds: [id],
                cells: [SurahRowCellModel(surahId: id, juzStart: nil)],
                hasJuzStarts: false,
                key: "row-\(id)"
            )
        }
        return BuiltSurahListModel(items: rows, stickyIndices: [])
    }

    public func sortSurahIds(_ surahIds: [UInt16], mode: SurahSortModeKind) -> [UInt16] {
        switch mode {
        case .asc:
            return surahIds.sorted()
        case .desc:
            return surahIds.sorted(by: >)
        case .revelation:
            let order = Dictionary(uniqueKeysWithValues: surahs().map { ($0.id, $0.revelationOrder) })
            return surahIds.sorted {
                let oa = order[$0] ?? UInt16.max
                let ob = order[$1] ?? UInt16.max
                return oa != ob ? oa < ob : $0 < $1
            }
        }
    }

    public func surahOfTheDay(time: LocalTimeContext) throws -> UInt16 {
        1
    }

    public func lastReadSurahForPage(_ page: UInt16, savedSurahId: UInt16?) -> UInt16 {
        if let saved = savedSurahId, (1 ... 114).contains(saved) {
            return saved
        }
        var lastStarted: UInt16 = 1
        for s in surahs() where s.startPage <= page {
            lastStarted = s.id
        }
        return lastStarted
    }

    public func rootQueryString(root: String, keyword: String?) -> String {
        let normalized = root.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return "\(keyword ?? "root"):\(normalized)"
    }

    public func juzDisplayName(juz: UInt8, arabic: Bool) -> String {
        if juz == 30 {
            return arabic ? "جزء عمّ" : "Juz 'Amma"
        }
        return arabic ? "الجزء \(juz)" : "Juz \(juz)"
    }

    public func searchQuranOutcome(
        query: String,
        cancel: (any EngineCancellationToken)?
    ) throws -> QuranSearchOutcomeModel {
        if cancel?.isCancelled == true { throw BayaanError.cancelled }
        let hits = searchQuran(query: query, limit: 25, offset: 0)
        guard !hits.isEmpty else { return .none }
        return .text(
            result: QuranTextSearchResultModel(
                kind: .phrase,
                hits: hits,
                ayahCount: UInt32(hits.count),
                occurrenceCount: UInt32(hits.count)
            ),
            rootSuggestions: []
        )
    }

    public func searchRootById(rootId: UInt32, lemmaId: UInt32?) throws -> QuranRootSearchHitsModel {
        QuranRootSearchHitsModel(
            root: QuranRootModel(id: rootId, root: "", words: 0, ayahs: 0),
            lemmas: [],
            hits: []
        )
    }

    public func searchRoot(rootText: String) throws -> QuranRootSearchHitsModel? {
        nil
    }

    public func searchQuranPrefix(
        prefix: String,
        limit: UInt32,
        cancel: (any EngineCancellationToken)?
    ) throws -> [SearchHit] {
        if cancel?.isCancelled == true { throw BayaanError.cancelled }
        return searchQuran(query: prefix, limit: limit, offset: 0)
    }

    public func searchSurahs(
        query: String,
        limit: UInt32?,
        cancel: (any EngineCancellationToken)?
    ) throws -> [CatalogSearchHitSurahModel] {
        if cancel?.isCancelled == true { throw BayaanError.cancelled }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        let matched = surahs().filter {
            $0.name.lowercased().contains(q)
                || $0.translatedNameEnglish.lowercased().contains(q)
                || $0.nameArabic.contains(q)
        }
        let capped = limit.map { Array(matched.prefix(Int($0))) } ?? matched
        return capped.map { CatalogSearchHitSurahModel(surahId: $0.id, score: 1.0) }
    }

    public func rankReciters(
        query: String,
        limit: UInt32?,
        cancel: (any EngineCancellationToken)?
    ) throws -> [CatalogSearchHitReciterModel] {
        if cancel?.isCancelled == true { throw BayaanError.cancelled }
        let matched = (try? searchReciters(query: query, rewayahFilter: nil, styleFilter: nil, favoritesOnly: false)) ?? []
        let capped = limit.map { Array(matched.prefix(Int($0))) } ?? matched
        return capped.map { CatalogSearchHitReciterModel(reciterId: $0.id, score: 1.0) }
    }

    public func searchUniversalCatalog(
        query: String,
        cancel: (any EngineCancellationToken)?
    ) throws -> [UnifiedCatalogHitModel] {
        let sHits = try searchSurahs(query: query, limit: 10, cancel: cancel).map {
            UnifiedCatalogHitModel.surah(surahId: $0.surahId, score: $0.score)
        }
        let rHits = try rankReciters(query: query, limit: 10, cancel: cancel).map {
            UnifiedCatalogHitModel.reciter(reciterId: $0.reciterId, score: $0.score)
        }
        return sHits + rHits
    }

    public func searchUniversal(
        query: String,
        cancel: (any EngineCancellationToken)?
    ) throws -> UniversalSearchResultModel {
        let catalog = try searchUniversalCatalog(query: query, cancel: cancel)
        let outcome = try searchQuranOutcome(query: query, cancel: cancel)
        return UniversalSearchResultModel(
            catalogHits: catalog,
            quranOutcome: outcome,
            swappedQuranQuery: nil,
            isQuranQuery: isQuranQuery(query)
        )
    }

    public func isQuranQuery(_ query: String) -> Bool {
        query.unicodeScalars.contains { (0x0600 ... 0x06FF).contains($0.value) }
    }

    public func mayBeRootQuery(_ query: String) -> Bool {
        false
    }

    public func swappedQuranQuery(_ query: String, catalogHitCount: UInt32) -> String? {
        nil
    }

    public func reciterBySlug(slug: String) throws -> CatalogReciter? {
        try listRecitersSortedByName(arabic: false).first(where: { $0.slug == slug || $0.id == slug })
    }

    public func reciterDisplayName(reciterId: String, arabic: Bool) throws -> String? {
        guard let r = try reciter(id: reciterId) else { return nil }
        return arabic ? (r.nameArabic ?? r.name) : r.name
    }

    public func listRecitersSortedByName(arabic: Bool) throws -> [CatalogReciter] {
        try searchReciters(query: nil, rewayahFilter: nil, styleFilter: nil, favoritesOnly: false)
    }

    public func sortReciterRewayatForProfile(reciterId: String) throws -> [CatalogRewayatStream] {
        try reciter(id: reciterId)?.rewayat ?? []
    }

    public func qiraatTeachers() -> [QiraatTeacherInfoModel] { [] }
    public func canonicalRewayatRegistry() -> [CanonicalRewayahEntryModel] { [] }
    public func resolveRewayatTeacherStudent(rawName: String) -> ResolvedRewayatTeacherStudentModel? { nil }
    public func resolveRewayatInput(rawOrSlug: String) -> CanonicalRewayahEntryModel? { nil }
    public func qiraatPersonLabel(name: String, arabic: Bool) -> String { name }
    public func qiraatStudentsForTeacher(_ teacher: String) throws -> [String] { [] }
    public func availableRewayatChips() throws -> [AvailableRewayatChipModel] { [] }
    public func browseReciters(
        filter: BrowseRecitersFilterModel,
        arabic: Bool,
        cancel: (any EngineCancellationToken)?
    ) throws -> [CatalogReciter] {
        if cancel?.isCancelled == true { throw BayaanError.cancelled }
        return try listRecitersSortedByName(arabic: arabic)
    }

    public func listSystemPlaylistsLocalized() -> [SystemPlaylistLocalizedMetaModel] {
        listSystemPlaylists().enumerated().map { idx, spec in
            SystemPlaylistLocalizedMetaModel(
                id: spec.id,
                titleEn: spec.title,
                subtitleEn: spec.subtitle,
                descriptionEn: spec.description,
                titleAr: spec.title,
                subtitleAr: spec.subtitle,
                descriptionAr: spec.description,
                backgroundColor: spec.backgroundColor,
                surahIds: spec.surahIds,
                heightMultiplier: 1,
                column: idx.isMultiple(of: 2) ? .left : .right,
                order: UInt8(idx),
                estimatedDurationSecs: UInt32(spec.surahIds.count * 300)
            )
        }
    }

    public func getSystemPlaylist(id: String) -> SystemPlaylistLocalizedMetaModel? {
        listSystemPlaylistsLocalized().first(where: { $0.id == id })
    }

    public func resolveReciterForSystemPlaylist(playlistId: String) throws -> ResolvedPlaylistReciterModel? {
        guard let rec = try listRecitersSortedByName(arabic: false).first,
              let rew = rec.rewayat.first else { return nil }
        return ResolvedPlaylistReciterModel(reciter: rec, rewayah: rew)
    }

    public func remapMergedReciterJson(_ json: String) -> String { json }

    public func searchHistoryEntries(scope: String) throws -> [SearchHistoryEntryModel] {
        try searchHistoryList(scope: scope).map {
            SearchHistoryEntryModel(scope: scope, query: $0, payloadJson: nil, updatedAtMs: 0)
        }
    }

    public func searchHistoryRemove(scope: String, query: String) throws -> Bool { false }
    public func recentSearchItemsList() throws -> [RecentSearchItemModel] { [] }
    public func recentSearchItemsPush(_ item: RecentSearchItemModel) throws -> [RecentSearchItemModel] { [item] }
    public func recentSearchItemsRemove(kind: RecentSearchItemKindModel, targetId: String) throws -> Bool { false }
    public func recentSearchItemsClear() throws -> UInt32 { 0 }

    public func buildRichHomeFeed(
        time: LocalTimeContext,
        options: HomeFeedOptionsModel
    ) throws -> HomeRichFeedModel {
        let theme = pickHeroTheme(sessionSeed: options.sessionSeed)
        let mesh = meshPaletteForSurah(1)
        return HomeRichFeedModel(
            localYmd: time.localYmd,
            generatedAtMs: time.nowUnixMs,
            sessionSeed: options.sessionSeed,
            heroCards: HomeHeroBundleModel(
                sessionSeed: options.sessionSeed,
                sharedTheme: theme,
                browseAllHero: BrowseAllHeroCardModel(
                    route: "/reciters",
                    heightPt: 180,
                    borderRadiusPt: 20,
                    variantIndex: 0,
                    titleI18nKey: "home.browseAll",
                    titleEn: "Browse All Reciters",
                    labelI18nKey: "home.explore",
                    labelEn: "Explore",
                    theme: theme,
                    animatedColumnCount: 3
                ),
                randomRecitationHero: RandomRecitationHeroCardModel(
                    heightPt: 160,
                    borderRadiusPt: 20,
                    paddingPt: 20,
                    backgroundDesign: "mesh",
                    darkBaseHex: "#050b10",
                    lightBaseHex: "#f4f3ec",
                    variantIndex: 0,
                    labelEn: "Random Recitation",
                    subtitleEn: "Discover a recitation",
                    picksCount: 15
                ),
                allSurahsHero: AllSurahsHeroCardModel(
                    route: "/surahs",
                    borderRadiusPt: 20,
                    paddingPt: 20,
                    defaultSeedId: 1,
                    titleI18nKey: "home.allSurahs",
                    titleEn: "All Surahs",
                    subtitleI18nKey: "home.allSurahsSubtitle",
                    subtitleEn: "114 Surahs",
                    gradientColors: mesh.colors
                ),
                continueReadingHero: ContinueReadingHeroCardModel(
                    isContinueReading: false,
                    headerLabel: "Surah of the Day",
                    surahId: 1,
                    surahName: "Al-Fatihah",
                    surahNameArabic: "الفاتحة",
                    translatedNameEnglish: "The Opener",
                    versesCount: 7,
                    revelationPlace: .makkah,
                    resumePage: 1,
                    route: "/mushaf/1",
                    heightPt: 180,
                    borderRadiusPt: 20,
                    theme: theme,
                    meshPalette: mesh
                ),
                savedAdhkarHero: nil
            ),
            situational: HomeSituationalContextModel(
                dayPart: .morning,
                isFridayKahfWindow: time.localWeekday == 6,
                isBedtimeMulkWindow: time.localHour >= 21 || time.localHour < 4,
                surahOfTheDay: 1,
                situationalSurah: nil,
                adhkarClockWindow: .morning,
                adhkarWidgetPeriod: .morning,
                situationalAdhkarSuperId: "morning-adhkar",
                bayaanNowMode: .listening,
                bayaanNowRelevance: 0.5,
                situationalPicks: [],
                situationalAdhkarOrder: [],
                situationalPlaylistOrder: [],
                situationalReciters: []
            ),
            continueReading: nil,
            recentActivity: [],
            pinnedItems: [],
            shelves: HomeShelfKindModel.allCases.enumerated().map { idx, kind in
                HomeRichShelfModel(
                    order: UInt8(idx),
                    id: kind.rawValue,
                    kind: kind,
                    titleI18nKey: "home.\(kind.rawValue)",
                    titleEn: kind.rawValue,
                    variant: .default,
                    enabled: true,
                    isVisible: false,
                    headerAction: nil,
                    cardMetricsPhone: HomeShelfCardMetricsModel(widthPt: 140, heightPt: 140, borderRadiusPt: 12),
                    showAdhkarSessionTile: false,
                    reciters: [],
                    userPlaylists: [],
                    adhkarCategories: [],
                    rewayat: [],
                    listeningHistory: []
                )
            }
        )
    }

    public func pickRandomRecitations(count: UInt32, seed: Int64) throws -> [RandomRecitationPickModel] { [] }

    public func computeIpadShelfLayout(paneWidth: Double) -> IpadShelfLayoutModel {
        IpadShelfLayoutModel(numColumns: 4, cardWidth: 160, avatarWidth: 120, leadingPadding: 24, gap: 16)
    }

    public func resolveHomeCardOptions(_ input: HomeCardOptionsInputModel) -> HomeCardOptionsPlanModel {
        HomeCardOptionsPlanModel(
            title: input.surahName ?? input.reciterName,
            subtitle: input.reciterName,
            isUpload: input.userRecitationId != nil,
            canAddToQueue: input.surahId != nil,
            canUseReciter: true,
            canUseRecitation: input.surahId != nil,
            canShare: true,
            actions: []
        )
    }

    public func pickHeroTheme(sessionSeed: Int64) -> HeroColorThemeModel {
        HeroColorThemeModel(
            key: "emerald",
            bgStart: "#0B2C28",
            bgEnd: "#071E1B",
            bgLightStart: "#E8F5F1",
            bgLightEnd: "#D4ECE5",
            accent: "#10B981",
            accentLight: "#34D399",
            accentDim: "#065F46",
            accentDark: "#047857"
        )
    }

    public func meshPaletteForSurah(_ surahId: UInt16) -> SurahMeshPaletteModel {
        SurahMeshPaletteModel(index: 0, name: "emerald", colors: ["#064E3B", "#047857", "#10B981", "#34D399"])
    }

    public func meshPaletteForKey(_ key: String) -> SurahMeshPaletteModel {
        meshPaletteForSurah(1)
    }

    public func formatRemainingTime(remainingSeconds: Double, effectiveDurationSeconds: Double) -> String {
        "\(Int(remainingSeconds / 60))m left"
    }

    public func loadAdhkarJsonVerifiedV9(_ json: String) throws -> UInt32 { 0 }
    public func adhkarIsVerifiedV9() throws -> Bool { false }
    public func adhkarBentoInterleaved(section: SuperCategorySectionModel) throws -> [AdhkarSuperCategoryModel] { [] }
    public func adhkarIllustrationForSuperCategory(_ superId: String) -> AdhkarIllustrationSetModel? { nil }
    public func adhkarAllIllustrations() -> [AdhkarIllustrationSetModel] { [] }
    public func resolveAdhkarAudioDetailed(superId: String?, dhikrId: String) throws -> ResolvedAdhkarAudioModel? { nil }
    public func auditAdhkarBundledAudio() throws -> AdhkarAudioAuditModel {
        AdhkarAudioAuditModel(
            totalBundledMp3s: 425,
            regularMp3s: 406,
            eveningMp3s: 19,
            activeEveningOverrides: 13,
            eveningVariantRowMp3s: 6,
            referencedUniqueMp3s: 0,
            dhikrWithMissingAudioFile: [],
            unbundledReferencedFiles: [],
            unreferencedBundledFiles: []
        )
    }
    public func adhkarQuranPassagesForDhikr(_ dhikrId: String) throws -> AdhkarQuranPassagesModel? { nil }
    public func adhkarResolvedQuranPassages(dhikrId: String) throws -> ResolvedAdhkarQuranPassagesModel? { nil }
    public func adhkarJoinQuranSpanText(_ span: AdhkarQuranSpanModel) throws -> String { "" }
    public func getAdhkarForSuperCategory(superId: String) throws -> SuperCategoryAdhkarModel {
        let items = dhikrItems(categoryId: superId)
        let sc = AdhkarSuperCategoryModel(
            id: superId,
            title: superId,
            arabicTitle: superId,
            color: "#10B981",
            heightMultiplier: 1,
            column: .left,
            sortOrder: 0,
            section: .main,
            categoryIds: [superId],
            dhikrIds: nil,
            audioOverrides: [:],
            itemCount: UInt32(items.count)
        )
        return SuperCategoryAdhkarModel(
            superCategory: sc,
            categoryGroups: [
                AdhkarCategoryGroupModel(
                    categoryId: superId,
                    categoryTitle: superId,
                    shortTitle: superId,
                    adhkar: items
                ),
            ],
            totalItems: UInt32(items.count),
            skipSubcategoryScreen: true
        )
    }
    public func getAdhkarByIds(_ ids: [String]) throws -> [DhikrItem] { [] }
    public func adhkarShortenCategoryTitle(_ title: String) -> String { title }
    public func adhkarCountKey(dhikrId: String, superCategoryId: String?) throws -> String {
        if let sid = superCategoryId, sid == "morning-adhkar" || sid == "evening-adhkar" {
            return "\(sid):\(dhikrId)"
        }
        return dhikrId
    }
    public func resetTasbih(dhikrId: String, superCategoryId: String?, dateYmd: String, nowMs: Int64) throws {}
    public func resetAdhkarProgress(dhikrKey: String, time: LocalTimeContext) throws {}
    public func removeListeningHistoryEntry(id: String) throws -> Bool { false }
    public func adhkarRestoreSession(
        _ session: AdhkarPlaybackSessionModel,
        tzOffsetSeconds: Int32,
        nowMs: Int64
    ) throws -> AdhkarPlaybackSessionModel? {
        AdhkarPlaybackSessionModel(
            listId: session.listId,
            listTitle: session.listTitle,
            items: session.items,
            index: session.index,
            mode: session.mode,
            loopSingle: session.loopSingle,
            status: .paused,
            error: false,
            trackToken: session.trackToken,
            positionSec: session.positionSec,
            durationSec: session.durationSec,
            lastActiveAtMs: session.lastActiveAtMs
        )
    }
    public func adhkarSegmentTranslation(_ translation: String) -> [AdhkarTranslationSegmentModel] {
        translation.isEmpty ? [] : [AdhkarTranslationSegmentModel(kind: .dhikr, text: translation)]
    }
    public func adhkarTranslationCopyText(_ translation: String) -> String { translation }
    public func adhkarCardLabel(arabic: String, translation: String?) -> String {
        if let translation, !translation.isEmpty {
            return "\(arabic). \(translation)"
        }
        return arabic
    }
    public func adhkarParseArabicSegments(
        arabic: String,
        quranRanges: [AdhkarTextRangeModel]
    ) -> [AdhkarArabicSegmentModel] {
        [AdhkarArabicSegmentModel(kind: .dhikr, text: arabic, quranIndex: nil)]
    }
    public func adhkarCopyText(_ arabic: String) -> String { arabic }
    public func adhkarPreviewText(_ arabic: String) -> String { arabic }
    public func adhkarBuildPlayAllQueueForSuperCategory(_ superId: String) throws -> AdhkarPlayAllQueueModel {
        AdhkarPlayAllQueueModel(
            listId: superId,
            listTitle: superId,
            listArabicTitle: nil,
            items: [],
            playableCount: 0,
            firstPlayableIndex: nil
        )
    }
    public func adhkarBuildPlayAllQueueForTimeWindow(time: LocalTimeContext) throws -> AdhkarPlayAllQueueModel {
        try adhkarBuildPlayAllQueueForSuperCategory("morning-adhkar")
    }
    public func adhkarBuildPlayAllQueueForSaved() throws -> AdhkarPlayAllQueueModel {
        try adhkarBuildPlayAllQueueForSuperCategory("saved")
    }
    public func adhkarWidgetPeriod(time: LocalTimeContext) throws -> AdhkarTimeWindowKind { .morning }
    public func adhkarPeriodSpec(_ period: AdhkarTimeWindowKind) -> AdhkarPeriodSpecModel {
        AdhkarPeriodSpecModel(
            period: period,
            superCategoryId: period == .morning ? "morning-adhkar" : "evening-adhkar",
            title: period == .morning ? "Morning Adhkar" : "Evening Adhkar",
            arabicTitle: period == .morning ? "أذكار الصباح" : "أذكار المساء",
            featuredDhikrIds: []
        )
    }
    public func adhkarNextWindowBoundaryMs(time: LocalTimeContext) throws -> Int64 { time.nowUnixMs + 3_600_000 }
    public func adhkarIsSessionExpired(
        listId: String,
        lastActiveAtMs: Int64,
        tzOffsetSeconds: Int32,
        nowMs: Int64
    ) -> Bool { false }
    public func adhkarPlayAllButtonState(
        session: AdhkarPlaybackSessionModel?,
        listId: String
    ) -> PlayAllButtonStateModel { .idle }
    public func adhkarReduceSession(
        state: AdhkarPlaybackSessionModel?,
        event: AdhkarSessionEventModel,
        nowMs: Int64
    ) -> AdhkarPlaybackSessionModel? { state }

    public func addFlatBookmark(_ bookmark: FlatBookmarkModel) throws -> Bool { true }
    public func removeFlatBookmark(anchor: String) throws -> Bool { false }
    public func isFlatBookmarked(anchor: String) throws -> Bool { false }
    public func listFlatBookmarks() throws -> [FlatBookmarkModel] { [] }
    public func flatBookmarksForSurah(_ surah: UInt16) throws -> [FlatBookmarkModel] { [] }

    public func upsertAnnotatedHighlight(_ highlight: AnnotatedHighlightModel) throws -> AnnotatedHighlightModel { highlight }
    public func removeHighlightByAnchor(_ anchor: String) throws -> Bool { false }
    public func listAnnotatedHighlights() throws -> [AnnotatedHighlightModel] { [] }
    public func annotatedHighlightsForSurah(_ surah: UInt16) throws -> [AnnotatedHighlightModel] { [] }
    public func applyAnnotationChanges(_ changes: AnnotationBatchChangesModel, nowMs: Int64) throws {}

    public func addMultiVerseNote(_ note: MultiVerseNoteModel) throws {}
    public func updateNoteContent(id: String, content: String, updatedAtMs: Int64) throws -> Bool { false }
    public func deleteNote(id: String) throws -> Bool { false }
    public func getMultiVerseNote(id: String) throws -> MultiVerseNoteModel? { nil }
    public func listMultiVerseNotes() throws -> [MultiVerseNoteModel] { [] }
    public func multiVerseNotesForVerse(anchor: String) throws -> [MultiVerseNoteModel] { [] }
    public func multiVerseNotesCountForVerse(anchor: String) throws -> UInt32 { 0 }
    public func multiVerseNotesForSurah(_ surah: UInt16) throws -> [MultiVerseNoteModel] { [] }
    public func annotationsForSurah(_ surah: UInt16) throws -> SurahAnnotationsBundleModel { SurahAnnotationsBundleModel() }

    public func collectionCounts() throws -> CollectionCountsModel { CollectionCountsModel() }
    public func setFavoriteRecitersBatch(reciterIds: [String], nowMs: Int64) throws {}
    public func remapReciterId(oldId: String, newId: String) throws -> ReciterRemapReportModel { ReciterRemapReportModel() }
    public func isLovedRecitation(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?
    ) throws -> Bool { false }
    public func toggleLovedRecitation(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Int64
    ) throws -> Bool {
        try toggleFavoriteSurah(
            surahNumber: surahNumber,
            reciterId: reciterId,
            rewayatId: rewayatId,
            userRecitationId: userRecitationId,
            nowMs: nowMs
        )
    }
    public func clearFavoriteSurahs() throws -> UInt32 { 0 }

    public func pickNextPlaylistColor(existingColors: [String]) -> String {
        let canonical = [
            "#6366F1", "#8B5CF6", "#EC4899", "#EF4444", "#F97316", "#EAB308",
            "#22C55E", "#06B6D4", "#3B82F6", "#84CC16", "#F59E0B", "#10B981",
        ]
        let used = Set(existingColors.map { $0.uppercased() })
        return canonical.first(where: { !used.contains($0) }) ?? canonical[0]
    }
    public func validatePlaylistName(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 50 else {
            throw BayaanError.invalidArgument(message: "Playlist name must be 1..50 characters")
        }
        return trimmed
    }
    public func addPlaylistTrackDedup(_ track: PlaylistTrackRecord, nowMs: Int64) throws -> Bool {
        try addPlaylistTrack(track)
        return true
    }

    public func listDownloadedSurahs() throws -> [DownloadedSurahModel] { [] }
    public func upsertDownloadedSurah(_ download: DownloadedSurahModel) throws {}
    public func removeDownloadedSurah(reciterId: String, rewayatId: String, surahNumber: UInt16) throws -> Bool { false }
    public func groupDownloadsForView() throws -> [DownloadsListRowModel] { [] }
    public func downloadsForReciterSorted(reciterId: String) throws -> [DownloadedSurahModel] { [] }
    public func buildDownloadsPlayAllQueue(documentsDir: String) throws -> [DownloadQueueItemModel] { [] }
    public func buildReciterDownloadsPlayAllQueue(reciterId: String, documentsDir: String) throws -> [DownloadQueueItemModel] { [] }
    public func buildReciterDownloadsQueueFromTrack(
        reciterId: String,
        surahNumber: UInt16,
        rewayatId: String,
        documentsDir: String
    ) throws -> [DownloadQueueItemModel] { [] }
    public func buildDownloadsShuffleQueue(
        reciterId: String?,
        documentsDir: String,
        seed: UInt64
    ) throws -> [DownloadQueueItemModel] { [] }
    public func deleteDownloadedSurahAndFiles(
        reciterId: String,
        rewayatId: String,
        surahNumber: UInt16,
        documentsDir: String
    ) throws -> DownloadDeleteReportModel { DownloadDeleteReportModel() }
    public func deleteReciterDownloadsAndFiles(reciterId: String, documentsDir: String) throws -> DownloadDeleteReportModel { DownloadDeleteReportModel() }
    public func deleteAllDownloadsAndFiles(documentsDir: String) throws -> DownloadDeleteReportModel { DownloadDeleteReportModel() }
    public func computeDownloadsStorageBytes(documentsDir: String) throws -> UInt64 { 0 }
    public func computeCacheStorageBytes(cachesDir: String) -> UInt64 { 0 }
    public func clearCacheDirectorySafe(cachesDir: String) throws -> UInt64 { 0 }
    public func computeStorageBarSegments(_ breakdown: StorageUsageBreakdownInputModel) -> StorageBarSegmentsModel { StorageBarSegmentsModel() }

    public func listCustomReciters() throws -> [CustomReciterRecord] { [] }
    public func upsertCustomReciter(_ reciter: CustomReciterRecord) throws {}
    public func deleteCustomReciter(id: String) throws -> Bool { false }
    public func listUserUploadsByCustomReciter(_ customReciterId: String) throws -> [UserUploadRecord] { [] }
    public func listUserUploadsByType(_ uploadType: UserUploadTypeKind) throws -> [UserUploadRecord] { [] }
    public func listOtherUserUploads() throws -> [UserUploadRecord] { [] }
    public func organizeUserUpload(uploadId: String, update: UserUploadOrganizeUpdateModel, nowMs: Int64) throws -> UserUploadRecord? { nil }
    public func deleteUserUploadsCascade(uploadIds: [String]) throws -> UploadDeletionCascadeReportModel { UploadDeletionCascadeReportModel() }
    public func deleteAllUserUploadsCascade() throws -> UploadDeletionCascadeReportModel { UploadDeletionCascadeReportModel() }
    public func shouldRunUploadOrphanCheck(nowMs: Int64) throws -> Bool { false }
    public func markUploadOrphanCheckRan(nowMs: Int64) throws {}
    public func detectOrphanUploadFiles(documentsDir: String) throws -> UploadOrphanReportModel { UploadOrphanReportModel() }
    public func computeUploadsStorageBytes(documentsDir: String) throws -> UInt64 { 0 }
    public func uploadRequiresLargeFileWarning(fileSizeBytes: UInt64) -> Bool { fileSizeBytes > 100 * 1024 * 1024 }

    public func parseShareExtensionHandoff(handoffUrl: String?, payloadJson: String) throws -> ShareExtensionHandoffModel {
        ShareExtensionHandoffModel(
            appGroupId: "group.com.bayaan.app",
            defaultsKey: "bayaanShareKey",
            nonce: nil,
            redirectType: nil,
            audioFiles: [],
            skippedNonAudioCount: 0
        )
    }
    public func recordShareExtensionHandoff(id: String, handoff: ShareExtensionHandoffModel, receivedAtMs: Int64) throws -> Bool { true }
    public func listPendingShareExtensionHandoffs() throws -> [ShareExtensionHandoffRecordModel] { [] }
    public func markShareExtensionHandoffProcessed(id: String, processedAtMs: Int64) throws -> Bool { false }
    public func shareExtensionPostImportAction(importedUploadIds: [String]) -> ShareExtensionPostImportActionModel {
        if importedUploadIds.count == 1 {
            return .openOrganizeSheet(uploadId: importedUploadIds[0])
        }
        if importedUploadIds.count > 1 {
            return .navigateToUploadsList(importedCount: UInt32(importedUploadIds.count))
        }
        return .none
    }

    public func verseShareText(rewayah: RewayahId, verseKey: VerseKey) throws -> String {
        try verseArabicText(rewayah: rewayah, verseKey: verseKey)
    }

    public func studioFontFilenameForRewayah(rewayah: RewayahId, script: MushafScript?) -> String {
        switch script {
        case .madani1405:
            return "DigitalKhattQuranicV1.otf"
        case .indoPak where rewayah == .hafs:
            return "DigitalKhattIndoPak.otf"
        default:
            return "DigitalKhattFont.otf"
        }
    }

    public func planStudioShareCard(_ request: StudioShareCardRequestModel) -> StudioShareCardPlanModel {
        let colors = studioShareCardColors(isDarkMode: request.isDarkMode)
        return StudioShareCardPlanModel(
            width: request.canvasWidth,
            totalHeight: 600,
            padding: 60,
            contentWidth: max(0, request.canvasWidth - 120),
            scale: request.canvasWidth / 1080.0,
            isDarkMode: request.isDarkMode,
            colors: colors,
            sections: [],
            rewayahLabel: nil,
            watermark: nil
        )
    }

    public func planStudioShareCardForRewayah(
        rewayah: RewayahId,
        request: StudioShareCardRequestModel
    ) -> StudioShareCardPlanModel {
        planStudioShareCard(request)
    }

    public func studioShareCardColors(isDarkMode: Bool) -> StudioCardColorsModel {
        if isDarkMode {
            return StudioCardColorsModel(
                mode: .dark,
                isDarkMode: true,
                background: 0xFF05_0B10,
                text: 0xFFE8_E8E8,
                secondary: 0xFFB0_B0B0,
                divider: 0xFFB0_B0B0,
                backgroundHex: "#050b10",
                textHex: "#e8e8e8",
                secondaryHex: "#B0B0B0",
                dividerHex: "#B0B0B0"
            )
        }
        return StudioCardColorsModel(
            mode: .light,
            isDarkMode: false,
            background: 0xFFF4_F3EC,
            text: 0xFF06_151C,
            secondary: 0xFF05_2C39,
            divider: 0xFF05_2C39,
            backgroundHex: "#f4f3ec",
            textHex: "#06151C",
            secondaryHex: "#052c39",
            dividerHex: "#052c39"
        )
    }

    public func studioQcfSurahNameChar(surahNumber: UInt16) -> String? { nil }
    public func studioAddVerseMarker(_ text: String) -> String { text }
    public func shareStarburstPathData() -> String { "" }
    public func shareReciterUrl(slug: String) -> String { "https://app.thebayaan.com/reciter/\(slug)" }
    public func shareRecitationUrl(
        reciterSlug: String,
        surahNum: UInt16,
        rewayahId: String?,
        timestampSec: UInt64?
    ) -> String { "https://app.thebayaan.com/reciter/\(reciterSlug)/\(surahNum)" }
    public func shareSurahUrl(surah: UInt16, ayah: UInt16?) -> String {
        ayah.map { "https://app.thebayaan.com/quran/\(surah)?v=\($0)" } ?? "https://app.thebayaan.com/quran/\(surah)"
    }
    public func shareVerseUrl(surah: UInt16, ayah: UInt16, isLightTheme: Bool, rewayah: String?) -> String {
        "https://app.thebayaan.com/quran/\(surah)/\(ayah)"
    }
    public func shareAnchorUrl(anchorKey: String, isLightTheme: Bool, rewayah: String?) -> String? { nil }
    public func shareMushafUrl(page: UInt16, isLightTheme: Bool) -> String {
        isLightTheme ? "https://app.thebayaan.com/mushaf/\(page)?theme=light" : "https://app.thebayaan.com/mushaf/\(page)"
    }
    public func shareAdhkarUrl(superId: String) -> String { "https://app.thebayaan.com/adhkar/\(superId)" }
    public func shareDhikrUrl(superId: String, dhikrId: String) -> String { "https://app.thebayaan.com/adhkar/\(superId)/\(dhikrId)" }
    public func shareInferContentType(url: String) -> ShareUrlContentTypeKind { .surah }
    public func shareExtractSurahIdFromUrl(_ url: String) -> UInt16? { nil }
    public func shareFormatQuranTextCitation(
        verseRef: String,
        rewayahSlug: String?,
        rewayahShortLabel: String?
    ) -> String { "Quran \(verseRef)" }
    public func shareFormatAsTextMessage(
        verseTexts: [String],
        translation: String?,
        verseRef: String,
        rewayahSlug: String?,
        rewayahShortLabel: String?
    ) -> String {
        (verseTexts + (translation.map { [$0] } ?? []) + ["-- Quran \(verseRef)"]).joined(separator: "\n\n")
    }
}
#endif
