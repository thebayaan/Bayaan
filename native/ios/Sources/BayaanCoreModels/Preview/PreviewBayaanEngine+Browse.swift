import Foundation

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

extension PreviewBayaanEngine {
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

    public func rankRecitersWithin(
        query: String,
        reciterIds: [String],
        cancel: (any EngineCancellationToken)?
    ) throws -> [String] {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return reciterIds }
        return try rankReciters(query: query, limit: nil, cancel: cancel)
            .map(\.reciterId)
            .filter(reciterIds.contains)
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

    public func replaceRecitersFromApiPages(_ pages: [String]) throws -> UInt32 { 0 }

    public func defaultReciter() throws -> CatalogReciter? { nil }

    public func defaultReciterRewayatId(forSurah surah: UInt16, preferredRewayatId: String?) throws -> String? { nil }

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

    public func resolveReciterForSystemPlaylist(
        playlistId: String,
        seed _: Int64
    ) throws -> ResolvedPlaylistReciterModel? {
        try resolveReciterForSystemPlaylist(playlistId: playlistId)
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
}
#endif
