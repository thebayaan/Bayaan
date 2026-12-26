import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func createCancellationToken() -> any BayaanCoreModels.EngineCancellationToken {
        UniFfiCancellationToken()
    }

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

    public func rankRecitersWithin(
        query: String,
        reciterIds: [String],
        cancel: (any BayaanCoreModels.EngineCancellationToken)?
    ) throws -> [String] {
        try mapError {
            try rawEngine.rankRecitersWithin(
                query: query,
                reciterIds: reciterIds,
                cancel: unwrapFfiCancelToken(cancel)
            )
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
                isQuranQuery: res.isQuranQuery,
                quranSearchFailed: res.quranSearchFailed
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

    @discardableResult
    public func replaceRecitersFromApiPages(_ pages: [String]) throws -> UInt32 {
        try mapError {
            try rawEngine.replaceRecitersFromApiPages(pages: pages)
        }
    }

    public func defaultReciter() throws -> BayaanCoreModels.CatalogReciter? {
        try mapError {
            try rawEngine.getDefaultReciter()?.toCoreModel()
        }
    }

    public func defaultReciterRewayatId(
        forSurah surah: UInt16,
        preferredRewayatId: String?
    ) throws -> String? {
        try mapError {
            try rawEngine.defaultReciterRewayatIdForSurah(
                surah: surah,
                preferredRewayatId: preferredRewayatId
            )
        }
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

    public func resolveReciterForSystemPlaylist(
        playlistId: String,
        seed: Int64
    ) throws -> BayaanCoreModels.ResolvedPlaylistReciterModel? {
        try mapError {
            try rawEngine.resolveReciterForSystemPlaylistSeeded(playlistId: playlistId, seed: seed).map {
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
}
