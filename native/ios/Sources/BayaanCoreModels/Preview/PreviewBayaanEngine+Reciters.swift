import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func searchReciters(
        query: String?,
        rewayahFilter: String?,
        styleFilter: RecitationStyleKind?,
        favoritesOnly: Bool
    ) throws -> [CatalogReciter] { [] }

    public func reciter(id: String) throws -> CatalogReciter? { nil }

    public func reciterCollections(kind: ReciterCollectionKind, limit: UInt32?) throws -> [CatalogReciter] { [] }

    public func listSystemPlaylists() -> [SystemPlaylistSpec] { [] }

    public func buildSurahAudioUrl(reciterId: String, rewayahId: String?, surah: UInt16) throws -> String {
        throw BayaanError.notFound(entity: "reciter", key: reciterId)
    }

    public func buildSurahAudioUrlFromServer(serverUrl: String, rewayatId: String, surah: UInt16) throws -> String {
        let trimmed = serverUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return "\(trimmed)/\(String(format: "%03d", surah)).mp3"
    }

    public func buildTimestampsCdnUrl(rewayahId: String, surah: UInt16) throws -> String {
        "https://cdn.thebayaan.com/timestamps/\(rewayahId)/\(String(format: "%03d", surah)).json?v=2"
    }

    public func buildWbwWordAudioUrl(surah: UInt16, ayah: UInt16, position: UInt16) throws -> String {
        "https://audio.qurancdn.com/wbw/\(String(format: "%03d_%03d_%03d", surah, ayah, position)).mp3"
    }

    @discardableResult
    public func loadRecitersJson(_ json: String) throws -> UInt32 { 0 }

    @discardableResult
    public func applyReciterMerges() throws -> UInt32 { 0 }

    @discardableResult
    public func catalogCheckVersion(remoteVersion: String) throws -> Bool { false }

    public func catalogLastSeenVersion() throws -> String? { nil }

    public func catalogPlanVersionPoll(
        endpointUrl: String?,
        lastPolledAtMs: Int64?,
        nowMs: Int64
    ) -> CatalogPollPlanModel {
        CatalogPollPlanModel(shouldPoll: false, endpointUrl: nil, timeoutMs: 1_500)
    }

    public func catalogEvaluateVersionPollResponse(
        httpStatus: UInt16,
        body: String
    ) throws -> CatalogVersionPollDecisionModel {
        CatalogVersionPollDecisionModel(shouldRefetch: false, remoteVersion: nil, versionedUrl: nil)
    }

    @discardableResult
    public func catalogRestoreBundledFallbackReciters() throws -> UInt32 { 0 }

    public func catalogEvaluateKillswitchResponse(
        httpStatus: UInt16,
        body: String
    ) throws -> CatalogKillswitchResultModel {
        CatalogKillswitchResultModel(useBackendApi: true, fallbackApplied: false, activeReciterCount: 0)
    }

    public func catalogPlanApiSync(
        apiBaseUrl: String?,
        apiKey: String?,
        killswitchUrl: String?,
        lastRefreshAtMs: Int64?,
        isDisrupted: Bool,
        nowMs: Int64
    ) -> CatalogApiSyncPlanModel {
        CatalogApiSyncPlanModel(
            canFetchFromApi: false,
            shouldRefreshNow: false,
            killswitchUrl: nil,
            killswitchTimeoutMs: 3_000,
            firstPageUrl: nil,
            firstLoadTimeoutMs: 8_000,
            refreshTimeoutMs: 120_000,
            pageSize: 200
        )
    }

    public func catalogBuildRecitersApiPageUrl(apiBaseUrl: String, page: UInt32, limit: UInt32) -> String? { nil }

    public func catalogParseRecitersApiNextPage(pageJson: String, currentPage: UInt32) -> UInt32? { nil }
}
#endif
