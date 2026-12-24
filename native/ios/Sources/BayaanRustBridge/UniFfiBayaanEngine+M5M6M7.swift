import BayaanCoreModels
import BayaanFFI
import Foundation

// MARK: - Live Rust Cooperative Cancellation Token

/// Live Swift 6 wrapper around Rust's `BayaanFFI.FfiCancellationToken`.
public final class UniFfiCancellationToken: BayaanCoreModels.EngineCancellationToken, @unchecked Sendable {
    public let rawToken: BayaanFFI.FfiCancellationToken

    public init(rawToken: BayaanFFI.FfiCancellationToken = BayaanFFI.FfiCancellationToken()) {
        self.rawToken = rawToken
    }

    public func cancel() {
        rawToken.cancel()
    }

    public var isCancelled: Bool {
        rawToken.isCancelled()
    }
}

func unwrapFfiCancelToken(_ token: (any BayaanCoreModels.EngineCancellationToken)?) -> BayaanFFI.FfiCancellationToken? {
    guard let token else { return nil }
    if let live = token as? UniFfiCancellationToken {
        return live.rawToken
    }
    if token.isCancelled {
        let cancelled = BayaanFFI.FfiCancellationToken()
        cancelled.cancel()
        return cancelled
    }
    return nil
}

// MARK: - UniFfiBayaanEngine: BayaanM5M6M7Bridge

extension UniFfiBayaanEngine {
    public func createCancellationToken() -> any BayaanCoreModels.EngineCancellationToken {
        UniFfiCancellationToken()
    }

    // MARK: - M5: Surahs, 30 Juz Sections, Universal Search, Reciters & System Playlists

    public func allJuzSections() -> [BayaanCoreModels.JuzHeaderSectionModel] {
        rawEngine.allJuzSections().map { $0.toCoreModel() }
    }

    public func surahJuzSections(
        mode: BayaanCoreModels.SurahSortModeKind
    ) -> [BayaanCoreModels.JuzHeaderSectionModel] {
        rawEngine.surahJuzSections(mode: mode.toFfi()).map { $0.toCoreModel() }
    }

    public func buildSurahListItems(
        mode: BayaanCoreModels.SurahSortModeKind,
        surahIdsOverride: [UInt16]?,
        isListView: Bool,
        numColumns: UInt32,
        juzHeaders: Bool
    ) -> BayaanCoreModels.BuiltSurahListModel {
        rawEngine.buildSurahListItems(
            mode: mode.toFfi(),
            surahIdsOverride: surahIdsOverride,
            isListView: isListView,
            numColumns: numColumns,
            juzHeaders: juzHeaders
        ).toCoreModel()
    }

    public func buildSurahListItemsPreservingOrder(
        surahIds: [UInt16],
        isListView: Bool,
        numColumns: UInt32,
        juzHeaders: Bool
    ) -> BayaanCoreModels.BuiltSurahListModel {
        rawEngine.buildSurahListItemsPreservingOrder(
            surahIds: surahIds,
            isListView: isListView,
            numColumns: numColumns,
            juzHeaders: juzHeaders
        ).toCoreModel()
    }

    public func sortSurahIds(
        _ surahIds: [UInt16],
        mode: BayaanCoreModels.SurahSortModeKind
    ) -> [UInt16] {
        rawEngine.sortSurahIds(surahIds: surahIds, mode: mode.toFfi())
    }

    public func surahOfTheDay(time: BayaanCoreModels.LocalTimeContext) throws -> UInt16 {
        try mapError {
            try rawEngine.surahOfTheDay(time: time.toFfi())
        }
    }

    public func lastReadSurahForPage(_ page: UInt16, savedSurahId: UInt16?) -> UInt16 {
        rawEngine.lastReadSurahForPage(page: page, savedSurahId: savedSurahId)
    }

    public func rootQueryString(root: String, keyword: String?) -> String {
        rawEngine.rootQueryString(root: root, keyword: keyword)
    }

    public func juzDisplayName(juz: UInt8, arabic: Bool) -> String {
        rawEngine.juzDisplayName(juz: juz, arabic: arabic)
    }

    public func searchQuranOutcome(
        query: String,
        cancel: (any BayaanCoreModels.EngineCancellationToken)?
    ) throws -> BayaanCoreModels.QuranSearchOutcomeModel {
        try mapError {
            try rawEngine.searchQuranOutcome(
                query: query,
                cancel: unwrapFfiCancelToken(cancel)
            ).toCoreModel(pageResolver: { [weak self] vk in
                (try? self?.pageForVerse(script: .madani1421, verseKey: vk)) ?? 1
            })
        }
    }

    public func searchRootById(
        rootId: UInt32,
        lemmaId: UInt32?
    ) throws -> BayaanCoreModels.QuranRootSearchHitsModel {
        try mapError {
            try rawEngine.searchRootById(rootId: rootId, lemmaId: lemmaId).toCoreModel(pageResolver: { [weak self] vk in
                (try? self?.pageForVerse(script: .madani1421, verseKey: vk)) ?? 1
            })
        }
    }

    public func searchRoot(rootText: String) throws -> BayaanCoreModels.QuranRootSearchHitsModel? {
        try mapError {
            try rawEngine.searchRoot(rootText: rootText)?.toCoreModel(pageResolver: { [weak self] vk in
                (try? self?.pageForVerse(script: .madani1421, verseKey: vk)) ?? 1
            })
        }
    }

    public func searchQuranPrefix(
        prefix: String,
        limit: UInt32,
        cancel: (any BayaanCoreModels.EngineCancellationToken)?
    ) throws -> [BayaanCoreModels.SearchHit] {
        try mapError {
            try rawEngine.searchQuranPrefix(
                prefix: prefix,
                limit: limit,
                cancel: unwrapFfiCancelToken(cancel)
            ).map { hit in
                let vk = hit.verseKey.toCoreModel()
                let page = (try? self.pageForVerse(script: .madani1421, verseKey: vk)) ?? 1
                return hit.toCoreModel(pageNumber: page)
            }
        }
    }

    public func searchSurahs(
        query: String,
        limit: UInt32?,
        cancel: (any BayaanCoreModels.EngineCancellationToken)?
    ) throws -> [BayaanCoreModels.CatalogSearchHitSurahModel] {
        try mapError {
            try rawEngine.searchSurahs(
                query: query,
                limit: limit,
                cancel: unwrapFfiCancelToken(cancel)
            ).map {
                BayaanCoreModels.CatalogSearchHitSurahModel(surahId: $0.surahId, score: $0.score)
            }
        }
    }

    public func rankReciters(
        query: String,
        limit: UInt32?,
        cancel: (any BayaanCoreModels.EngineCancellationToken)?
    ) throws -> [BayaanCoreModels.CatalogSearchHitReciterModel] {
        try mapError {
            try rawEngine.rankReciters(
                query: query,
                limit: limit,
                cancel: unwrapFfiCancelToken(cancel)
            ).map {
                BayaanCoreModels.CatalogSearchHitReciterModel(reciterId: $0.reciterId, score: $0.score)
            }
        }
    }

    public func searchUniversalCatalog(
        query: String,
        cancel: (any BayaanCoreModels.EngineCancellationToken)?
    ) throws -> [BayaanCoreModels.UnifiedCatalogHitModel] {
        try mapError {
            try rawEngine.searchUniversalCatalog(
                query: query,
                cancel: unwrapFfiCancelToken(cancel)
            ).map { $0.toCoreModel() }
        }
    }

    public func searchUniversal(
        query: String,
        cancel: (any BayaanCoreModels.EngineCancellationToken)?
    ) throws -> BayaanCoreModels.UniversalSearchResultModel {
        try mapError {
            let res = try rawEngine.searchUniversal(
                query: query,
                cancel: unwrapFfiCancelToken(cancel)
            )
            return BayaanCoreModels.UniversalSearchResultModel(
                catalogHits: res.catalogHits.map { $0.toCoreModel() },
                quranOutcome: res.quranOutcome.toCoreModel(pageResolver: { [weak self] vk in
                    (try? self?.pageForVerse(script: .madani1421, verseKey: vk)) ?? 1
                }),
                swappedQuranQuery: res.swappedQuranQuery,
                isQuranQuery: res.isQuranQuery
            )
        }
    }

    public func isQuranQuery(_ query: String) -> Bool {
        rawEngine.isQuranQuery(query: query)
    }

    public func mayBeRootQuery(_ query: String) -> Bool {
        rawEngine.mayBeRootQuery(query: query)
    }

    public func swappedQuranQuery(_ query: String, catalogHitCount: UInt32) -> String? {
        rawEngine.swappedQuranQuery(query: query, catalogHitCount: catalogHitCount)
    }

    public func reciterBySlug(slug: String) throws -> BayaanCoreModels.CatalogReciter? {
        try mapError {
            try rawEngine.getReciterBySlug(slug: slug)?.toCoreModel()
        }
    }

    public func reciterDisplayName(reciterId: String, arabic: Bool) throws -> String? {
        try mapError {
            try rawEngine.reciterDisplayName(reciterId: reciterId, arabic: arabic)
        }
    }

    public func listRecitersSortedByName(arabic: Bool) throws -> [BayaanCoreModels.CatalogReciter] {
        try mapError {
            try rawEngine.listRecitersSortedByName(arabic: arabic).map { $0.toCoreModel() }
        }
    }

    public func sortReciterRewayatForProfile(
        reciterId: String
    ) throws -> [BayaanCoreModels.CatalogRewayatStream] {
        try mapError {
            try rawEngine.sortReciterRewayatForProfile(reciterId: reciterId).map { $0.toCoreModel() }
        }
    }

    public func qiraatTeachers() -> [BayaanCoreModels.QiraatTeacherInfoModel] {
        rawEngine.qiraatTeachers().map { $0.toCoreModel() }
    }

    public func canonicalRewayatRegistry() -> [BayaanCoreModels.CanonicalRewayahEntryModel] {
        rawEngine.canonicalRewayatRegistry().map { $0.toCoreModel() }
    }

    public func resolveRewayatTeacherStudent(
        rawName: String
    ) -> BayaanCoreModels.ResolvedRewayatTeacherStudentModel? {
        rawEngine.resolveRewayatTeacherStudent(rawName: rawName)?.toCoreModel()
    }

    public func resolveRewayatInput(
        rawOrSlug: String
    ) -> BayaanCoreModels.CanonicalRewayahEntryModel? {
        rawEngine.resolveRewayatInput(rawOrSlug: rawOrSlug)?.toCoreModel()
    }

    public func qiraatPersonLabel(name: String, arabic: Bool) -> String {
        rawEngine.qiraatPersonLabel(name: name, arabic: arabic)
    }

    public func qiraatStudentsForTeacher(_ teacher: String) throws -> [String] {
        try mapError {
            try rawEngine.qiraatStudentsForTeacher(teacher: teacher)
        }
    }

    public func availableRewayatChips() throws -> [BayaanCoreModels.AvailableRewayatChipModel] {
        try mapError {
            try rawEngine.availableRewayatChips().map { $0.toCoreModel() }
        }
    }

    public func browseReciters(
        filter: BayaanCoreModels.BrowseRecitersFilterModel,
        arabic: Bool,
        cancel: (any BayaanCoreModels.EngineCancellationToken)?
    ) throws -> [BayaanCoreModels.CatalogReciter] {
        try mapError {
            try rawEngine.browseReciters(
                filter: filter.toFfi(),
                arabic: arabic,
                cancel: unwrapFfiCancelToken(cancel)
            ).map { $0.toCoreModel() }
        }
    }

    public func listSystemPlaylistsLocalized() -> [BayaanCoreModels.SystemPlaylistLocalizedMetaModel] {
        rawEngine.listSystemPlaylistsLocalized().map { $0.toCoreModel() }
    }

    public func getSystemPlaylist(id: String) -> BayaanCoreModels.SystemPlaylistLocalizedMetaModel? {
        rawEngine.getSystemPlaylist(playlistId: id)?.toCoreModel()
    }

    public func resolveReciterForSystemPlaylist(
        playlistId: String
    ) throws -> BayaanCoreModels.ResolvedPlaylistReciterModel? {
        try mapError {
            try rawEngine.resolveReciterForSystemPlaylist(playlistId: playlistId).map {
                BayaanCoreModels.ResolvedPlaylistReciterModel(
                    reciter: $0.reciter.toCoreModel(),
                    rewayah: $0.rewayah.toCoreModel()
                )
            }
        }
    }

    public func remapMergedReciterJson(_ json: String) -> String {
        rawEngine.remapMergedReciterJson(json: json)
    }

    public func searchHistoryEntries(
        scope: String
    ) throws -> [BayaanCoreModels.SearchHistoryEntryModel] {
        try mapError {
            try rawEngine.searchHistoryEntries(scope: scope).map {
                BayaanCoreModels.SearchHistoryEntryModel(
                    scope: $0.scope,
                    query: $0.query,
                    payloadJson: $0.payloadJson,
                    updatedAtMs: $0.updatedAtMs
                )
            }
        }
    }

    @discardableResult
    public func searchHistoryRemove(scope: String, query: String) throws -> Bool {
        try mapError {
            try rawEngine.searchHistoryRemove(scope: scope, query: query)
        }
    }

    public func recentSearchItemsList() throws -> [BayaanCoreModels.RecentSearchItemModel] {
        try mapError {
            try rawEngine.recentSearchItemsList().map { $0.toCoreModel() }
        }
    }

