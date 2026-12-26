import Foundation

/// Surah and juz lists, search, reciters and system playlists.
public protocol BayaanBrowseBridge: AnyObject, Sendable {
    /// Creates a new cooperative Rust cancellation token (`FfiCancellationToken`) for search passes.
    func createCancellationToken() -> any EngineCancellationToken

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

    /// The ids of `reciterIds` that match `query`, best first. For a list that holds only some
    /// reciters, such as the favourites.
    func rankRecitersWithin(
        query: String,
        reciterIds: [String],
        cancel: (any EngineCancellationToken)?
    ) throws -> [String]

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

    /// Replaces the catalogue with every page of the reciters API, in order, and saves it.
    /// Returns the number of reciters. Changes nothing when it throws.
    @discardableResult
    func replaceRecitersFromApiPages(_ pages: [String]) throws -> UInt32

    /// The reciter picked in Settings, else the app's default. Nil only while the catalogue is empty.
    func defaultReciter() throws -> CatalogReciter?

    /// The rewayah the default reciter plays `surah` in. Nil when they have not recorded it.
    func defaultReciterRewayatId(
        forSurah surah: UInt16,
        preferredRewayatId: String?
    ) throws -> String?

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

    /// The same with a featured reciter picked by `seed`, another one each time a playlist is opened.
    /// Keep one seed for as long as the screen is open.
    func resolveReciterForSystemPlaylist(playlistId: String, seed: Int64) throws -> ResolvedPlaylistReciterModel?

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
}
