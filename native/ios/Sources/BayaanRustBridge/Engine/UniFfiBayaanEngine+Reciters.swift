import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func searchReciters(
        query: String? = nil,
        rewayahFilter: String? = nil,
        styleFilter: BayaanCoreModels.RecitationStyleKind? = nil,
        favoritesOnly: Bool = false
    ) throws -> [BayaanCoreModels.CatalogReciter] {
        try mapError {
            try engine.searchReciters(
                query: query,
                rewayahFilter: rewayahFilter,
                styleFilter: styleFilter?.toFfi(),
                favoritesOnly: favoritesOnly
            ).map { $0.toCoreModel() }
        }
    }

    public func reciter(id: String) throws -> BayaanCoreModels.CatalogReciter? {
        try mapError {
            try engine.getReciter(id: id)?.toCoreModel()
        }
    }

    public func reciterCollections(
        kind: BayaanCoreModels.ReciterCollectionKind,
        limit: UInt32? = nil
    ) throws -> [BayaanCoreModels.CatalogReciter] {
        try mapError {
            try engine.getReciterCollections(kind: kind.toFfi(), limit: limit).map { $0.toCoreModel() }
        }
    }

    public func listSystemPlaylists() -> [BayaanCoreModels.SystemPlaylistSpec] {
        engine.listSystemPlaylists().map { $0.toCoreModel() }
    }

    public func buildSurahAudioUrl(reciterId: String, rewayahId: String?, surah: UInt16) throws -> String {
        try mapError {
            try engine.buildSurahAudioUrl(reciterId: reciterId, rewayahId: rewayahId, surah: surah)
        }
    }

    public func buildSurahAudioUrlFromServer(serverUrl: String, rewayatId: String, surah: UInt16) throws -> String {
        try mapError {
            try engine.buildSurahAudioUrlFromServer(serverUrl: serverUrl, rewayatId: rewayatId, surah: surah)
        }
    }

    public func buildTimestampsCdnUrl(rewayahId: String, surah: UInt16) throws -> String {
        try mapError {
            try engine.buildTimestampsCdnUrl(rewayahId: rewayahId, surah: surah)
        }
    }

    public func buildWbwWordAudioUrl(surah: UInt16, ayah: UInt16, position: UInt16) throws -> String {
        try mapError {
            try engine.buildWbwWordAudioUrl(surah: surah, ayah: ayah, position: position)
        }
    }

    public func buildWbwAudioUrl(surah: UInt16, ayah: UInt16, wordPos: UInt16) throws -> String {
        try buildWbwWordAudioUrl(surah: surah, ayah: ayah, position: wordPos)
    }

    @discardableResult
    public func loadRecitersJson(_ json: String) throws -> UInt32 {
        try mapError {
            try engine.loadRecitersJson(json: json)
        }
    }

    @discardableResult
    public func applyReciterMerges() throws -> UInt32 {
        try mapError {
            try engine.applyReciterMerges()
        }
    }

    @discardableResult
    public func catalogCheckVersion(remoteVersion: String) throws -> Bool {
        try mapError {
            try engine.catalogCheckVersion(remoteVersion: remoteVersion)
        }
    }

    public func catalogLastSeenVersion() throws -> String? {
        try mapError {
            try engine.catalogLastSeenVersion()
        }
    }

    public func catalogPlanVersionPoll(
        endpointUrl: String?,
        lastPolledAtMs: Int64?,
        nowMs: Int64
    ) -> BayaanCoreModels.CatalogPollPlanModel {
        let ffi = engine.catalogPlanVersionPoll(
            endpointUrl: endpointUrl,
            lastPolledAtMs: lastPolledAtMs,
            nowMs: nowMs
        )
        return BayaanCoreModels.CatalogPollPlanModel(
            shouldPoll: ffi.shouldPoll,
            endpointUrl: ffi.endpointUrl,
            timeoutMs: ffi.timeoutMs
        )
    }

    public func catalogEvaluateVersionPollResponse(
        httpStatus: UInt16,
        body: String
    ) throws -> BayaanCoreModels.CatalogVersionPollDecisionModel {
        try mapError {
            let ffi = try engine.catalogEvaluateVersionPollResponse(
                httpStatus: httpStatus,
                body: body
            )
            return BayaanCoreModels.CatalogVersionPollDecisionModel(
                shouldRefetch: ffi.shouldRefetch,
                remoteVersion: ffi.remoteVersion,
                versionedUrl: ffi.versionedUrl
            )
        }
    }

    @discardableResult
    public func catalogRestoreBundledFallbackReciters() throws -> UInt32 {
        try mapError {
            try engine.catalogRestoreBundledFallbackReciters()
        }
    }

    public func catalogEvaluateKillswitchResponse(
        httpStatus: UInt16,
        body: String
    ) throws -> BayaanCoreModels.CatalogKillswitchResultModel {
        try mapError {
            let ffi = try engine.catalogEvaluateKillswitchResponse(
                httpStatus: httpStatus,
                body: body
            )
            return BayaanCoreModels.CatalogKillswitchResultModel(
                useBackendApi: ffi.useBackendApi,
                fallbackApplied: ffi.fallbackApplied,
                activeReciterCount: ffi.activeReciterCount
            )
        }
    }

    public func catalogPlanApiSync(
        apiBaseUrl: String?,
        apiKey: String?,
        killswitchUrl: String?,
        lastRefreshAtMs: Int64?,
        isDisrupted: Bool,
        nowMs: Int64
    ) -> BayaanCoreModels.CatalogApiSyncPlanModel {
        let ffi = engine.catalogPlanApiSync(
            apiBaseUrl: apiBaseUrl,
            apiKey: apiKey,
            killswitchUrl: killswitchUrl,
            lastRefreshAtMs: lastRefreshAtMs,
            isDisrupted: isDisrupted,
            nowMs: nowMs
        )
        return BayaanCoreModels.CatalogApiSyncPlanModel(
            canFetchFromApi: ffi.canFetchFromApi,
            shouldRefreshNow: ffi.shouldRefreshNow,
            killswitchUrl: ffi.killswitchUrl,
            killswitchTimeoutMs: ffi.killswitchTimeoutMs,
            firstPageUrl: ffi.firstPageUrl,
            firstLoadTimeoutMs: ffi.firstLoadTimeoutMs,
            refreshTimeoutMs: ffi.refreshTimeoutMs,
            pageSize: ffi.pageSize
        )
    }

    public func catalogBuildRecitersApiPageUrl(apiBaseUrl: String, page: UInt32, limit: UInt32) -> String? {
        engine.catalogBuildRecitersApiPageUrl(apiBaseUrl: apiBaseUrl, page: page, limit: limit)
    }

    public func catalogParseRecitersApiNextPage(pageJson: String, currentPage: UInt32) -> UInt32? {
        engine.catalogParseRecitersApiNextPage(pageJson: pageJson, currentPage: currentPage)
    }
}