    @discardableResult
    public func recentSearchItemsPush(
        _ item: BayaanCoreModels.RecentSearchItemModel
    ) throws -> [BayaanCoreModels.RecentSearchItemModel] {
        try mapError {
            try rawEngine.recentSearchItemsPush(item: item.toFfi()).map { $0.toCoreModel() }
        }
    }

    @discardableResult
    public func recentSearchItemsRemove(
        kind: BayaanCoreModels.RecentSearchItemKindModel,
        targetId: String
    ) throws -> Bool {
        try mapError {
            try rawEngine.recentSearchItemsRemove(kind: kind.toFfi(), targetId: targetId)
        }
    }

    @discardableResult
    public func recentSearchItemsClear() throws -> UInt32 {
        try mapError {
            try rawEngine.recentSearchItemsClear()
        }
    }

    // MARK: - M6: Rich 12-Shelf Home Feed, Hero Cards, Situational Picks & Adhkar v9

    public func buildRichHomeFeed(
        time: BayaanCoreModels.LocalTimeContext,
        options: BayaanCoreModels.HomeFeedOptionsModel
    ) throws -> BayaanCoreModels.HomeRichFeedModel {
        try mapError {
            try rawEngine.buildRichHomeFeed(time: time.toFfi(), options: options.toFfi()).toCoreModel()
        }
    }

    public func pickRandomRecitations(
        count: UInt32,
        seed: Int64
    ) throws -> [BayaanCoreModels.RandomRecitationPickModel] {
        try mapError {
            try rawEngine.pickRandomRecitations(count: count, seed: seed).map {
                BayaanCoreModels.RandomRecitationPickModel(
                    reciterId: $0.reciterId,
                    reciterName: $0.reciterName,
                    rewayatId: $0.rewayatId,
                    surahId: $0.surahId
                )
            }
        }
    }

    public func computeIpadShelfLayout(paneWidth: Double) -> BayaanCoreModels.IpadShelfLayoutModel {
        let l = rawEngine.computeIpadShelfLayout(paneWidth: paneWidth)
        return BayaanCoreModels.IpadShelfLayoutModel(
            numColumns: l.numColumns,
            cardWidth: l.cardWidth,
            avatarWidth: l.avatarWidth,
            leadingPadding: l.leadingPadding,
            gap: l.gap
        )
    }

    public func resolveHomeCardOptions(
        _ input: BayaanCoreModels.HomeCardOptionsInputModel
    ) -> BayaanCoreModels.HomeCardOptionsPlanModel {
        rawEngine.resolveHomeCardOptions(input: input.toFfi()).toCoreModel()
    }

    public func pickHeroTheme(sessionSeed: Int64) -> BayaanCoreModels.HeroColorThemeModel {
        rawEngine.pickHeroTheme(sessionSeed: sessionSeed).toCoreModel()
    }

    public func meshPaletteForSurah(_ surahId: UInt16) -> BayaanCoreModels.SurahMeshPaletteModel {
        rawEngine.meshPaletteForSurah(surahId: surahId).toCoreModel()
    }

    public func meshPaletteForKey(_ key: String) -> BayaanCoreModels.SurahMeshPaletteModel {
        rawEngine.meshPaletteForKey(key: key).toCoreModel()
    }

    public func formatRemainingTime(
        remainingSeconds: Double,
        effectiveDurationSeconds: Double
    ) -> String {
        let label = rawEngine.formatRemainingTime(
            remainingSeconds: remainingSeconds,
            effectiveDurationSeconds: effectiveDurationSeconds
        )
        // Rust writes English units ("45s", "12m", "1h"; "—" when unknown). Say them in the app
        // language, as `RecentReciterCard.tsx` does with `t('duration.*')`.
        let key: String
        switch label.last {
        case "s": key = "home:duration.seconds"
        case "m": key = "home:duration.minutes"
        case "h": key = "home:duration.hours"
        default: return label
        }
        let localized = translateWithLocalized(
            key: key,
            params: [BayaanCoreModels.TranslationParam(key: "value", value: String(label.dropLast()))],
            localizeDigits: true
        )
        return localized == key ? label : localized
    }

    @discardableResult
    public func loadAdhkarJsonVerifiedV9(_ json: String) throws -> UInt32 {
        try mapError {
            try rawEngine.loadAdhkarJsonVerifiedV9(json: json)
        }
    }

    public func adhkarIsVerifiedV9() throws -> Bool {
        try mapError {
            try rawEngine.adhkarIsVerifiedV9()
        }
    }

    public func adhkarBentoInterleaved(
        section: BayaanCoreModels.SuperCategorySectionModel
    ) throws -> [BayaanCoreModels.AdhkarSuperCategoryModel] {
        try mapError {
            try rawEngine.adhkarBentoInterleaved(section: section.toFfi()).map { $0.toCoreModel() }
        }
    }

    public func adhkarIllustrationForSuperCategory(
        _ superId: String
    ) -> BayaanCoreModels.AdhkarIllustrationSetModel? {
        rawEngine.adhkarIllustrationForSuperCategory(superId: superId)?.toCoreModel()
    }

    public func adhkarAllIllustrations() -> [BayaanCoreModels.AdhkarIllustrationSetModel] {
        rawEngine.adhkarAllIllustrations().map { $0.toCoreModel() }
    }

    public func resolveAdhkarAudioDetailed(
        superId: String?,
        dhikrId: String
    ) throws -> BayaanCoreModels.ResolvedAdhkarAudioModel? {
        try mapError {
            try rawEngine.resolveAdhkarAudioDetailed(superId: superId, dhikrId: dhikrId)?.toCoreModel()
        }
    }

    public func auditAdhkarBundledAudio() throws -> BayaanCoreModels.AdhkarAudioAuditModel {
        try mapError {
            try rawEngine.auditAdhkarBundledAudio().toCoreModel()
        }
    }

    public func adhkarQuranPassagesForDhikr(
        _ dhikrId: String
    ) throws -> BayaanCoreModels.AdhkarQuranPassagesModel? {
        try mapError {
            try rawEngine.adhkarQuranPassagesForDhikr(dhikrId: dhikrId)?.toCoreModel()
        }
    }

    public func adhkarResolvedQuranPassages(
        dhikrId: String
    ) throws -> BayaanCoreModels.ResolvedAdhkarQuranPassagesModel? {
        try mapError {
            try rawEngine.adhkarResolvedQuranPassages(dhikrId: dhikrId)?.toCoreModel()
        }
    }

    public func adhkarJoinQuranSpanText(_ span: BayaanCoreModels.AdhkarQuranSpanModel) throws -> String {
        try mapError {
            try rawEngine.adhkarJoinQuranSpanText(span: span.toFfi())
        }
    }

    public func getAdhkarForSuperCategory(
        superId: String
    ) throws -> BayaanCoreModels.SuperCategoryAdhkarModel {
        try mapError {
            try rawEngine.getAdhkarForSuperCategory(superId: superId).toCoreModel()
        }
    }

    public func getAdhkarByIds(_ ids: [String]) throws -> [BayaanCoreModels.DhikrItem] {
        try mapError {
            try rawEngine.getAdhkarByIds(ids: ids).map { $0.toCoreModel() }
        }
    }

    public func adhkarShortenCategoryTitle(_ title: String) -> String {
        rawEngine.adhkarShortenCategoryTitle(title: title)
    }

    public func adhkarCountKey(dhikrId: String, superCategoryId: String?) throws -> String {
        try mapError {
            try rawEngine.adhkarCountKey(dhikrId: dhikrId, superCategoryId: superCategoryId)
        }
    }

    public func resetTasbih(
        dhikrId: String,
        superCategoryId: String?,
        dateYmd: String,
        nowMs: Int64
    ) throws {
        try mapError {
            try rawEngine.resetTasbih(
                dhikrId: dhikrId,
                superCategoryId: superCategoryId,
                dateYmd: dateYmd,
                nowMs: nowMs
            )
        }
    }

    public func resetAdhkarProgress(
        dhikrKey: String,
        time: BayaanCoreModels.LocalTimeContext
    ) throws {
        try mapError {
            try rawEngine.resetAdhkarProgress(dhikrKey: dhikrKey, time: time.toFfi())
        }
    }

    @discardableResult
    public func removeListeningHistoryEntry(id: String) throws -> Bool {
        try mapError {
            try rawEngine.removeListeningHistoryEntry(id: id)
        }
    }

    public func adhkarRestoreSession(
        _ session: BayaanCoreModels.AdhkarPlaybackSessionModel,
        tzOffsetSeconds: Int32,
        nowMs: Int64
    ) throws -> BayaanCoreModels.AdhkarPlaybackSessionModel? {
        try mapError {
            try rawEngine.adhkarRestoreSession(
                session: session.toFfi(),
                tzOffsetSeconds: tzOffsetSeconds,
                nowMs: nowMs
            )?.toCoreModel()
        }
    }

    public func adhkarSegmentTranslation(
        _ translation: String
    ) -> [BayaanCoreModels.AdhkarTranslationSegmentModel] {
        rawEngine.adhkarSegmentTranslation(translation: translation).map { $0.toCoreModel() }
    }

    public func adhkarTranslationCopyText(_ translation: String) -> String {
        rawEngine.adhkarTranslationCopyText(translation: translation)
    }

    public func adhkarCardLabel(arabic: String, translation: String?) -> String {
        rawEngine.adhkarCardLabel(arabic: arabic, translation: translation)
    }

    public func adhkarParseArabicSegments(
        arabic: String,
        quranRanges: [BayaanCoreModels.AdhkarTextRangeModel]
    ) -> [BayaanCoreModels.AdhkarArabicSegmentModel] {
        rawEngine.adhkarParseArabicSegments(
            arabic: arabic,
            quranRanges: quranRanges.map { $0.toFfi() }
        ).map { $0.toCoreModel() }
    }

    public func adhkarCopyText(_ arabic: String) -> String {
        rawEngine.adhkarCopyText(arabic: arabic)
    }

    public func adhkarPreviewText(_ arabic: String) -> String {
        rawEngine.adhkarPreviewText(arabic: arabic)
    }

    public func adhkarBuildPlayAllQueueForSuperCategory(
        _ superId: String
    ) throws -> BayaanCoreModels.AdhkarPlayAllQueueModel {
        try mapError {
            try rawEngine.adhkarBuildPlayAllQueueForSuperCategory(superId: superId).toCoreModel()
        }
    }

    public func adhkarBuildPlayAllQueueForTimeWindow(
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> BayaanCoreModels.AdhkarPlayAllQueueModel {
        try mapError {
            try rawEngine.adhkarBuildPlayAllQueueForTimeWindow(time: time.toFfi()).toCoreModel()
        }
    }

    public func adhkarBuildPlayAllQueueForSaved() throws -> BayaanCoreModels.AdhkarPlayAllQueueModel {
        try mapError {
            try rawEngine.adhkarBuildPlayAllQueueForSaved().toCoreModel()
        }
    }

    public func adhkarWidgetPeriod(
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> BayaanCoreModels.AdhkarTimeWindowKind {
        try mapError {
            try rawEngine.adhkarWidgetPeriod(time: time.toFfi()).toCoreModel()
        }
    }

    public func adhkarPeriodSpec(
        _ period: BayaanCoreModels.AdhkarTimeWindowKind
    ) -> BayaanCoreModels.AdhkarPeriodSpecModel {
        rawEngine.adhkarPeriodSpec(period: period.toFfi()).toCoreModel()
    }

    public func adhkarNextWindowBoundaryMs(
        time: BayaanCoreModels.LocalTimeContext
    ) throws -> Int64 {
        try mapError {
            try rawEngine.adhkarNextWindowBoundaryMs(time: time.toFfi())
        }
    }

    public func adhkarIsSessionExpired(
        listId: String,
        lastActiveAtMs: Int64,
        tzOffsetSeconds: Int32,
        nowMs: Int64
    ) -> Bool {
        rawEngine.adhkarIsSessionExpired(
            listId: listId,
            lastActiveAtMs: lastActiveAtMs,
            tzOffsetSeconds: tzOffsetSeconds,
            nowMs: nowMs
        )
    }

    public func adhkarPlayAllButtonState(
        session: BayaanCoreModels.AdhkarPlaybackSessionModel?,
        listId: String
    ) -> BayaanCoreModels.PlayAllButtonStateModel {
        rawEngine.adhkarPlayAllButtonState(
            session: session?.toFfi(),
            listId: listId
        ).toCoreModel()
    }

    public func adhkarReduceSession(
        state: BayaanCoreModels.AdhkarPlaybackSessionModel?,
        event: BayaanCoreModels.AdhkarSessionEventModel,
        nowMs: Int64
    ) -> BayaanCoreModels.AdhkarPlaybackSessionModel? {
        rawEngine.adhkarReduceSession(
            state: state?.toFfi(),
            event: event.toFfi(),
            nowMs: nowMs
        )?.toCoreModel()
    }

    // MARK: - M7: Strict Flat Bookmarks, 5-Color Highlights, Multi-Verse Notes, Collection & Loved

    @discardableResult
    public func addFlatBookmark(_ bookmark: BayaanCoreModels.FlatBookmarkModel) throws -> Bool {
        try mapError {
            try rawEngine.addFlatBookmark(bookmark: bookmark.toFfi())
        }
    }

    @discardableResult
    public func removeFlatBookmark(anchor: String) throws -> Bool {
        try mapError {
            try rawEngine.removeFlatBookmark(anchor: anchor)
        }
    }

    public func isFlatBookmarked(anchor: String) throws -> Bool {
        try mapError {
            try rawEngine.isFlatBookmarked(anchor: anchor)
        }
    }

    public func listFlatBookmarks() throws -> [BayaanCoreModels.FlatBookmarkModel] {
        try mapError {
            try rawEngine.listFlatBookmarks().map { $0.toCoreModel() }
        }
    }

    public func flatBookmarksForSurah(_ surah: UInt16) throws -> [BayaanCoreModels.FlatBookmarkModel] {
        try mapError {
            try rawEngine.flatBookmarksForSurah(surah: surah).map { $0.toCoreModel() }
        }
    }

    @discardableResult
    public func upsertAnnotatedHighlight(
        _ highlight: BayaanCoreModels.AnnotatedHighlightModel
    ) throws -> BayaanCoreModels.AnnotatedHighlightModel {
        try mapError {
            try rawEngine.upsertAnnotatedHighlight(highlight: highlight.toFfi()).toCoreModel()
        }
    }

    @discardableResult
    public func removeHighlightByAnchor(_ anchor: String) throws -> Bool {
        try mapError {
            try rawEngine.removeHighlightByAnchor(anchor: anchor)
        }
    }

    public func listAnnotatedHighlights() throws -> [BayaanCoreModels.AnnotatedHighlightModel] {
        try mapError {
            try rawEngine.listAnnotatedHighlights().map { $0.toCoreModel() }
        }
    }

    public func annotatedHighlightsForSurah(
        _ surah: UInt16
    ) throws -> [BayaanCoreModels.AnnotatedHighlightModel] {
        try mapError {
            try rawEngine.annotatedHighlightsForSurah(surah: surah).map { $0.toCoreModel() }
        }
    }

    public func applyAnnotationChanges(
        _ changes: BayaanCoreModels.AnnotationBatchChangesModel,
        nowMs: Int64
    ) throws {
        try mapError {
            try rawEngine.applyAnnotationChanges(changes: changes.toFfi(), nowMs: nowMs)
        }
    }

    public func addMultiVerseNote(_ note: BayaanCoreModels.MultiVerseNoteModel) throws {
        try mapError {
            try rawEngine.addMultiVerseNote(note: note.toFfi())
        }
    }

    @discardableResult
    public func updateNoteContent(id: String, content: String, updatedAtMs: Int64) throws -> Bool {
        try mapError {
            try rawEngine.updateNoteContent(id: id, content: content, updatedAtMs: updatedAtMs)
        }
    }

    @discardableResult
    public func deleteNote(id: String) throws -> Bool {
        try mapError {
            try rawEngine.deleteNote(id: id)
        }
    }

    public func getMultiVerseNote(id: String) throws -> BayaanCoreModels.MultiVerseNoteModel? {
        try mapError {
            try rawEngine.getMultiVerseNote(id: id)?.toCoreModel()
        }
    }

    public func listMultiVerseNotes() throws -> [BayaanCoreModels.MultiVerseNoteModel] {
        try mapError {
            try rawEngine.listMultiVerseNotes().map { $0.toCoreModel() }
        }
    }

    public func multiVerseNotesForVerse(anchor: String) throws -> [BayaanCoreModels.MultiVerseNoteModel] {
        try mapError {
            try rawEngine.multiVerseNotesForVerse(anchor: anchor).map { $0.toCoreModel() }
        }
    }

    public func multiVerseNotesCountForVerse(anchor: String) throws -> UInt32 {
        try mapError {
            try rawEngine.multiVerseNotesCountForVerse(anchor: anchor)
        }
    }

    public func multiVerseNotesForSurah(_ surah: UInt16) throws -> [BayaanCoreModels.MultiVerseNoteModel] {
        try mapError {
            try rawEngine.multiVerseNotesForSurah(surah: surah).map { $0.toCoreModel() }
        }
    }

    public func annotationsForSurah(
        _ surah: UInt16
    ) throws -> BayaanCoreModels.SurahAnnotationsBundleModel {
        try mapError {
            let b = try rawEngine.annotationsForSurah(surah: surah)
            return BayaanCoreModels.SurahAnnotationsBundleModel(
                bookmarks: b.bookmarks.map { $0.toCoreModel() },
                notes: b.notes.map { $0.toCoreModel() },
                highlights: b.highlights.map { $0.toCoreModel() }
            )
        }
    }

    public func collectionCounts() throws -> BayaanCoreModels.CollectionCountsModel {
        try mapError {
            let c = try rawEngine.collectionCounts()
            return BayaanCoreModels.CollectionCountsModel(
                playlists: c.playlists,
                favoriteReciters: c.favoriteReciters,
                downloads: c.downloads,
                lovedSurahs: c.lovedSurahs,
                bookmarks: c.bookmarks,
                notes: c.notes,
                uploads: c.uploads
            )
        }
    }

    public func setFavoriteRecitersBatch(reciterIds: [String], nowMs: Int64) throws {
        try mapError {
            try rawEngine.setFavoriteRecitersBatch(reciterIds: reciterIds, nowMs: nowMs)
        }
    }

    @discardableResult
    public func remapReciterId(
        oldId: String,
        newId: String
    ) throws -> BayaanCoreModels.ReciterRemapReportModel {
        try mapError {
            let r = try rawEngine.remapReciterId(oldId: oldId, newId: newId)
            return BayaanCoreModels.ReciterRemapReportModel(
                favoriteRecitersUpdated: r.favoriteRecitersUpdated,
                favoriteSurahsUpdated: r.favoriteSurahsUpdated,
                playlistItemsUpdated: r.playlistItemsUpdated,
                userUploadsUpdated: r.userUploadsUpdated,
                downloadedSurahsUpdated: r.downloadedSurahsUpdated
            )
        }
    }

    public func isLovedRecitation(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?
    ) throws -> Bool {
        try mapError {
            try rawEngine.isLovedRecitation(
                surahNumber: surahNumber,
                reciterId: reciterId,
                rewayatId: rewayatId,
                userRecitationId: userRecitationId
            )
        }
    }

    @discardableResult
    public func toggleLovedRecitation(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Int64
    ) throws -> Bool {
        try mapError {
            try rawEngine.toggleLovedRecitation(
                surahNumber: surahNumber,
                reciterId: reciterId,
                rewayatId: rewayatId,
                userRecitationId: userRecitationId,
                nowMs: nowMs
            )
        }
    }

    @discardableResult
    public func clearFavoriteSurahs() throws -> UInt32 {
        try mapError {
            try rawEngine.clearFavoriteSurahs()
        }
    }

    public func pickNextPlaylistColor(existingColors: [String]) -> String {
        rawEngine.pickNextPlaylistColor(existingColors: existingColors)
    }

    public func validatePlaylistName(_ name: String) throws -> String {
        try mapError {
            try rawEngine.validatePlaylistName(name: name)
        }
    }

    @discardableResult
    public func addPlaylistTrackDedup(
        _ track: BayaanCoreModels.PlaylistTrackRecord,
        nowMs: Int64
    ) throws -> Bool {
        try mapError {
            try rawEngine.addPlaylistTrackDedup(track: track.toFfi(), nowMs: nowMs)
        }
    }

    // MARK: - M7: Downloads Grouping, Queues, Deletion & 5-Segment Storage Bar

    public func listDownloadedSurahs() throws -> [BayaanCoreModels.DownloadedSurahModel] {
        try mapError {
            try rawEngine.listDownloadedSurahs().map { $0.toCoreModel() }
        }
    }

    public func upsertDownloadedSurah(_ download: BayaanCoreModels.DownloadedSurahModel) throws {
        try mapError {
            try rawEngine.upsertDownloadedSurah(download: download.toFfi())
        }
    }

    @discardableResult
    public func removeDownloadedSurah(
        reciterId: String,
        rewayatId: String,
        surahNumber: UInt16
    ) throws -> Bool {
        try mapError {
            try rawEngine.removeDownloadedSurah(
                reciterId: reciterId,
                rewayatId: rewayatId,
                surahNumber: surahNumber
            )
        }
    }

    public func groupDownloadsForView() throws -> [BayaanCoreModels.DownloadsListRowModel] {
        try mapError {
            try rawEngine.groupDownloadsForView().map { $0.toCoreModel() }
        }
    }

    public func downloadsForReciterSorted(
        reciterId: String
    ) throws -> [BayaanCoreModels.DownloadedSurahModel] {
        try mapError {
            try rawEngine.downloadsForReciterSorted(reciterId: reciterId).map { $0.toCoreModel() }
        }
    }

    public func buildDownloadsPlayAllQueue(
        documentsDir: String
    ) throws -> [BayaanCoreModels.DownloadQueueItemModel] {
        try mapError {
            try rawEngine.buildDownloadsPlayAllQueue(documentsDir: documentsDir).map { $0.toCoreModel() }
        }
    }

    public func buildReciterDownloadsPlayAllQueue(
        reciterId: String,
        documentsDir: String
    ) throws -> [BayaanCoreModels.DownloadQueueItemModel] {
        try mapError {
            try rawEngine.buildReciterDownloadsPlayAllQueue(
                reciterId: reciterId,
                documentsDir: documentsDir
            ).map { $0.toCoreModel() }
        }
    }

    public func buildReciterDownloadsQueueFromTrack(
        reciterId: String,
        surahNumber: UInt16,
        rewayatId: String,
        documentsDir: String
    ) throws -> [BayaanCoreModels.DownloadQueueItemModel] {
        try mapError {
            try rawEngine.buildReciterDownloadsQueueFromTrack(
                reciterId: reciterId,
                surahNumber: surahNumber,
                rewayatId: rewayatId,
                documentsDir: documentsDir
            ).map { $0.toCoreModel() }
        }
    }

    public func buildDownloadsShuffleQueue(
        reciterId: String?,
        documentsDir: String,
        seed: UInt64
    ) throws -> [BayaanCoreModels.DownloadQueueItemModel] {
        try mapError {
            try rawEngine.buildDownloadsShuffleQueue(
                reciterId: reciterId,
                documentsDir: documentsDir,
                seed: seed
            ).map { $0.toCoreModel() }
        }
    }

    @discardableResult
    public func deleteDownloadedSurahAndFiles(
        reciterId: String,
        rewayatId: String,
        surahNumber: UInt16,
        documentsDir: String
    ) throws -> BayaanCoreModels.DownloadDeleteReportModel {
        try mapError {
            try rawEngine.deleteDownloadedSurahAndFiles(
                reciterId: reciterId,
                rewayatId: rewayatId,
                surahNumber: surahNumber,
                documentsDir: documentsDir
            ).toCoreModel()
        }
    }

    @discardableResult
    public func deleteReciterDownloadsAndFiles(
        reciterId: String,
        documentsDir: String
    ) throws -> BayaanCoreModels.DownloadDeleteReportModel {
        try mapError {
            try rawEngine.deleteReciterDownloadsAndFiles(
                reciterId: reciterId,
                documentsDir: documentsDir
            ).toCoreModel()
        }
    }

    @discardableResult
    public func deleteAllDownloadsAndFiles(
        documentsDir: String
    ) throws -> BayaanCoreModels.DownloadDeleteReportModel {
        try mapError {
            try rawEngine.deleteAllDownloadsAndFiles(documentsDir: documentsDir).toCoreModel()
        }
    }

    public func computeDownloadsStorageBytes(documentsDir: String) throws -> UInt64 {
        try mapError {
            try rawEngine.computeDownloadsStorageBytes(documentsDir: documentsDir)
        }
    }

    public func computeCacheStorageBytes(cachesDir: String) -> UInt64 {
        rawEngine.computeCacheStorageBytes(cachesDir: cachesDir)
    }

    @discardableResult
    public func clearCacheDirectorySafe(cachesDir: String) throws -> UInt64 {
        try mapError {
            try rawEngine.clearCacheDirectorySafe(cachesDir: cachesDir)
        }
    }

    public func computeStorageBarSegments(
        _ breakdown: BayaanCoreModels.StorageUsageBreakdownInputModel
    ) -> BayaanCoreModels.StorageBarSegmentsModel {
        let s = rawEngine.computeStorageBarSegments(breakdown: breakdown.toFfi())
        return BayaanCoreModels.StorageBarSegmentsModel(
            otherAppsPct: s.otherAppsPct,
            downloadsPct: s.downloadsPct,
            uploadsPct: s.uploadsPct,
            cachePct: s.cachePct,
            freePct: s.freePct
        )
    }

    // MARK: - M7: Uploaded Audio Organize, Cascade, Orphans, Custom Reciters & ShareExtension

    public func listCustomReciters() throws -> [BayaanCoreModels.CustomReciterRecord] {
        try mapError {
            try rawEngine.listCustomReciters().map { item in
                BayaanCoreModels.CustomReciterRecord(
                    id: item.id,
                    name: item.name,
                    imageUri: item.imageUri,
                    createdAtMs: item.createdAtMs
                )
            }
        }
    }

    public func upsertCustomReciter(_ reciter: BayaanCoreModels.CustomReciterRecord) throws {
        try mapError {
            try rawEngine.upsertCustomReciter(
                reciter: FfiCustomReciter(
                    id: reciter.id,
                    name: reciter.name,
                    imageUri: reciter.imageUri,
                    createdAtMs: reciter.createdAtMs
                )
            )
        }
    }

    public func deleteCustomReciter(id: String) throws -> Bool {
        try mapError {
            try rawEngine.deleteCustomReciter(id: id)
        }
    }

    public func listUserUploadsByCustomReciter(
        _ customReciterId: String
    ) throws -> [BayaanCoreModels.UserUploadRecord] {
        try mapError {
            try rawEngine.listUserUploadsByCustomReciter(customReciterId: customReciterId).map {
                $0.toCoreModel()
            }
        }
    }

    public func listUserUploadsByType(
        _ uploadType: BayaanCoreModels.UserUploadTypeKind
    ) throws -> [BayaanCoreModels.UserUploadRecord] {
        try mapError {
            try rawEngine.listUserUploadsByType(uploadType: uploadType.toFfi()).map {
                $0.toCoreModel()
            }
        }
    }

    public func listOtherUserUploads() throws -> [BayaanCoreModels.UserUploadRecord] {
        try mapError {
            try rawEngine.listOtherUserUploads().map { $0.toCoreModel() }
        }
    }

    @discardableResult
    public func organizeUserUpload(
        uploadId: String,
        update: BayaanCoreModels.UserUploadOrganizeUpdateModel,
        nowMs: Int64
    ) throws -> BayaanCoreModels.UserUploadRecord? {
        try mapError {
            try rawEngine.organizeUserUpload(
                uploadId: uploadId,
                update: update.toFfi(),
                nowMs: nowMs
            )?.toCoreModel()
        }
    }

    @discardableResult
    public func deleteUserUploadsCascade(
        uploadIds: [String]
    ) throws -> BayaanCoreModels.UploadDeletionCascadeReportModel {
        try mapError {
            try rawEngine.deleteUserUploadsCascade(uploadIds: uploadIds).toCoreModel()
        }
    }

    @discardableResult
    public func deleteAllUserUploadsCascade() throws -> BayaanCoreModels.UploadDeletionCascadeReportModel {
        try mapError {
            try rawEngine.deleteAllUserUploadsCascade().toCoreModel()
        }
    }

    public func shouldRunUploadOrphanCheck(nowMs: Int64) throws -> Bool {
        try mapError {
            try rawEngine.shouldRunUploadOrphanCheck(nowMs: nowMs)
        }
    }

    public func markUploadOrphanCheckRan(nowMs: Int64) throws {
        try mapError {
            try rawEngine.markUploadOrphanCheckRan(nowMs: nowMs)
        }
    }

    public func detectOrphanUploadFiles(
        documentsDir: String
    ) throws -> BayaanCoreModels.UploadOrphanReportModel {
        try mapError {
            let r = try rawEngine.detectOrphanUploadFiles(documentsDir: documentsDir)
            return BayaanCoreModels.UploadOrphanReportModel(
                orphanPaths: r.orphanPaths,
                orphanBytes: r.orphanBytes,
                trackedFileCount: r.trackedFileCount,
                missingTrackedIds: r.missingTrackedIds,
                trackedTotalBytes: r.trackedTotalBytes
            )
        }
    }

    public func computeUploadsStorageBytes(documentsDir: String) throws -> UInt64 {
        try mapError {
            try rawEngine.computeUploadsStorageBytes(documentsDir: documentsDir)
        }
    }

    public func uploadRequiresLargeFileWarning(fileSizeBytes: UInt64) -> Bool {
        rawEngine.uploadRequiresLargeFileWarning(fileSizeBytes: fileSizeBytes)
    }

    public func parseShareExtensionHandoff(
        handoffUrl: String?,
        payloadJson: String
    ) throws -> BayaanCoreModels.ShareExtensionHandoffModel {
        try mapError {
            try rawEngine.parseShareExtensionHandoff(
                handoffUrl: handoffUrl,
                payloadJson: payloadJson
            ).toCoreModel()
        }
    }

    @discardableResult
    public func recordShareExtensionHandoff(
        id: String,
        handoff: BayaanCoreModels.ShareExtensionHandoffModel,
        receivedAtMs: Int64
    ) throws -> Bool {
        try mapError {
            try rawEngine.recordShareExtensionHandoff(
                id: id,
                handoff: handoff.toFfi(),
                receivedAtMs: receivedAtMs
            )
        }
    }

    public func listPendingShareExtensionHandoffs() throws -> [BayaanCoreModels.ShareExtensionHandoffRecordModel] {
        try mapError {
            try rawEngine.listPendingShareExtensionHandoffs().map {
                BayaanCoreModels.ShareExtensionHandoffRecordModel(
                    id: $0.id,
                    handoff: $0.handoff.toCoreModel(),
                    receivedAtMs: $0.receivedAtMs,
                    processedAtMs: $0.processedAtMs
                )
            }
        }
    }

    @discardableResult
    public func markShareExtensionHandoffProcessed(id: String, processedAtMs: Int64) throws -> Bool {
        try mapError {
            try rawEngine.markShareExtensionHandoffProcessed(id: id, processedAtMs: processedAtMs)
        }
    }

    public func shareExtensionPostImportAction(
        importedUploadIds: [String]
    ) -> BayaanCoreModels.ShareExtensionPostImportActionModel {
        switch rawEngine.shareExtensionPostImportAction(importedUploadIds: importedUploadIds) {
        case let .openOrganizeSheet(uploadId):
            return .openOrganizeSheet(uploadId: uploadId)
        case let .navigateToUploadsList(importedCount):
            return .navigateToUploadsList(importedCount: importedCount)
        case .none:
            return .none
        }
    }

    // MARK: - M7: Share Card Studio (2-Theme Dynamic-Height 1080px) & URL/Text Sharing

    public func verseShareText(
        rewayah: BayaanCoreModels.RewayahId,
        verseKey: BayaanCoreModels.VerseKey
    ) throws -> String {
        try mapError {
            try rawEngine.getVerseShareText(rewayah: rewayah.toFfi(), verseKey: verseKey.toFfi())
        }
    }

    public func studioFontFilenameForRewayah(
        rewayah: BayaanCoreModels.RewayahId,
        script: BayaanCoreModels.MushafScript?
    ) -> String {
        rawEngine.studioFontFilenameForRewayah(rewayah: rewayah.toFfi(), script: script?.toFfi())
    }

    public func planStudioShareCard(
        _ request: BayaanCoreModels.StudioShareCardRequestModel
    ) -> BayaanCoreModels.StudioShareCardPlanModel {
        BayaanFFI.planStudioShareCard(request: request.toFfi()).toCoreModel()
    }

    public func planStudioShareCardForRewayah(
        rewayah: BayaanCoreModels.RewayahId,
        request: BayaanCoreModels.StudioShareCardRequestModel
    ) -> BayaanCoreModels.StudioShareCardPlanModel {
        rawEngine.planStudioShareCardForRewayah(
            rewayah: rewayah.toFfi(),
            request: request.toFfi()
        ).toCoreModel()
    }

    public func studioShareCardColors(isDarkMode: Bool) -> BayaanCoreModels.StudioCardColorsModel {
        BayaanFFI.studioShareCardColors(isDarkMode: isDarkMode).toCoreModel()
    }

    public func studioQcfSurahNameChar(surahNumber: UInt16) -> String? {
        BayaanFFI.studioQcfSurahNameChar(surahNumber: surahNumber)
    }

    public func studioAddVerseMarker(_ text: String) -> String {
        BayaanFFI.studioAddVerseMarker(text: text)
    }

    public func shareStarburstPathData() -> String {
        BayaanFFI.shareStarburstPathData()
    }

    public func shareReciterUrl(slug: String) -> String {
        BayaanFFI.shareReciterUrl(slug: slug)
    }

    public func shareRecitationUrl(
        reciterSlug: String,
        surahNum: UInt16,
        rewayahId: String?,
        timestampSec: UInt64?
    ) -> String {
        BayaanFFI.shareRecitationUrl(
            reciterSlug: reciterSlug,
            surahNum: surahNum,
            rewayahId: rewayahId,
            timestampSec: timestampSec
        )
    }

    public func shareSurahUrl(surah: UInt16, ayah: UInt16?) -> String {
        BayaanFFI.shareSurahUrl(surah: surah, ayah: ayah)
    }

    public func shareVerseUrl(
        surah: UInt16,
        ayah: UInt16,
        isLightTheme: Bool,
        rewayah: String?
    ) -> String {
        BayaanFFI.shareVerseUrl(
            surah: surah,
            ayah: ayah,
            isLightTheme: isLightTheme,
            rewayah: rewayah
        )
    }

    public func shareAnchorUrl(
        anchorKey: String,
        isLightTheme: Bool,
        rewayah: String?
    ) -> String? {
        BayaanFFI.shareAnchorUrl(
            anchorKey: anchorKey,
            isLightTheme: isLightTheme,
            rewayah: rewayah
        )
    }

    public func shareMushafUrl(page: UInt16, isLightTheme: Bool) -> String {
        BayaanFFI.shareMushafUrl(page: page, isLightTheme: isLightTheme)
    }

    public func shareAdhkarUrl(superId: String) -> String {
        BayaanFFI.shareAdhkarUrl(superId: superId)
    }

    public func shareDhikrUrl(superId: String, dhikrId: String) -> String {
        BayaanFFI.shareDhikrUrl(superId: superId, dhikrId: dhikrId)
    }

    public func shareInferContentType(url: String) -> BayaanCoreModels.ShareUrlContentTypeKind {
        BayaanFFI.shareInferContentType(url: url).toCoreModel()
    }

    public func shareExtractSurahIdFromUrl(_ url: String) -> UInt16? {
        BayaanFFI.shareExtractSurahIdFromUrl(url: url)
    }

    public func shareFormatQuranTextCitation(
        verseRef: String,
        rewayahSlug: String?,
        rewayahShortLabel: String?
    ) -> String {
        BayaanFFI.shareFormatQuranTextCitation(
            verseRef: verseRef,
            rewayahSlug: rewayahSlug,
            rewayahShortLabel: rewayahShortLabel
        )
    }

    public func shareFormatAsTextMessage(
        verseTexts: [String],
        translation: String?,
        verseRef: String,
        rewayahSlug: String?,
        rewayahShortLabel: String?
    ) -> String {
        BayaanFFI.shareFormatAsTextMessage(
            verseTexts: verseTexts,
            translation: translation,
            verseRef: verseRef,
            rewayahSlug: rewayahSlug,
            rewayahShortLabel: rewayahShortLabel
        )
    }
}

// MARK: - 1:1 Bidirectional M5 / M6 / M7 / Studio Mappers

extension BayaanCoreModels.SurahSortModeKind {
    func toFfi() -> BayaanFFI.FfiSurahSortMode {
        switch self {
        case .asc: return .asc
        case .desc: return .desc
        case .revelation: return .revelation
        }
    }
}

extension BayaanFFI.FfiJuzHeaderSection {
    func toCoreModel() -> BayaanCoreModels.JuzHeaderSectionModel {
        BayaanCoreModels.JuzHeaderSectionModel(
            juz: juz,
            startPage: startPage,
            labelEn: labelEn,
            labelAr: labelAr,
            surahIds: surahIds
        )
    }
}

extension BayaanFFI.FfiSurahListRow {
    func toCoreModel() -> BayaanCoreModels.SurahListRowModel {
        switch self {
        case let .juzHeader(juz, startPage, labelEn, labelAr, key):
            return .juzHeader(
                juz: juz,
                startPage: startPage,
                labelEn: labelEn,
                labelAr: labelAr,
                key: key
            )
        case let .surahRow(surahIds, cells, hasJuzStarts, key):
            return .surahRow(
                surahIds: surahIds,
                cells: cells.map {
                    BayaanCoreModels.SurahRowCellModel(surahId: $0.surahId, juzStart: $0.juzStart)
                },
                hasJuzStarts: hasJuzStarts,
                key: key
            )
        }
    }
}

extension BayaanFFI.FfiBuiltSurahList {
    func toCoreModel() -> BayaanCoreModels.BuiltSurahListModel {
        BayaanCoreModels.BuiltSurahListModel(
            items: items.map { $0.toCoreModel() },
            stickyIndices: stickyIndices
        )
    }
}

extension BayaanFFI.SearchHit {
    func toCoreModel(pageNumber: UInt16) -> BayaanCoreModels.SearchHit {
        let vk = verseKey.toCoreModel()
        return BayaanCoreModels.SearchHit(
            verseKey: vk,
            arabicSnippet: snippet ?? vk.keyString,
            translationSnippet: "",
            pageNumber: pageNumber,
            score: score,
            matches: matches.map {
                BayaanCoreModels.SearchMatchSpanModel(position: $0.position, length: $0.length)
            }
        )
    }
}

extension BayaanFFI.FfiRootSearchHits {
    func toCoreModel(
        pageResolver: (BayaanCoreModels.VerseKey) -> UInt16
    ) -> BayaanCoreModels.QuranRootSearchHitsModel {
        BayaanCoreModels.QuranRootSearchHitsModel(
            root: root.toCoreModel(),
            lemmas: lemmas.map { $0.toCoreModel() },
            hits: hits.map { h in
                let vk = h.verseKey.toCoreModel()
                return h.toCoreModel(pageNumber: pageResolver(vk))
            }
        )
    }
}

extension BayaanFFI.FfiQuranRoot {
    func toCoreModel() -> BayaanCoreModels.QuranRootModel {
        BayaanCoreModels.QuranRootModel(id: id, root: root, words: words, ayahs: ayahs)
    }
}

extension BayaanFFI.FfiQuranLemma {
    func toCoreModel() -> BayaanCoreModels.QuranRootLemmaModel {
        BayaanCoreModels.QuranRootLemmaModel(
            id: id,
            rootId: rootId,
            lemma: lemma,
            words: words,
            ayahs: ayahs,
            postings: ""
        )
    }
}

extension BayaanFFI.FfiQuranSearchOutcome {
    func toCoreModel(
        pageResolver: (BayaanCoreModels.VerseKey) -> UInt16
    ) -> BayaanCoreModels.QuranSearchOutcomeModel {
        switch self {
        case .none:
            return .none
        case let .text(result, rootSuggestions):
            let kind: BayaanCoreModels.QuranTextMatchKindModel = result.kind == .phrase ? .phrase : .allWords
            let hits = result.hits.map { h -> BayaanCoreModels.SearchHit in
                let vk = h.verseKey.toCoreModel()
                return h.toCoreModel(pageNumber: pageResolver(vk))
            }
            return .text(
                result: BayaanCoreModels.QuranTextSearchResultModel(
                    kind: kind,
                    hits: hits,
                    ayahCount: result.ayahCount,
                    occurrenceCount: result.occurrenceCount
                ),
                rootSuggestions: rootSuggestions.map { $0.toCoreModel() }
            )
        case let .root(letters, candidates, result):
            let mappedResult: BayaanCoreModels.QuranRootSearchHitsModel? = result.map { r in
                BayaanCoreModels.QuranRootSearchHitsModel(
                    root: r.root.toCoreModel(),
                    lemmas: r.lemmas.map { $0.toCoreModel() },
                    hits: r.hits.map { h in
                        let vk = h.verseKey.toCoreModel()
                        return h.toCoreModel(pageNumber: pageResolver(vk))
                    }
                )
            }
            return .root(
                letters: letters,
                candidates: candidates.map { $0.toCoreModel() },
                result: mappedResult
            )
        }
    }
}

extension BayaanFFI.FfiUnifiedCatalogHit {
    func toCoreModel() -> BayaanCoreModels.UnifiedCatalogHitModel {
        switch self {
        case let .surah(surahId, score):
            return .surah(surahId: surahId, score: score)
        case let .reciter(reciterId, score):
            return .reciter(reciterId: reciterId, score: score)
        }
    }
}

extension BayaanFFI.FfiBentoColumn {
    func toCoreModel() -> BayaanCoreModels.BentoColumnKind {
        self == .left ? .left : .right
    }
}

extension BayaanFFI.FfiSystemPlaylistLocalizedMeta {
    func toCoreModel() -> BayaanCoreModels.SystemPlaylistLocalizedMetaModel {
        BayaanCoreModels.SystemPlaylistLocalizedMetaModel(
            id: id,
            titleEn: titleEn,
            subtitleEn: subtitleEn,
            descriptionEn: descriptionEn,
            titleAr: titleAr,
            subtitleAr: subtitleAr,
            descriptionAr: descriptionAr,
            backgroundColor: backgroundColor,
            surahIds: surahIds,
            heightMultiplier: heightMultiplier,
            column: column.toCoreModel(),
            order: order,
            estimatedDurationSecs: estimatedDurationSecs
        )
    }
}

extension BayaanCoreModels.RecentSearchItemKindModel {
    func toFfi() -> BayaanFFI.FfiRecentSearchItemKind {
        switch self {
        case .surah: return .surah
        case .reciter: return .reciter
        case .verse: return .verse
        }
    }
}

extension BayaanFFI.FfiRecentSearchItemKind {
    func toCoreModel() -> BayaanCoreModels.RecentSearchItemKindModel {
        switch self {
        case .surah: return .surah
        case .reciter: return .reciter
        case .verse: return .verse
        }
    }
}

extension BayaanCoreModels.RecentSearchItemModel {
    func toFfi() -> BayaanFFI.FfiRecentSearchItem {
        BayaanFFI.FfiRecentSearchItem(
            kind: kind.toFfi(),
            targetId: targetId,
            positions: positions,
            displayLabel: displayLabel,
            payloadJson: payloadJson,
            timestampMs: timestampMs
        )
    }
}

extension BayaanFFI.FfiRecentSearchItem {
    func toCoreModel() -> BayaanCoreModels.RecentSearchItemModel {
        BayaanCoreModels.RecentSearchItemModel(
            kind: kind.toCoreModel(),
            targetId: targetId,
            positions: positions,
            displayLabel: displayLabel,
            payloadJson: payloadJson,
            timestampMs: timestampMs
        )
    }
}

// MARK: - M6 Home Feed & Adhkar Mappers

extension BayaanCoreModels.HomeShelfKindModel {
    func toFfi() -> BayaanFFI.FfiHomeShelfKind {
        switch self {
        case .continueListening: return .continueListening
        case .newToQuran: return .newToQuran
        case .favorites: return .favorites
        case .featured: return .featured
        case .adhkar: return .adhkar
        case .followAlong: return .followAlong
        case .playlists: return .playlists
        case .exclusives: return .exclusives
        case .tajweed: return .tajweed
        case .memorization: return .memorization
        case .rewayat: return .rewayat
        case .collection: return .collection
        }
    }
}

extension BayaanFFI.FfiHomeShelfKind {
    func toCoreModel() -> BayaanCoreModels.HomeShelfKindModel {
        switch self {
        case .continueListening: return .continueListening
        case .newToQuran: return .newToQuran
        case .favorites: return .favorites
        case .featured: return .featured
        case .adhkar: return .adhkar
        case .followAlong: return .followAlong
        case .playlists: return .playlists
        case .exclusives: return .exclusives
        case .tajweed: return .tajweed
        case .memorization: return .memorization
        case .rewayat: return .rewayat
        case .collection: return .collection
        }
    }
}

extension BayaanFFI.FfiHomeShelfVariant {
    func toCoreModel() -> BayaanCoreModels.HomeShelfVariantModel {
        switch self {
        case .recent: return .recent
        case .default: return .default
        case .circular: return .circular
        case .adhkarHorizontal: return .adhkarHorizontal
        case .playlist: return .playlist
        case .featured: return .featured
        case .rewayat: return .rewayat
        }
    }
}

extension BayaanFFI.FfiHeroColorTheme {
    func toCoreModel() -> BayaanCoreModels.HeroColorThemeModel {
        BayaanCoreModels.HeroColorThemeModel(
            key: key,
            bgStart: bgStart,
            bgEnd: bgEnd,
            bgLightStart: bgLightStart,
            bgLightEnd: bgLightEnd,
            accent: accent,
            accentLight: accentLight,
            accentDim: accentDim,
            accentDark: accentDark
        )
    }
}

extension BayaanFFI.FfiSurahMeshPalette {
    func toCoreModel() -> BayaanCoreModels.SurahMeshPaletteModel {
        BayaanCoreModels.SurahMeshPaletteModel(index: index, name: name, colors: colors)
    }
}

extension BayaanCoreModels.HomePinnedKindModel {
    func toFfi() -> BayaanFFI.FfiHomePinnedKind {
        switch self {
        case .activeAdhkarSession: return .activeAdhkarSession
        case .readingBookmark: return .readingBookmark
        case .savedAdhkarCollection: return .savedAdhkarCollection
        case .custom: return .custom
        }
    }
}

extension BayaanFFI.FfiHomePinnedKind {
    func toCoreModel() -> BayaanCoreModels.HomePinnedKindModel {
        switch self {
        case .activeAdhkarSession: return .activeAdhkarSession
        case .readingBookmark: return .readingBookmark
        case .savedAdhkarCollection: return .savedAdhkarCollection
        case .custom: return .custom
        }
    }
}

extension BayaanCoreModels.HomeFeedOptionsModel {
    func toFfi() -> BayaanFFI.FfiHomeFeedOptions {
        BayaanFFI.FfiHomeFeedOptions(
            sessionSeed: sessionSeed,
            recitersViewOpenCount: recitersViewOpenCount,
            timestampsRegistryLoaded: timestampsRegistryLoaded,
            activeAdhkarSession: activeAdhkarSession.map {
                BayaanFFI.FfiActiveAdhkarSessionSummary(
                    listId: $0.listId,
                    listTitle: $0.listTitle,
                    dhikrId: $0.dhikrId,
                    currentIndex: $0.currentIndex,
                    totalItems: $0.totalItems,
                    isPlaying: $0.isPlaying
                )
            },
            isAudioPlaying: isAudioPlaying,
            rowConfig: rowConfig?.map {
                BayaanFFI.FfiHomeRowConfigEntry(kind: $0.kind.toFfi(), enabled: $0.enabled)
            },
            lastCompletedRecitation: lastCompletedRecitation.map {
                BayaanFFI.FfiLastCompletedRecitation(
                    reciterId: $0.reciterId,
                    rewayatId: $0.rewayatId,
                    surahId: $0.surahId,
                    availableSurahIds: $0.availableSurahIds
                )
            },
            customPinnedItems: customPinnedItems.map {
                BayaanFFI.FfiHomePinnedItem(
                    id: $0.id,
                    kind: $0.kind.toFfi(),
                    title: $0.title,
                    subtitle: $0.subtitle,
                    route: $0.route
                )
            },
            recentLimit: recentLimit
        )
    }
}

extension BayaanCoreModels.SuperCategorySectionModel {
    func toFfi() -> BayaanFFI.FfiSuperCategorySection {
        self == .main ? .main : .other
    }
}

extension BayaanFFI.FfiSuperCategorySection {
    func toCoreModel() -> BayaanCoreModels.SuperCategorySectionModel {
        self == .main ? .main : .other
    }
}

extension BayaanFFI.FfiAdhkarSuperCategory {
    func toCoreModel() -> BayaanCoreModels.AdhkarSuperCategoryModel {
        BayaanCoreModels.AdhkarSuperCategoryModel(
            id: id,
            title: title,
            arabicTitle: arabicTitle,
            color: color,
            heightMultiplier: heightMultiplier,
            column: column.toCoreModel(),
            sortOrder: sortOrder,
            section: section.toCoreModel(),
            categoryIds: categoryIds,
            dhikrIds: dhikrIds,
            audioOverrides: audioOverrides,
            itemCount: itemCount
        )
    }
}

extension BayaanFFI.FfiHomeRichFeed {
    func toCoreModel() -> BayaanCoreModels.HomeRichFeedModel {
        let b = heroCards.browseAllHero
        let r = heroCards.randomRecitationHero
        let a = heroCards.allSurahsHero
        let cr = heroCards.continueReadingHero
        let sa = heroCards.savedAdhkarHero

        let heroBundle = BayaanCoreModels.HomeHeroBundleModel(
            sessionSeed: heroCards.sessionSeed,
            sharedTheme: heroCards.sharedTheme.toCoreModel(),
            browseAllHero: BayaanCoreModels.BrowseAllHeroCardModel(
                route: b.route,
                heightPt: b.heightPt,
                borderRadiusPt: b.borderRadiusPt,
                variantIndex: b.variantIndex,
                titleI18nKey: b.titleI18nKey,
                titleEn: b.titleEn,
                labelI18nKey: b.labelI18nKey,
                labelEn: b.labelEn,
                theme: b.theme.toCoreModel(),
                animatedColumnCount: b.animatedColumnCount
            ),
            randomRecitationHero: BayaanCoreModels.RandomRecitationHeroCardModel(
                heightPt: r.heightPt,
                borderRadiusPt: r.borderRadiusPt,
                paddingPt: r.paddingPt,
                backgroundDesign: r.backgroundDesign,
                darkBaseHex: r.darkBaseHex,
                lightBaseHex: r.lightBaseHex,
                variantIndex: r.variantIndex,
                labelEn: r.labelEn,
                subtitleEn: r.subtitleEn,
                picksCount: r.picksCount
            ),
            allSurahsHero: BayaanCoreModels.AllSurahsHeroCardModel(
                route: a.route,
                borderRadiusPt: a.borderRadiusPt,
                paddingPt: a.paddingPt,
                defaultSeedId: a.defaultSeedId,
                titleI18nKey: a.titleI18nKey,
                titleEn: a.titleEn,
                subtitleI18nKey: a.subtitleI18nKey,
                subtitleEn: a.subtitleEn,
                gradientColors: a.gradientColors
            ),
            continueReadingHero: BayaanCoreModels.ContinueReadingHeroCardModel(
                isContinueReading: cr.isContinueReading,
                headerLabel: cr.headerLabel,
                surahId: cr.surahId,
                surahName: cr.surahName,
                surahNameArabic: cr.surahNameArabic,
                translatedNameEnglish: cr.translatedNameEnglish,
                versesCount: cr.versesCount,
                revelationPlace: cr.revelationPlace == .makkah ? .makkah : .madinah,
                resumePage: cr.resumePage,
                route: cr.route,
                heightPt: cr.heightPt,
                borderRadiusPt: cr.borderRadiusPt,
                theme: cr.theme.toCoreModel(),
                meshPalette: cr.meshPalette.toCoreModel()
            ),
            savedAdhkarHero: sa.map {
                BayaanCoreModels.SavedAdhkarHeroCardModel(
                    savedCount: $0.savedCount,
                    titleEn: $0.titleEn,
                    subtitleEn: $0.subtitleEn,
                    route: $0.route,
                    heightPt: $0.heightPt,
                    borderRadiusPt: $0.borderRadiusPt,
                    theme: $0.theme.toCoreModel()
                )
            }
        )

        let dayPart: BayaanCoreModels.LocalDayPartModel
        switch situational.dayPart {
        case .morning: dayPart = .morning
        case .afternoon: dayPart = .afternoon
        case .evening: dayPart = .evening
        case .night: dayPart = .night
        }

        let nowMode: BayaanCoreModels.BayaanNowModeModel
        switch situational.bayaanNowMode {
        case .listening: nowMode = .listening
        case .morningAdhkar: nowMode = .morningAdhkar
        case .eveningAdhkar: nowMode = .eveningAdhkar
        case .bedtime: nowMode = .bedtime
        }

        let sitModel = BayaanCoreModels.HomeSituationalContextModel(
            dayPart: dayPart,
            isFridayKahfWindow: situational.isFridayKahfWindow,
            isBedtimeMulkWindow: situational.isBedtimeMulkWindow,
            surahOfTheDay: situational.surahOfTheDay,
            situationalSurah: situational.situationalSurah.map {
                BayaanCoreModels.SituationalSurahPromptModel(surah: $0.surah, reasonKey: $0.reasonKey)
            },
            adhkarClockWindow: situational.adhkarClockWindow.toCoreModel(),
            adhkarWidgetPeriod: situational.adhkarWidgetPeriod.toCoreModel(),
            situationalAdhkarSuperId: situational.situationalAdhkarSuperId,
            bayaanNowMode: nowMode,
            bayaanNowRelevance: situational.bayaanNowRelevance,
            situationalPicks: situational.situationalPicks.map { pick in
                let target: BayaanCoreModels.SituationalPickTargetModel
                switch pick.target {
                case let .surah(surahId, reciterId, rewayatId):
                    target = .surah(surahId: surahId, reciterId: reciterId, rewayatId: rewayatId)
                case let .systemPlaylist(playlistId, surahIds, color):
                    target = .systemPlaylist(playlistId: playlistId, surahIds: surahIds, color: color)
                }
                return BayaanCoreModels.SituationalPickModel(
                    id: pick.id,
                    title: pick.title,
                    subtitle: pick.subtitle,
                    priority: pick.priority,
                    target: target
                )
            },
            situationalAdhkarOrder: situational.situationalAdhkarOrder,
            situationalPlaylistOrder: situational.situationalPlaylistOrder.map {
                BayaanCoreModels.HomeSystemPlaylistModel(
                    id: $0.id,
                    title: $0.title,
                    subtitle: $0.subtitle,
                    description: $0.description,
                    backgroundColor: $0.backgroundColor,
                    surahIds: $0.surahIds
                )
            },
            situationalReciters: situational.situationalReciters.map { $0.toCoreModel() }
        )

        return BayaanCoreModels.HomeRichFeedModel(
            localYmd: localYmd,
            generatedAtMs: generatedAtMs,
            sessionSeed: sessionSeed,
            heroCards: heroBundle,
            situational: sitModel,
            continueReading: continueReading.map {
                BayaanCoreModels.ContinueReadingStateModel(
                    surahId: $0.surahId,
                    surahName: $0.surahName,
                    surahNameArabic: $0.surahNameArabic,
                    ayah: $0.ayah,
                    page: $0.page,
                    juz: $0.juz,
                    updatedAtMs: $0.updatedAtMs
                )
            },
            recentActivity: recentActivity.map {
                BayaanCoreModels.HomeRecentActivityItemModel(
                    entry: $0.entry.toCoreModel(),
                    remainingLabel: $0.remainingLabel,
                    progressFraction: $0.progressFraction
                )
            },
            pinnedItems: pinnedItems.map {
                BayaanCoreModels.HomePinnedItemModel(
                    id: $0.id,
                    kind: $0.kind.toCoreModel(),
                    title: $0.title,
                    subtitle: $0.subtitle,
                    route: $0.route
                )
            },
            shelves: shelves.map { s in
                BayaanCoreModels.HomeRichShelfModel(
                    order: s.order,
                    id: s.id,
                    kind: s.kind.toCoreModel(),
                    titleI18nKey: s.titleI18nKey,
                    titleEn: s.titleEn,
                    variant: s.variant.toCoreModel(),
                    enabled: s.enabled,
                    isVisible: s.isVisible,
                    headerAction: s.headerAction.map {
                        BayaanCoreModels.HomeShelfActionModel(
                            labelI18nKey: $0.labelI18nKey,
                            labelEn: $0.labelEn,
                            route: $0.route
                        )
                    },
                    cardMetricsPhone: BayaanCoreModels.HomeShelfCardMetricsModel(
                        widthPt: s.cardMetricsPhone.widthPt,
                        heightPt: s.cardMetricsPhone.heightPt,
                        borderRadiusPt: s.cardMetricsPhone.borderRadiusPt
                    ),
                    showAdhkarSessionTile: s.showAdhkarSessionTile,
                    reciters: s.reciters.map { $0.toCoreModel() },
                    userPlaylists: s.userPlaylists.map { $0.toCoreModel() },
                    adhkarCategories: s.adhkarCategories.map { $0.toCoreModel() },
                    rewayat: s.rewayat.map {
                        BayaanCoreModels.HomeRewayahCardModel(
                            slug: $0.slug,
                            displayName: $0.displayName,
                            canonicalName: $0.canonicalName,
                            teacher: $0.teacher,
                            student: $0.student,
                            mushafRewayah: $0.mushafRewayah?.toCoreModel(),
                            reciterCount: $0.reciterCount
                        )
                    },
                    listeningHistory: s.listeningHistory.map { $0.toCoreModel() }
                )
            }
        )
    }
}

extension BayaanCoreModels.HomeCardOptionsInputModel {
    func toFfi() -> BayaanFFI.FfiHomeCardOptionsInput {
        BayaanFFI.FfiHomeCardOptionsInput(
            reciterId: reciterId,
            reciterName: reciterName,
            surahId: surahId,
            surahName: surahName,
            rewayatId: rewayatId,
            userRecitationId: userRecitationId,
            uploadResolved: uploadResolved,
            uploadReciterId: uploadReciterId,
            uploadSurahId: uploadSurahId,
            isFavoriteReciter: isFavoriteReciter,
            isLoved: isLoved,
            variant: variant == .recent ? .recent : .reciter
        )
    }
}

extension BayaanFFI.FfiHomeCardOptionsPlan {
    func toCoreModel() -> BayaanCoreModels.HomeCardOptionsPlanModel {
        BayaanCoreModels.HomeCardOptionsPlanModel(
            title: title,
            subtitle: subtitle,
            isUpload: isUpload,
            canAddToQueue: canAddToQueue,
            canUseReciter: canUseReciter,
            canUseRecitation: canUseRecitation,
            canShare: canShare,
            actions: actions.map { action in
                let actionId: BayaanCoreModels.HomeCardActionIdModel
                switch action.id {
                case .continue: actionId = .continue
                case .queue: actionId = .queue
                case .reciter: actionId = .reciter
                case .favorite: actionId = .favorite
                case .love: actionId = .love
                case .collection: actionId = .collection
                case .share: actionId = .share
                case .remove: actionId = .remove
                }
                return BayaanCoreModels.HomeCardActionModel(
                    id: actionId,
                    labelEn: action.labelEn,
                    sfSymbol: action.sfSymbol,
                    destructive: action.destructive
                )
            }
        )
    }
}

extension BayaanCoreModels.AdhkarTimeWindowKind {
    func toFfi() -> BayaanFFI.AdhkarTimeWindow {
        self == .morning ? .morning : .evening
    }
}

extension BayaanFFI.FfiResolvedAdhkarAudio {
    func toCoreModel() -> BayaanCoreModels.ResolvedAdhkarAudioModel {
        BayaanCoreModels.ResolvedAdhkarAudioModel(
            dhikrId: dhikrId,
            superCategoryId: superCategoryId,
            audioFile: audioFile,
            defaultAudioFile: defaultAudioFile,
            remoteUrl: remoteUrl,
            isOverride: isOverride,
            isBundled: isBundled,
            isEveningFile: isEveningFile
        )
    }
}

extension BayaanFFI.FfiAdhkarAudioAudit {
    func toCoreModel() -> BayaanCoreModels.AdhkarAudioAuditModel {
        BayaanCoreModels.AdhkarAudioAuditModel(
            totalBundledMp3s: totalBundledMp3s,
            regularMp3s: regularMp3s,
            eveningMp3s: eveningMp3s,
            activeEveningOverrides: activeEveningOverrides,
            eveningVariantRowMp3s: eveningVariantRowMp3s,
            referencedUniqueMp3s: referencedUniqueMp3s,
            dhikrWithMissingAudioFile: dhikrWithMissingAudioFile,
            unbundledReferencedFiles: unbundledReferencedFiles,
            unreferencedBundledFiles: unreferencedBundledFiles
        )
    }
}

extension BayaanFFI.FfiAdhkarIllustrationSet {
    func toCoreModel() -> BayaanCoreModels.AdhkarIllustrationSetModel {
        BayaanCoreModels.AdhkarIllustrationSetModel(
            superCategoryId: superCategoryId,
            darkKey: darkKey,
            lightKey: lightKey,
            darkAssetPath: darkAssetPath,
            lightAssetPath: lightAssetPath
        )
    }
}

extension BayaanFFI.FfiAdhkarPeriodSpec {
    func toCoreModel() -> BayaanCoreModels.AdhkarPeriodSpecModel {
        BayaanCoreModels.AdhkarPeriodSpecModel(
            period: period.toCoreModel(),
            superCategoryId: superCategoryId,
            title: title,
            arabicTitle: arabicTitle,
            featuredDhikrIds: featuredDhikrIds
        )
    }
}

extension BayaanCoreModels.AdhkarTextRangeModel {
    func toFfi() -> BayaanFFI.FfiAdhkarTextRange {
        BayaanFFI.FfiAdhkarTextRange(start: start, end: end)
    }
}

extension BayaanFFI.FfiAdhkarArabicSegment {
    func toCoreModel() -> BayaanCoreModels.AdhkarArabicSegmentModel {
        let mappedKind: BayaanCoreModels.AdhkarSegmentKindModel
        switch kind {
        case .dhikr: mappedKind = .dhikr
        case .narration: mappedKind = .narration
        case .addition: mappedKind = .addition
        }
        return BayaanCoreModels.AdhkarArabicSegmentModel(
            kind: mappedKind,
            text: text,
            quranIndex: quranIndex
        )
    }
}

extension BayaanFFI.FfiAdhkarQuranPassages {
    func toCoreModel() -> BayaanCoreModels.AdhkarQuranPassagesModel {
        BayaanCoreModels.AdhkarQuranPassagesModel(
            dhikrId: dhikrId,
            ranges: ranges.map { BayaanCoreModels.AdhkarTextRangeModel(start: $0.start, end: $0.end) },
            spans: spans.map {
                BayaanCoreModels.AdhkarQuranSpanModel(
                    surah: $0.surah,
                    ayahFrom: $0.ayahFrom,
                    ayahTo: $0.ayahTo,
                    wordFrom: $0.wordFrom,
                    wordTo: $0.wordTo
                )
            }
        )
    }
}

extension BayaanFFI.FfiAdhkarPlayAllItem {
    func toCoreModel() -> BayaanCoreModels.AdhkarPlayAllItemModel {
        BayaanCoreModels.AdhkarPlayAllItemModel(
            index: index,
            dhikrId: dhikrId,
            categoryId: categoryId,
            audioFile: audioFile,
            remoteUrl: remoteUrl,
            playable: playable,
            repeatCount: repeatCount,
            preview: preview
        )
    }
}

extension BayaanCoreModels.AdhkarPlayAllItemModel {
    func toFfi() -> BayaanFFI.FfiAdhkarPlayAllItem {
        BayaanFFI.FfiAdhkarPlayAllItem(
            index: index,
            dhikrId: dhikrId,
            categoryId: categoryId,
            audioFile: audioFile,
            remoteUrl: remoteUrl,
            playable: playable,
            repeatCount: repeatCount,
            preview: preview
        )
    }
}

extension BayaanFFI.FfiAdhkarPlayAllQueue {
    func toCoreModel() -> BayaanCoreModels.AdhkarPlayAllQueueModel {
        BayaanCoreModels.AdhkarPlayAllQueueModel(
            listId: listId,
            listTitle: listTitle,
            listArabicTitle: listArabicTitle,
            items: items.map { $0.toCoreModel() },
            playableCount: playableCount,
            firstPlayableIndex: firstPlayableIndex
        )
    }
}

extension BayaanCoreModels.AdhkarPlayAllQueueModel {
    func toFfi() -> BayaanFFI.FfiAdhkarPlayAllQueue {
        BayaanFFI.FfiAdhkarPlayAllQueue(
            listId: listId,
            listTitle: listTitle,
            listArabicTitle: listArabicTitle,
            items: items.map { $0.toFfi() },
            playableCount: playableCount,
            firstPlayableIndex: firstPlayableIndex
        )
    }
}

extension BayaanFFI.FfiPlayAllButtonState {
    func toCoreModel() -> BayaanCoreModels.PlayAllButtonStateModel {
        switch self {
        case .idle: return .idle
        case .playing: return .playing
        case .paused: return .paused
        }
    }
}

extension BayaanFFI.FfiAdhkarPlaybackSession {
    func toCoreModel() -> BayaanCoreModels.AdhkarPlaybackSessionModel {
        let mappedStatus: BayaanCoreModels.AdhkarPlaybackStatusModel
        switch status {
        case .loading: mappedStatus = .loading
        case .playing: mappedStatus = .playing
        case .paused: mappedStatus = .paused
        }
        return BayaanCoreModels.AdhkarPlaybackSessionModel(
            listId: listId,
            listTitle: listTitle,
            items: items.map { $0.toCoreModel() },
            index: index,
            mode: mode == .single ? .single : .all,
            loopSingle: loopSingle,
            status: mappedStatus,
            error: error,
            trackToken: trackToken,
            positionSec: positionSec,
            durationSec: durationSec,
            lastActiveAtMs: lastActiveAtMs
        )
    }
}

extension BayaanCoreModels.AdhkarPlaybackSessionModel {
    func toFfi() -> BayaanFFI.FfiAdhkarPlaybackSession {
        let mappedStatus: BayaanFFI.FfiAdhkarPlaybackStatus
        switch status {
        case .loading: mappedStatus = .loading
        case .playing: mappedStatus = .playing
        case .paused: mappedStatus = .paused
        }
        return BayaanFFI.FfiAdhkarPlaybackSession(
            listId: listId,
            listTitle: listTitle,
            items: items.map { $0.toFfi() },
            index: index,
            mode: mode == .single ? .single : .all,
            loopSingle: loopSingle,
            status: mappedStatus,
            error: error,
            trackToken: trackToken,
            positionSec: positionSec,
            durationSec: durationSec,
            lastActiveAtMs: lastActiveAtMs
        )
    }
}

extension BayaanCoreModels.AdhkarSessionEventModel {
    func toFfi() -> BayaanFFI.FfiAdhkarSessionEvent {
        switch self {
        case let .pressCard(queue, index, loopSingle):
            return .pressCard(queue: queue.toFfi(), index: index, loopSingle: loopSingle)
        case let .pressPlayAll(queue):
            return .pressPlayAll(queue: queue.toFfi())
        case let .swipedTo(listId, dhikrId):
            return .swipedTo(listId: listId, dhikrId: dhikrId)
        case let .trackSkipped(listId, dhikrId):
            return .trackSkipped(listId: listId, dhikrId: dhikrId)
        case let .trackEnded(token):
            return .trackEnded(token: token)
        case .toggle:
            return .toggle
        case .stop:
            return .stop
        case .toggleLoop:
            return .toggleLoop
        case let .playStarted(token):
            return .playStarted(token: token)
        case let .playFailed(token):
            return .playFailed(token: token)
        case .playerPaused:
            return .playerPaused
        case .playerResumed:
            return .playerResumed
        case .otherAudioStarted:
            return .otherAudioStarted
        case let .positionSaved(positionSec, durationSec):
            return .positionSaved(positionSec: positionSec, durationSec: durationSec)
        case let .restored(session):
            return .restored(session: session?.toFfi())
        }
    }
}

// MARK: - M7 Collection, Downloads, Uploads & Studio Share Card Mappers

extension BayaanCoreModels.HighlightColorKind {
    func toFfi() -> BayaanFFI.FfiHighlightColor {
        switch self {
        case .yellow: return .yellow
        case .green: return .green
        case .blue: return .blue
        case .orange: return .orange
        case .purple: return .purple
        }
    }
}

extension BayaanFFI.FfiHighlightColor {
    func toCoreModel() -> BayaanCoreModels.HighlightColorKind {
        switch self {
        case .yellow: return .yellow
        case .green: return .green
        case .blue: return .blue
        case .orange: return .orange
        case .purple: return .purple
        }
    }
}

extension BayaanCoreModels.FlatBookmarkModel {
    func toFfi() -> BayaanFFI.FfiFlatBookmark {
        BayaanFFI.FfiFlatBookmark(
            id: id,
            verseKey: verseKey,
            surahNumber: surahNumber,
            ayahNumber: ayahNumber,
            pageNumber: pageNumber,
            label: label,
            rewayahId: rewayahId.toFfi(),
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanFFI.FfiFlatBookmark {
    func toCoreModel() -> BayaanCoreModels.FlatBookmarkModel {
        BayaanCoreModels.FlatBookmarkModel(
            id: id,
            verseKey: verseKey,
            surahNumber: surahNumber,
            ayahNumber: ayahNumber,
            pageNumber: pageNumber,
            label: label,
            rewayahId: rewayahId.toCoreModel(),
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanCoreModels.MultiVerseNoteModel {
    func toFfi() -> BayaanFFI.FfiMultiVerseNote {
        BayaanFFI.FfiMultiVerseNote(
            id: id,
            verseKey: verseKey,
            surahNumber: surahNumber,
            ayahNumber: ayahNumber,
            content: content,
            verseKeys: verseKeys,
            tags: tags,
            rewayahId: rewayahId.toFfi(),
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanFFI.FfiMultiVerseNote {
    func toCoreModel() -> BayaanCoreModels.MultiVerseNoteModel {
        BayaanCoreModels.MultiVerseNoteModel(
            id: id,
            verseKey: verseKey,
            surahNumber: surahNumber,
            ayahNumber: ayahNumber,
            content: content,
            verseKeys: verseKeys,
            tags: tags,
            rewayahId: rewayahId.toCoreModel(),
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanCoreModels.AnnotatedHighlightModel {
    func toFfi() -> BayaanFFI.FfiAnnotatedHighlight {
        BayaanFFI.FfiAnnotatedHighlight(
            id: id,
            verseKey: verseKey,
            surahNumber: surahNumber,
            ayahNumber: ayahNumber,
            color: color.toFfi(),
            pageNumber: pageNumber,
            rewayahId: rewayahId.toFfi(),
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanFFI.FfiAnnotatedHighlight {
    func toCoreModel() -> BayaanCoreModels.AnnotatedHighlightModel {
        BayaanCoreModels.AnnotatedHighlightModel(
            id: id,
            verseKey: verseKey,
            surahNumber: surahNumber,
            ayahNumber: ayahNumber,
            color: color.toCoreModel(),
            pageNumber: pageNumber,
            rewayahId: rewayahId.toCoreModel(),
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanCoreModels.AnnotationBatchChangesModel {
    func toFfi() -> BayaanFFI.FfiAnnotationBatchChanges {
        BayaanFFI.FfiAnnotationBatchChanges(
            removeBookmarks: removeBookmarks,
            addBookmarks: addBookmarks.map {
                BayaanFFI.FfiAnnotationBatchBookmark(
                    verseKey: $0.verseKey,
                    pageNumber: $0.pageNumber,
                    label: $0.label,
                    rewayahId: $0.rewayahId.toFfi()
                )
            },
            removeHighlights: removeHighlights,
            upsertHighlights: upsertHighlights.map {
                BayaanFFI.FfiAnnotationBatchHighlight(
                    verseKey: $0.verseKey,
                    color: $0.color.toFfi(),
                    pageNumber: $0.pageNumber,
                    rewayahId: $0.rewayahId.toFfi(),
                    createdAtOf: $0.createdAtOf
                )
            }
        )
    }
}

extension BayaanCoreModels.UserUploadTypeKind {
    func toFfi() -> BayaanFFI.FfiUserUploadType {
        self == .surah ? .surah : .other
    }
}

extension BayaanFFI.FfiUserUploadType {
    func toCoreModel() -> BayaanCoreModels.UserUploadTypeKind {
        self == .surah ? .surah : .other
    }
}

extension BayaanCoreModels.UserUploadCategoryKind {
    func toFfi() -> BayaanFFI.FfiUserUploadCategory {
        switch self {
        case .dua: return .dua
        case .lecture: return .lecture
        case .tafsir: return .tafsir
        case .other: return .other
        }
    }
}

extension BayaanFFI.FfiUserUploadCategory {
    func toCoreModel() -> BayaanCoreModels.UserUploadCategoryKind {
        switch self {
        case .dua: return .dua
        case .lecture: return .lecture
        case .tafsir: return .tafsir
        case .other: return .other
        }
    }
}

extension BayaanCoreModels.UploadRecordingTypeKind {
    func toFfi() -> BayaanFFI.FfiUploadRecordingType {
        self == .studio ? .studio : .salah
    }
}

extension BayaanFFI.FfiUploadRecordingType {
    func toCoreModel() -> BayaanCoreModels.UploadRecordingTypeKind {
        self == .studio ? .studio : .salah
    }
}

private extension BayaanCoreModels.FieldPatchModel where Value == String {
    func toFfiStringPatch() -> BayaanFFI.FfiStringPatch {
        switch self {
        case .keep: return .keep
        case let .set(value): return .set(value: value)
        case .clear: return .clear
        }
    }
}

private extension BayaanCoreModels.FieldPatchModel where Value == UInt16 {
    func toFfiU16Patch() -> BayaanFFI.FfiU16Patch {
        switch self {
        case .keep: return .keep
        case let .set(value): return .set(value: value)
        case .clear: return .clear
        }
    }
}

private extension BayaanCoreModels.FieldPatchModel where Value == UInt64 {
    func toFfiU64Patch() -> BayaanFFI.FfiU64Patch {
        switch self {
        case .keep: return .keep
        case let .set(value): return .set(value: value)
        case .clear: return .clear
        }
    }
}

extension BayaanCoreModels.UserUploadOrganizeUpdateModel {
    func toFfi() -> BayaanFFI.FfiUserUploadOrganizeUpdate {
        let upType: BayaanFFI.FfiUploadTypePatch
        switch uploadType {
        case .keep: upType = .keep
        case let .set(v): upType = .set(value: v.toFfi())
        case .clear: upType = .clear
        }

        let cat: BayaanFFI.FfiUploadCategoryPatch
        switch category {
        case .keep: cat = .keep
        case let .set(v): cat = .set(value: v.toFfi())
        case .clear: cat = .clear
        }

        let recType: BayaanFFI.FfiUploadRecordingTypePatch
        switch recordingType {
        case .keep: recType = .keep
        case let .set(v): recType = .set(value: v.toFfi())
        case .clear: recType = .clear
        }

        return BayaanFFI.FfiUserUploadOrganizeUpdate(
            uploadType: upType,
            title: title.toFfiStringPatch(),
            category: cat,
            reciterId: reciterId.toFfiStringPatch(),
            customReciterId: customReciterId.toFfiStringPatch(),
            surahNumber: surahNumber.toFfiU16Patch(),
            startVerse: startVerse.toFfiU16Patch(),
            endVerse: endVerse.toFfiU16Patch(),
            rewayah: rewayah.toFfiStringPatch(),
            style: style.toFfiStringPatch(),
            recordingType: recType,
            durationMs: durationMs.toFfiU64Patch(),
            isPersonal: isPersonal
        )
    }
}

extension BayaanFFI.FfiUploadDeletionCascadeReport {
    func toCoreModel() -> BayaanCoreModels.UploadDeletionCascadeReportModel {
        BayaanCoreModels.UploadDeletionCascadeReportModel(
            uploadsDeleted: uploadsDeleted,
            lovedRemoved: lovedRemoved,
            playlistItemsRemoved: playlistItemsRemoved,
            listeningHistoryRemoved: listeningHistoryRemoved,
            filePathsToDelete: filePathsToDelete
        )
    }
}

extension BayaanFFI.FfiShareExtensionMediaFile {
    func toCoreModel() -> BayaanCoreModels.ShareExtensionMediaFileModel {
        BayaanCoreModels.ShareExtensionMediaFileModel(
            path: path,
            mimeType: mimeType,
            fileName: fileName,
            fileSize: fileSize,
            durationMs: durationMs
        )
    }
}

extension BayaanCoreModels.ShareExtensionMediaFileModel {
    func toFfi() -> BayaanFFI.FfiShareExtensionMediaFile {
        BayaanFFI.FfiShareExtensionMediaFile(
            path: path,
            mimeType: mimeType,
            fileName: fileName,
            fileSize: fileSize,
            durationMs: durationMs
        )
    }
}

extension BayaanFFI.FfiShareExtensionHandoff {
    func toCoreModel() -> BayaanCoreModels.ShareExtensionHandoffModel {
        BayaanCoreModels.ShareExtensionHandoffModel(
            appGroupId: appGroupId,
            defaultsKey: defaultsKey,
            nonce: nonce,
            redirectType: redirectType,
            audioFiles: audioFiles.map { $0.toCoreModel() },
            skippedNonAudioCount: skippedNonAudioCount
        )
    }
}

extension BayaanCoreModels.ShareExtensionHandoffModel {
    func toFfi() -> BayaanFFI.FfiShareExtensionHandoff {
        BayaanFFI.FfiShareExtensionHandoff(
            appGroupId: appGroupId,
            defaultsKey: defaultsKey,
            nonce: nonce,
            redirectType: redirectType,
            audioFiles: audioFiles.map { $0.toFfi() },
            skippedNonAudioCount: skippedNonAudioCount
        )
    }
}

extension BayaanCoreModels.DownloadedSurahModel {
    func toFfi() -> BayaanFFI.FfiDownloadedSurah {
        BayaanFFI.FfiDownloadedSurah(
            reciterId: reciterId,
            rewayatId: rewayatId,
            surahNumber: surahNumber,
            localPath: localPath,
            fileSizeBytes: fileSizeBytes,
            downloadedAtMs: downloadedAtMs
        )
    }
}

extension BayaanFFI.FfiDownloadedSurah {
    func toCoreModel() -> BayaanCoreModels.DownloadedSurahModel {
        BayaanCoreModels.DownloadedSurahModel(
            reciterId: reciterId,
            rewayatId: rewayatId,
            surahNumber: surahNumber,
            localPath: localPath,
            fileSizeBytes: fileSizeBytes,
            downloadedAtMs: downloadedAtMs
        )
    }
}

extension BayaanFFI.FfiDownloadsListRow {
    func toCoreModel() -> BayaanCoreModels.DownloadsListRowModel {
        switch self {
        case let .singleTrack(reciterId, download):
            return .singleTrack(reciterId: reciterId, download: download.toCoreModel())
        case let .reciterGroup(group):
            return .reciterGroup(
                group: BayaanCoreModels.ReciterDownloadsGroupModel(
                    reciterId: group.reciterId,
                    downloadCount: group.downloadCount,
                    totalSizeBytes: group.totalSizeBytes,
                    downloads: group.downloads.map { $0.toCoreModel() }
                )
            )
        }
    }
}

extension BayaanFFI.FfiDownloadQueueItem {
    func toCoreModel() -> BayaanCoreModels.DownloadQueueItemModel {
        BayaanCoreModels.DownloadQueueItemModel(
            reciterId: reciterId,
            rewayatId: rewayatId,
            surahNumber: surahNumber,
            relativePath: relativePath,
            resolvedLocalPath: resolvedLocalPath,
            fileSizeBytes: fileSizeBytes
        )
    }
}

extension BayaanFFI.FfiDownloadDeleteReport {
    func toCoreModel() -> BayaanCoreModels.DownloadDeleteReportModel {
        BayaanCoreModels.DownloadDeleteReportModel(
            deletedFiles: deletedFiles,
            missingFiles: missingFiles,
            reclaimedBytes: reclaimedBytes,
            errors: errors
        )
    }
}

extension BayaanCoreModels.StorageUsageBreakdownInputModel {
    func toFfi() -> BayaanFFI.FfiStorageUsageBreakdownInput {
        BayaanFFI.FfiStorageUsageBreakdownInput(
            downloadsBytes: downloadsBytes,
            uploadsBytes: uploadsBytes,
            cacheBytes: cacheBytes,
            deviceTotalBytes: deviceTotalBytes,
            deviceFreeBytes: deviceFreeBytes,
            otherAppsBytes: otherAppsBytes
        )
    }
}

extension BayaanFFI.FfiRect {
    func toMushafRect() -> BayaanCoreModels.MushafRect {
        BayaanCoreModels.MushafRect(x: x, y: y, width: width, height: height)
    }
}

extension BayaanFFI.FfiStudioCardColors {
    func toCoreModel() -> BayaanCoreModels.StudioCardColorsModel {
        BayaanCoreModels.StudioCardColorsModel(
            mode: mode == .dark ? .dark : .light,
            isDarkMode: isDarkMode,
            background: background,
            text: text,
            secondary: secondary,
            divider: divider,
            backgroundHex: backgroundHex,
            textHex: textHex,
            secondaryHex: secondaryHex,
            dividerHex: dividerHex
        )
    }
}

extension BayaanCoreModels.StudioShareCardRequestModel {
    func toFfi() -> BayaanFFI.FfiStudioShareCardRequest {
        BayaanFFI.FfiStudioShareCardRequest(
            verses: verses.map {
                BayaanFFI.FfiStudioVerseEntry(
                    surahNumber: $0.surahNumber,
                    verseKey: $0.verseKey,
                    text: $0.text,
                    basmallahText: $0.basmallahText
                )
            },
            canvasWidth: canvasWidth,
            isDarkMode: isDarkMode,
            showWatermark: showWatermark,
            showBasmallah: showBasmallah,
            rewayahSlug: rewayahSlug,
            rewayahShortLabel: rewayahShortLabel,
            watermarkText: watermarkText,
            metrics: BayaanFFI.FfiStudioHostMetrics(
                dividerGlyphWidthAt100: metrics.dividerGlyphWidthAt100,
                dividerHeight: metrics.dividerHeight,
                nameHeight: metrics.nameHeight,
                sectionBasmallahHeights: metrics.sectionBasmallahHeights,
                sectionVerseHeights: metrics.sectionVerseHeights,
                sectionVerseMeasures: metrics.sectionVerseMeasures.map {
                    BayaanFFI.FfiShareTextMeasure(
                        wordWidths: $0.wordWidths,
                        spaceWidth: $0.spaceWidth
                    )
                },
                rewayahLabelHeight: metrics.rewayahLabelHeight,
                watermarkTextWidth: metrics.watermarkTextWidth,
                watermarkTextHeight: metrics.watermarkTextHeight
            )
        )
    }
}

extension BayaanFFI.FfiStudioShareCardPlan {
    func toCoreModel() -> BayaanCoreModels.StudioShareCardPlanModel {
        BayaanCoreModels.StudioShareCardPlanModel(
            width: width,
            totalHeight: totalHeight,
            padding: padding,
            contentWidth: contentWidth,
            scale: scale,
            isDarkMode: isDarkMode,
            colors: colors.toCoreModel(),
            sections: sections.map { s in
                BayaanCoreModels.StudioSurahSectionPlanModel(
                    surahNumber: s.surahNumber,
                    verseKeys: s.verseKeys,
                    dividerChar: s.dividerChar,
                    dividerFontSize: s.dividerFontSize,
                    dividerRect: s.dividerRect.toMushafRect(),
                    qcfSurahChar: s.qcfSurahChar,
                    nameFontSize: s.nameFontSize,
                    nameRect: s.nameRect.toMushafRect(),
                    nameRecolorSrcIn: s.nameRecolorSrcIn,
                    basmallah: s.basmallah.map {
                        BayaanCoreModels.StudioBasmallahPlanModel(
                            text: $0.text,
                            fontSize: $0.fontSize,
                            opentypeBasmFeature: $0.opentypeBasmFeature,
                            rect: $0.rect.toMushafRect()
                        )
                    },
                    verseText: s.verseText,
                    verseRuns: s.verseRuns.map {
                        BayaanCoreModels.StudioVerseTextRunModel(
                            text: $0.text,
                            letterSpacing: $0.letterSpacing,
                            isAyahSpace: $0.isAyahSpace
                        )
                    },
                    verseFontSize: s.verseFontSize,
                    verseLineHeight: s.verseLineHeight,
                    verseRect: s.verseRect.toMushafRect(),
                    verseLines: s.verseLines.map {
                        BayaanCoreModels.StudioLineBreakModel(
                            start: $0.start,
                            end: $0.end,
                            width: $0.width
                        )
                    }
                )
            },
            rewayahLabel: rewayahLabel.map {
                BayaanCoreModels.StudioRewayahLabelPlanModel(
                    text: $0.text,
                    fontSize: $0.fontSize,
                    rect: $0.rect.toMushafRect()
                )
            },
            watermark: watermark.map {
                BayaanCoreModels.StudioWatermarkPlanModel(
                    icon: BayaanCoreModels.StudioStarburstPlacementModel(
                        x: $0.icon.x,
                        y: $0.icon.y,
                        scale: $0.icon.scale,
                        width: $0.icon.width,
                        height: $0.icon.height
                    ),
                    text: $0.text,
                    textFontSize: $0.textFontSize,
                    textRect: $0.textRect.toMushafRect(),
                    blockHeight: $0.blockHeight,
                    gap: $0.gap
                )
            }
        )
    }
}

extension BayaanFFI.FfiShareUrlContentType {
    func toCoreModel() -> BayaanCoreModels.ShareUrlContentTypeKind {
        switch self {
        case .verse: return .verse
        case .surah: return .surah
        case .mushaf: return .mushaf
        case .reciter: return .reciter
        case .adhkar: return .adhkar
        }
    }
}

// MARK: - M5/M6 Repair R1 FFI Mapping Extensions

extension BayaanFFI.FfiQiraatTeacherInfo {
    func toCoreModel() -> BayaanCoreModels.QiraatTeacherInfoModel {
        BayaanCoreModels.QiraatTeacherInfoModel(
            key: key,
            i18nPersonKey: i18nPersonKey,
            nameEn: nameEn,
            nameAr: nameAr
        )
    }
}

extension BayaanFFI.FfiCanonicalRewayahEntry {
    func toCoreModel() -> BayaanCoreModels.CanonicalRewayahEntryModel {
        BayaanCoreModels.CanonicalRewayahEntryModel(
            slug: slug,
            rewayatId: rewayatId,
            canonicalRewayahId: canonicalRewayahId,
            canonicalApiName: canonicalApiName,
            displayName: displayName,
            displayNameAr: displayNameAr,
            description: description,
            teacher: teacher,
            student: student,
            aliases: aliases,
            mushafRewayah: mushafRewayah?.toCoreModel()
        )
    }
}

extension BayaanFFI.FfiResolvedRewayatTeacherStudent {
    func toCoreModel() -> BayaanCoreModels.ResolvedRewayatTeacherStudentModel {
        BayaanCoreModels.ResolvedRewayatTeacherStudentModel(
            teacher: teacher,
            student: student,
            canonicalSlug: canonicalSlug,
            canonicalRewayahId: canonicalRewayahId,
            displayName: displayName
        )
    }
}

extension BayaanFFI.FfiAvailableRewayatChip {
    func toCoreModel() -> BayaanCoreModels.AvailableRewayatChipModel {
        BayaanCoreModels.AvailableRewayatChipModel(
            key: key,
            labelEn: labelEn,
            labelAr: labelAr,
            reciterCount: reciterCount
        )
    }
}

extension BayaanCoreModels.ReciterBrowseSortModeKind {
    func toFfi() -> BayaanFFI.FfiReciterBrowseSortMode {
        switch self {
        case .featured: return .featured
        case .alphabetical: return .alphabetical
        case .favorites: return .favorites
        }
    }
}

extension BayaanCoreModels.BrowseRecitersFilterModel {
    func toFfi() -> BayaanFFI.FfiBrowseRecitersFilter {
        BayaanFFI.FfiBrowseRecitersFilter(
            surahId: surahId,
            query: query,
            teacher: teacher,
            student: student,
            styles: styles,
            rewayatChipKeys: rewayatChipKeys,
            sortBy: sortBy.toFfi()
        )
    }
}

extension BayaanFFI.FfiDhikrEntry {
    func toCoreModel() -> BayaanCoreModels.DhikrItem {
        BayaanCoreModels.DhikrItem(
            id: id,
            categoryId: categoryId,
            categoryName: categoryName,
            arabic: arabic,
            translation: translation,
            transliteration: transliteration,
            instruction: reference,
            repeatCount: repeatCount,
            audioUrl: audioUrl,
            audioFile: audioFile
        )
    }
}

extension BayaanFFI.FfiAdhkarCategoryGroup {
    func toCoreModel() -> BayaanCoreModels.AdhkarCategoryGroupModel {
        BayaanCoreModels.AdhkarCategoryGroupModel(
            categoryId: categoryId,
            categoryTitle: categoryTitle,
            shortTitle: shortTitle,
            adhkar: adhkar.map { $0.toCoreModel() }
        )
    }
}

extension BayaanFFI.FfiSuperCategoryAdhkar {
    func toCoreModel() -> BayaanCoreModels.SuperCategoryAdhkarModel {
        BayaanCoreModels.SuperCategoryAdhkarModel(
            superCategory: superCategory.toCoreModel(),
            categoryGroups: categoryGroups.map { $0.toCoreModel() },
            totalItems: totalItems,
            skipSubcategoryScreen: skipSubcategoryScreen
        )
    }
}

extension BayaanCoreModels.AdhkarQuranSpanModel {
    func toFfi() -> BayaanFFI.FfiAdhkarQuranSpan {
        BayaanFFI.FfiAdhkarQuranSpan(
            surah: surah,
            ayahFrom: ayahFrom,
            ayahTo: ayahTo,
            wordFrom: wordFrom,
            wordTo: wordTo
        )
    }
}

extension BayaanFFI.FfiResolvedAdhkarQuranPassages {
    func toCoreModel() -> BayaanCoreModels.ResolvedAdhkarQuranPassagesModel {
        BayaanCoreModels.ResolvedAdhkarQuranPassagesModel(
            dhikrId: dhikrId,
            ranges: ranges.map { BayaanCoreModels.AdhkarTextRangeModel(start: $0.start, end: $0.end) },
            spans: spans.map {
                BayaanCoreModels.AdhkarQuranSpanModel(
                    surah: $0.surah,
                    ayahFrom: $0.ayahFrom,
                    ayahTo: $0.ayahTo,
                    wordFrom: $0.wordFrom,
                    wordTo: $0.wordTo
                )
            },
            resolvedTexts: resolvedTexts
        )
    }
}

extension BayaanFFI.FfiAdhkarTranslationSegment {
    func toCoreModel() -> BayaanCoreModels.AdhkarTranslationSegmentModel {
        let mappedKind: BayaanCoreModels.AdhkarTranslationSegmentKindModel
        switch kind {
        case .dhikr: mappedKind = .dhikr
        case .narration: mappedKind = .narration
        case .reference: mappedKind = .reference
        }
        return BayaanCoreModels.AdhkarTranslationSegmentModel(kind: mappedKind, text: text)
    }
}
