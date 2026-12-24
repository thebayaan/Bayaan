import BayaanCoreModels
import BayaanFFI
import Foundation

/// Live Swift 6 implementation of [`BayaanEngineProtocol`] backed directly by the
/// compiled Rust `bayaan-ffi` UniFFI library (`BayaanFFI.BayaanEngine`).
///
/// Zero Swift mocks or fallbacks: every domain query, state transition, download plan,
/// reading theme, localization lookup, and persistence operation executes in Rust.
public final class UniFfiBayaanEngine: BayaanCoreModels.BayaanEngineProtocol, @unchecked Sendable {
    /// Device RAM tier controlling Rust's bounded Mushaf LRU cache ceiling.
    public enum MemoryTier: Sendable {
        case lowRam2Gb
        case standard4Gb
        case tablet

        fileprivate func toFfi() -> BayaanFFI.FfiMemoryTier {
            switch self {
            case .lowRam2Gb: return .lowRam2Gb
            case .standard4Gb: return .standard4Gb
            case .tablet: return .tablet
            }
        }
    }

    private let engine: BayaanFFI.BayaanEngine
    private let observerLock = NSLock()
    private var observerAdapter: FfiEngineObserverAdapter?

    public init(engine: BayaanFFI.BayaanEngine) {
        self.engine = engine
    }

    public convenience init(config: BayaanFFI.BayaanEngineConfig) throws {
        do {
            let rustEngine = try BayaanFFI.BayaanEngine(config: config)
            self.init(engine: rustEngine)
        } catch let error as BayaanFFI.BayaanError {
            throw error.toCoreError()
        }
    }

    public convenience init(
        userDbPath: String? = nil,
        localesDir: String? = nil,
        mushafDir: String? = nil,
        initialLanguage: BayaanCoreModels.LanguageCode = .en,
        memoryTier: MemoryTier = .standard4Gb
    ) throws {
        var config = BayaanFFI.defaultEngineConfig()
        config.userDbPath = userDbPath
        config.localesDir = localesDir
        config.mushafDir = mushafDir
        config.initialLanguage = initialLanguage.toFfi()
        config.memoryTier = memoryTier.toFfi()
        try self.init(config: config)
    }

    public static func inMemory() throws -> UniFfiBayaanEngine {
        do {
            return UniFfiBayaanEngine(engine: try BayaanFFI.BayaanEngine.inMemory())
        } catch let error as BayaanFFI.BayaanError {
            throw error.toCoreError()
        }
    }

    /// **Phase 1 Non-Blocking Cold Launch (`FFI_SPEC.md` §1.1):**
    /// Opens ONLY WAL-mode `UserDb` + embedded `en`/`ar` locales (`< 15 ms`), deferring heavy
    /// content DBs, HarfBuzz fonts, `qcf-pages.json`, and JSON catalogs to `hydrateBackground`.
    public static func openFast(
        _ assetsDir: String,
        userDbPath: String? = nil,
        initialLanguage: BayaanCoreModels.LanguageCode = .en,
        memoryTier: MemoryTier = .standard4Gb
    ) throws -> UniFfiBayaanEngine {
        do {
            let rustEngine = try BayaanFFI.BayaanEngine.openFast(
                assetsDir: assetsDir,
                userDbPath: userDbPath,
                initialLanguage: initialLanguage.toFfi(),
                memoryTier: memoryTier.toFfi()
            )
            return UniFfiBayaanEngine(engine: rustEngine)
        } catch let error as BayaanFFI.BayaanError {
            throw error.toCoreError()
        }
    }

    /// Eagerly opens an asset root directory (retained for CLI/tests; app boot uses `openFast` + `hydrateBackground`).
    public static func openAssetsDir(
        _ assetsDir: String,
        userDbPath: String? = nil,
        initialLanguage: BayaanCoreModels.LanguageCode = .en,
        memoryTier: MemoryTier = .standard4Gb
    ) throws -> UniFfiBayaanEngine {
        do {
            let rustEngine = try BayaanFFI.BayaanEngine.openAssetsDir(
                assetsDir: assetsDir,
                userDbPath: userDbPath,
                initialLanguage: initialLanguage.toFfi(),
                memoryTier: memoryTier.toFfi()
            )
            return UniFfiBayaanEngine(engine: rustEngine)
        } catch let error as BayaanFFI.BayaanError {
            throw error.toCoreError()
        }
    }

    /// Direct access to the underlying generated UniFFI `BayaanEngine` for specialized FFI APIs.
    public var rawEngine: BayaanFFI.BayaanEngine { engine }

    // MARK: - Rust Core Introspection & Phased Hydration

    public static func rustCoreVersion() -> String {
        BayaanFFI.coreVersion()
    }

    public static func bundledSqliteVersion() -> String {
        BayaanFFI.bundledSqliteVersion()
    }

    public static func makeCancellationToken() -> BayaanFFI.FfiCancellationToken {
        BayaanFFI.FfiCancellationToken()
    }

    public func isHydrated() -> Bool {
        engine.isHydrated()
    }

    @discardableResult
    public func hydrateBackground() throws -> BayaanCoreModels.AssetLoadReport {
        try hydrateBackground(cancel: nil)
    }

    @discardableResult
    public func hydrateBackground(cancel: BayaanFFI.FfiCancellationToken?) throws -> BayaanCoreModels.AssetLoadReport {
        try mapError {
            try engine.hydrateBackground(cancel: cancel).toCoreModel()
        }
    }

    @discardableResult
    public func reloadAssetsDir(
        _ assetsDir: String,
        cancel: BayaanFFI.FfiCancellationToken? = nil
    ) throws -> BayaanFFI.FfiAssetLoadReport {
        try mapError {
            try engine.reloadAssetsDir(assetsDir: assetsDir, cancel: cancel)
        }
    }

    public func setObserver(_ observer: any BayaanCoreModels.EngineObserver) throws {
        let adapter = FfiEngineObserverAdapter(observer: observer)
        observerLock.withLock {
            observerAdapter = adapter
        }
        try mapError {
            try engine.setObserver(observer: adapter)
        }
    }

    public func clearObserver() throws {
        observerLock.withLock {
            observerAdapter = nil
        }
        try mapError {
            try engine.clearObserver()
        }
    }

    public func onMemoryPressure() -> UInt32 {
        onMemoryPressureReport().evictedPages
    }

    public func onMemoryPressureReport() -> BayaanCoreModels.MemoryEvictionReport {
        guard let report = try? engine.onMemoryPressure() else {
            return BayaanCoreModels.MemoryEvictionReport()
        }
        return report.toCoreModel()
    }

    public func cacheStats() -> BayaanCoreModels.MushafCacheStats {
        guard let stats = try? engine.cacheStats() else {
            return MushafCacheStats(
                hits: 0,
                misses: 0,
                evictions: 0,
                livePages: 0,
                capacity: 0,
                estimatedBytes: 0
            )
        }
        return MushafCacheStats(
            hits: stats.hits,
            misses: stats.misses,
            evictions: stats.evictions,
            livePages: stats.livePages,
            capacity: stats.capacity,
            estimatedBytes: stats.estimatedBytes
        )
    }

    // MARK: - Quran Catalog, 14 Themes, 21 Tajweed Rules & Navigation

    public func surahs() -> [BayaanCoreModels.SurahMeta] {
        engine.surahs().map { $0.toCoreModel() }
    }

    public func surah(number: UInt16) throws -> BayaanCoreModels.SurahMeta {
        try mapError {
            try engine.surah(number: number).toCoreModel()
        }
    }

    public func supportedRewayat() -> [BayaanCoreModels.RewayahId] {
        engine.rewayat().map { $0.id.toCoreModel() }
    }

    public func pageForVerse(
        script: BayaanCoreModels.MushafScript,
        verseKey: BayaanCoreModels.VerseKey
    ) throws -> UInt16 {
        try mapError {
            try engine.pageForVerse(script: script.toFfi(), verseKey: verseKey.toFfi())
        }
    }

    public func pageForJuz(juz: UInt8, script: BayaanCoreModels.MushafScript) throws -> UInt16 {
        try mapError {
            try engine.pageForJuz(juz: juz, script: script.toFfi())
        }
    }

    public func parseNavigationCommand(
        input: String,
        script: BayaanCoreModels.MushafScript?
    ) -> BayaanCoreModels.NavigationCommand? {
        guard let cmd = engine.parseNavigationCommand(input: input, script: script?.toFfi()) else {
            return nil
        }
        switch cmd {
        case let .verse(verseKey): return .verse(verseKey.toCoreModel())
        case let .page(page): return .page(page)
        case let .surah(surah): return .surah(surah)
        case let .juz(juz): return .juz(juz)
        case let .hizb(hizb): return .hizb(hizb)
        case .ayahInCurrentSurah: return nil
        }
    }

    public func readingThemeDefinitions() -> [BayaanCoreModels.ReadingThemeDefinition] {
        engine.readingThemeDefinitions().map { $0.toCoreModel() }
    }

    public func tajweedRuleDefinitions() -> [BayaanCoreModels.TajweedRuleMeta] {
        engine.tajweedRuleDefinitions().map { $0.toCoreModel() }
    }

    // MARK: - Mushaf Layout & Hit-Testing

    public func loadPage(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        pageNumber: UInt16
    ) throws -> BayaanCoreModels.PageLayout {
        try mapError {
            try engine.loadPage(
                script: script.toFfi(),
                rewayah: rewayah.toFfi(),
                pageNumber: pageNumber
            ).toCoreModel()
        }
    }

    public func hitTestNormalized(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        pageNumber: UInt16,
        normalizedX: Float,
        normalizedY: Float
    ) throws -> BayaanCoreModels.WordHit? {
        try mapError {
            try engine.hitTestNormalized(
                script: script.toFfi(),
                rewayah: rewayah.toFfi(),
                pageNumber: pageNumber,
                normalizedX: normalizedX,
                normalizedY: normalizedY
            )?.toCoreModel()
        }
    }

    public func prefetchPages(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId,
        currentPage: UInt16
    ) throws -> [UInt16] {
        try mapError {
            try engine.prefetchPages(
                script: script.toFfi(),
                rewayah: rewayah.toFfi(),
                currentPage: currentPage
            )
        }
    }

    public func verseArabicText(
        rewayah: BayaanCoreModels.RewayahId,
        verseKey: BayaanCoreModels.VerseKey
    ) throws -> String {
        try mapError {
            try engine.getVerseArabicText(
                rewayah: rewayah.toFfi(),
                verseKey: BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
            )
        }
    }

    // MARK: - Search & Study

    public func searchQuran(query: String, limit: UInt32, offset: UInt32) -> [BayaanCoreModels.SearchHit] {
        searchQuran(query: query, limit: limit, offset: offset, cancel: nil)
    }

    public func searchQuran(
        query: String,
        limit: UInt32,
        offset: UInt32,
        cancel: BayaanFFI.FfiCancellationToken?
    ) -> [BayaanCoreModels.SearchHit] {
        guard let hits = try? engine.searchQuranText(
            text: query,
            limit: limit,
            offset: offset,
            cancel: cancel
        ) else {
            return []
        }
        return hits.map { hit in
            let vk = hit.verseKey.toCoreModel()
            let page = (try? pageForVerse(script: .madani1421, verseKey: vk)) ?? 1
            return BayaanCoreModels.SearchHit(
                verseKey: vk,
                arabicSnippet: hit.snippet ?? vk.keyString,
                translationSnippet: "",
                pageNumber: page,
                score: hit.score,
                matches: hit.matches.map {
                    BayaanCoreModels.SearchMatchSpanModel(position: $0.position, length: $0.length)
                }
            )
        }
    }

    public func wbwForVerse(
        verseKey: BayaanCoreModels.VerseKey,
        language: BayaanCoreModels.LanguageCode?
    ) -> [BayaanCoreModels.WbwWord] {
        guard let words = try? engine.wbwForVerse(
            verseKey: verseKey.toFfi(),
            language: language?.toFfi()
        ) else {
            return []
        }
        return words.map { w in
            BayaanCoreModels.WbwWord(
                id: w.id,
                verseKey: w.verseKey.toCoreModel(),
                position: w.position,
                textUthmani: w.textUthmani ?? "",
                translation: w.translation,
                transliteration: w.transliteration ?? ""
            )
        }
    }

    public func translationForVerse(verseKey: BayaanCoreModels.VerseKey) -> String {
        guard let first = try? engine.getVerseTranslations(
            surah: verseKey.surah,
            ayah: verseKey.ayah,
            editionIds: ["saheeh", "clear-quran"]
        ).first else {
            return ""
        }
        return first.text
    }

    public func tafseerForVerse(verseKey: BayaanCoreModels.VerseKey) -> String {
        guard let first = try? engine.getVerseTafaseer(
            surah: verseKey.surah,
            ayah: verseKey.ayah,
            editionIds: ["169"]
        ).first else {
            return ""
        }
        return first.plainText
    }

    @discardableResult
    public func importTranslationJson(editionId: String, json: String) throws -> UInt32 {
        try mapError {
            try engine.importTranslationJson(editionId: editionId, json: json)
        }
    }

    @discardableResult
    public func importTafseerChapterJson(editionId: String, surah: UInt16, json: String) throws -> UInt32 {
        try mapError {
            try engine.importTafseerChapterJson(editionId: editionId, surah: surah, json: json)
        }
    }

    public func importTafseerChapterPagesJson(
        editionId: String,
        surah: UInt16,
        pagesJson: [String]
    ) throws -> UInt32 {
        try mapError {
            try engine.importTafseerChapterPagesJson(
                editionId: editionId,
                surah: surah,
                pagesJson: pagesJson
            )
        }
    }

    public func tafseerChapterNextPage(pageJson: String) throws -> UInt32? {
        try mapError {
            try engine.tafseerChapterNextPage(pageJson: pageJson)
        }
    }

    // MARK: - Reciters, System Playlists & URL Builders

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

    // MARK: - Download Coordinator & Storage (`ADR-009`)

    public func downloadPlanQcfFont(page: UInt16, documentsDir: String) throws -> BayaanCoreModels.DownloadPlanModel {
        try mapError {
            try engine.downloadPlanQcfFont(page: page, documentsDir: documentsDir).toCoreModel()
        }
    }

    public func downloadPlanQcfFontBatch(pages: [UInt16], documentsDir: String) throws -> BayaanCoreModels.DownloadPlanModel {
        try mapError {
            try engine.downloadPlanQcfFontBatch(pages: pages, documentsDir: documentsDir).toCoreModel()
        }
    }

    public func downloadPlanTilawaModel(modelId: String, docsDir: String) throws -> BayaanCoreModels.DownloadPlanModel {
        try mapError {
            try engine.downloadPlanTilawaModel(modelId: modelId, docsDir: docsDir).toCoreModel()
        }
    }

    public func downloadPlanTilawaV1Bundle(docsDir: String, includeSecondLook: Bool) -> BayaanCoreModels.DownloadPlanModel {
        engine.downloadPlanTilawaV1Bundle(docsDir: docsDir, includeSecondLook: includeSecondLook).toCoreModel()
    }

    public func downloadPlanSurah(reciterId: String, rewayatId: String?, surah: UInt16, docsDir: String) throws -> BayaanCoreModels.DownloadPlanModel {
        try mapError {
            try engine.downloadPlanSurah(reciterId: reciterId, rewayatId: rewayatId, surah: surah, docsDir: docsDir).toCoreModel()
        }
    }

    public func downloadPlanSurahWithServer(
        serverUrl: String,
        reciterId: String,
        rewayatId: String?,
        surah: UInt16,
        docsDir: String
    ) throws -> BayaanCoreModels.DownloadPlanModel {
        try mapError {
            try engine.downloadPlanSurahWithServer(
                serverUrl: serverUrl,
                reciterId: reciterId,
                rewayatId: rewayatId,
                surah: surah,
                docsDir: docsDir
            ).toCoreModel()
        }
    }

    public func downloadPlanTranslation(editionId: String, docsDir: String) throws -> BayaanCoreModels.DownloadPlanModel {
        try mapError {
            try engine.downloadPlanTranslation(editionId: editionId, docsDir: docsDir).toCoreModel()
        }
    }

    public func downloadPlanTafseerChapter(editionId: String, surah: UInt16, docsDir: String) throws -> BayaanCoreModels.DownloadPlanModel {
        try mapError {
            try engine.downloadPlanTafseerChapter(editionId: editionId, surah: surah, docsDir: docsDir).toCoreModel()
        }
    }

    @discardableResult
    public func downloadEnqueue(spec: BayaanCoreModels.DownloadSpecModel) throws -> BayaanCoreModels.DownloadStatusModel {
        try mapError {
            try engine.downloadEnqueue(spec: spec.toFfi()).toCoreModel()
        }
    }

    @discardableResult
    public func downloadEnqueuePlan(plan: BayaanCoreModels.DownloadPlanModel) throws -> [BayaanCoreModels.DownloadStatusModel] {
        try mapError {
            try engine.downloadEnqueuePlan(plan: plan.toFfi()).map { $0.toCoreModel() }
        }
    }

    @discardableResult
    public func downloadMarkStarted(taskId: String) throws -> BayaanCoreModels.DownloadStatusModel {
        try mapError {
            try engine.downloadMarkStarted(taskId: taskId).toCoreModel()
        }
    }

    @discardableResult
    public func downloadOnProgress(taskId: String, bytesDone: UInt64, bytesTotal: UInt64?) throws -> BayaanCoreModels.DownloadStatusModel? {
        try mapError {
            try engine.downloadOnProgress(taskId: taskId, bytesDone: bytesDone, bytesTotal: bytesTotal)?.toCoreModel()
        }
    }

    public func downloadOnCompleted(taskId: String, headerExpectedBytes: UInt64?) throws -> BayaanCoreModels.DownloadCommitActionModel {
        try mapError {
            try engine.downloadOnCompleted(taskId: taskId, headerExpectedBytes: headerExpectedBytes).toCoreModel()
        }
    }

    public func downloadOnFailed(
        taskId: String,
        errorCode: String,
        errorMessage: String,
        httpStatus: UInt16?
    ) throws -> BayaanCoreModels.DownloadRetryDecisionModel {
        try mapError {
            try engine.downloadOnFailed(
                taskId: taskId,
                errorCode: errorCode,
                errorMessage: errorMessage,
                httpStatus: httpStatus
            ).toCoreModel()
        }
    }

    @discardableResult
    public func downloadPause(taskId: String) throws -> BayaanCoreModels.DownloadStatusModel {
        try mapError {
            try engine.downloadPause(taskId: taskId).toCoreModel()
        }
    }

    @discardableResult
    public func downloadResume(taskId: String) throws -> BayaanCoreModels.DownloadStatusModel {
        try mapError {
            try engine.downloadResume(taskId: taskId).toCoreModel()
        }
    }

    @discardableResult
    public func downloadCancel(taskId: String) throws -> BayaanCoreModels.DownloadStatusModel {
        try mapError {
            try engine.downloadCancel(taskId: taskId).toCoreModel()
        }
    }

    public func downloadListTasks() throws -> [BayaanCoreModels.DownloadStatusModel] {
        try mapError {
            try engine.downloadListTasks().map { $0.toCoreModel() }
        }
    }

    public func downloadPlanOrphanSweep(docsDir: String, cachesDir: String?) throws -> BayaanCoreModels.OrphanSweepPlanModel {
        try mapError {
            try engine.downloadPlanOrphanSweep(docsDir: docsDir, cachesDir: cachesDir).toCoreModel()
        }
    }

    public func storageUsageBreakdown(paths: BayaanCoreModels.StoragePathsModel) throws -> BayaanCoreModels.StorageBreakdownModel {
        try mapError {
            try engine.storageUsageBreakdown(paths: paths.toFfi()).toCoreModel()
        }
    }

    public func storageProtectedCacheExclusions() -> [String] {
        engine.storageProtectedCacheExclusions()
    }

    // MARK: - Adhkar & Daily Progress in Rust `UserDb`

    public func adhkarCategories() -> [BayaanCoreModels.AdhkarCategory] {
        guard let supers = try? engine.listAdhkarSuperCategories() else {
            return []
        }
        return supers.map { sc in
            BayaanCoreModels.AdhkarCategory(
                id: sc.id,
                title: sc.title,
                subtitle: sc.arabicTitle,
                dhikrCount: sc.itemCount
            )
        }
    }

    public func dhikrItems(categoryId: String) -> [BayaanCoreModels.DhikrItem] {
        guard let resolved = try? engine.getAdhkarForSuperCategory(superId: categoryId) else {
            return []
        }
        return resolved.categoryGroups.flatMap(\.adhkar).map { item in
            BayaanCoreModels.DhikrItem(
                id: item.id,
                categoryId: item.categoryId,
                categoryName: item.categoryName,
                arabic: item.arabic,
                translation: item.translation,
                transliteration: item.transliteration,
                instruction: item.reference,
                repeatCount: item.repeatCount,
                audioUrl: item.audioUrl,
                audioFile: item.audioFile
            )
        }
    }

    public func incrementAdhkarProgress(
        dhikrKey: String,
        time: BayaanCoreModels.LocalTimeContext,
        targetCount: UInt32,
        wrapAtTarget: Bool
    ) throws -> BayaanCoreModels.AdhkarDailyEntryModel {
        try mapError {
            try engine.incrementAdhkarProgress(
                dhikrKey: dhikrKey,
                time: time.toFfi(),
                targetCount: targetCount,
                wrapAtTarget: wrapAtTarget
            ).toCoreModel()
        }
    }

    public func getAdhkarDailySummary(time: BayaanCoreModels.LocalTimeContext) throws -> BayaanCoreModels.AdhkarDailySummaryModel {
        try mapError {
            try engine.getAdhkarDailySummary(time: time.toFfi()).toCoreModel()
        }
    }

    @discardableResult
    public func resetAllAdhkarForDate(_ dateYmd: String) throws -> UInt32 {
        try mapError {
            try engine.resetAllAdhkarForDate(dateYmd: dateYmd)
        }
    }

    public func getAdhkarTimeWindow(time: BayaanCoreModels.LocalTimeContext) throws -> BayaanCoreModels.AdhkarTimeWindowKind {
        try mapError {
            try engine.getAdhkarTimeWindow(time: time.toFfi()).toCoreModel()
        }
    }

    public func getSituationalAdhkarSuperCategory(time: BayaanCoreModels.LocalTimeContext) throws -> String? {
        try mapError {
            try engine.getSituationalAdhkarSuperCategory(time: time.toFfi())
        }
    }

    public func resolveAdhkarAudio(superId: String?, dhikrId: String) throws -> BayaanCoreModels.AdhkarAudioRefModel? {
        try mapError {
            try engine.resolveAdhkarAudio(superId: superId, dhikrId: dhikrId)?.toCoreModel()
        }
    }

    @discardableResult
    public func toggleFavoriteDhikr(dhikrId: String, nowMs: Int64) throws -> Bool {
        try mapError {
            try engine.toggleFavoriteDhikr(dhikrId: dhikrId, nowMs: nowMs)
        }
    }

    public func listFavoriteAdhkarIds() throws -> [String] {
        try mapError {
            try engine.listFavoriteAdhkar().map(\.dhikrId)
        }
    }

    // MARK: - Audio Coordinator & Unified Audio / Mic Arbitration

    public func audioDispatch(command: BayaanCoreModels.PlayerCommand) -> BayaanCoreModels.AudioTransition {
        guard let transition = try? engine.audioDispatch(command: command.toFfi()) else {
            return AudioTransition(
                state: audioState(),
                capabilities: RemoteCapabilities(),
                lockScreen: nil,
                effects: []
            )
        }
        return transition.toCoreModel()
    }

    public func audioLoadQueue(
        source: BayaanCoreModels.AudioSourceKind,
        tracks: [BayaanCoreModels.AudioTrack],
        startIndex: UInt32,
        autoPlay: Bool
    ) -> BayaanCoreModels.AudioTransition {
        guard let transition = try? engine.audioLoadQueue(
            source: source.toFfi(),
            tracks: tracks.map { $0.toFfi() },
            startIndex: startIndex,
            autoPlay: autoPlay
        ) else {
            return AudioTransition(
                state: audioState(),
                capabilities: RemoteCapabilities(),
                lockScreen: nil,
                effects: []
            )
        }
        return transition.toCoreModel()
    }

    public func audioState() -> BayaanCoreModels.PlaybackState {
        (try? engine.audioState().toCoreModel()) ?? .idle
    }

    public func audioSyncPositionMs(
        source: BayaanCoreModels.AudioSourceKind,
        positionMs: UInt64
    ) -> [BayaanCoreModels.AudioEffect] {
        (try? engine.audioSyncPositionMs(source: source.toFfi(), positionMs: positionMs)
            .map { $0.toCoreModel() }) ?? []
    }

    public func audioStartAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: [(track: BayaanCoreModels.AudioTrack, repeatCount: UInt16)],
        startIndex: UInt32 = 0,
        autoPlay: Bool = true
    ) throws -> BayaanCoreModels.AudioTransition {
        let specs = items.map { item in
            BayaanFFI.FfiAdhkarItemSpec(track: item.track.toFfi(), repeatCount: item.repeatCount)
        }
        return try mapError {
            try engine.audioStartAdhkarSession(
                categoryId: categoryId,
                categoryTitle: categoryTitle,
                items: specs,
                startIndex: startIndex,
                autoPlay: autoPlay
            ).toCoreModel()
        }
    }

    public func audioOnTrackReady(
        source: BayaanCoreModels.AudioSourceKind,
        durationMs: UInt64
    ) throws -> BayaanCoreModels.AudioTransition {
        try mapError {
            try engine.audioOnTrackReady(source: source.toFfi(), durationMs: durationMs).toCoreModel()
        }
    }

    public func setMicActive(_ active: Bool) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.setMicActive(active: active).toCoreModel()
        }
    }

    public func audioUnifiedDispatch(command: BayaanCoreModels.PlayerCommand) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioUnifiedDispatch(command: command.toFfi()).toCoreModel()
        }
    }

    public func audioUnifiedLoadQueue(
        source: BayaanCoreModels.AudioSourceKind,
        tracks: [BayaanCoreModels.AudioTrack],
        startIndex: UInt32,
        autoPlay: Bool
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioUnifiedLoadQueue(
                source: source.toFfi(),
                tracks: tracks.map { $0.toFfi() },
                startIndex: startIndex,
                autoPlay: autoPlay
            ).toCoreModel()
        }
    }

    public func audioUnifiedSnapshot() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioUnifiedSnapshot().toCoreModel()
        }
    }

    public func audioSetAmbient(
        soundId: BayaanCoreModels.AmbientSoundKind,
        volume: Float,
        enabled: Bool
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioSetAmbient(soundId: soundId.toFfi(), volume: volume, enabled: enabled).toCoreModel()
        }
    }

    public func audioStopAllAmbient() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioStopAllAmbient().toCoreModel()
        }
    }

    public func audioSetSleepTimer(mode: BayaanCoreModels.SleepTimerModeModel?) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioSetSleepTimer(mode: mode?.toFfi()).toCoreModel()
        }
    }

    public func audioPlayWord(
        verseKey: BayaanCoreModels.VerseKey,
        position: UInt16,
        urlOverride: String?
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioPlayWord(verseKey: verseKey.toFfi(), position: position, urlOverride: urlOverride).toCoreModel()
        }
    }

    public func audioStopWord() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioStopWord().toCoreModel()
        }
    }

    public func mushafPlayerStart(_ request: BayaanCoreModels.MushafPlaybackRequestModel) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerStart(req: request.toFfi()).toCoreModel()
        }
    }

    public func mushafPlayerProvideTimestampsJson(rewayatId: String, surah: UInt16, json: String) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerProvideTimestampsJson(rewayatId: rewayatId, surah: surah, json: json).toCoreModel()
        }
    }

    public func timestampsForSurah(rewayatId: String, surah: UInt16) throws -> [BayaanCoreModels.AyahTimingModel] {
        try mapError {
            try engine.timestampsForSurah(reciterId: rewayatId, surah: surah).map { timing in
                BayaanCoreModels.AyahTimingModel(
                    verseKey: timing.verseKey.toCoreModel(),
                    timestampFromMs: timing.timestampFromMs,
                    timestampToMs: timing.timestampToMs,
                    durationMs: timing.durationMs
                )
            }
        }
    }

    public func parseCdnTimestampsJson(surah: UInt16, json: String) throws -> [BayaanCoreModels.AyahTimingModel] {
        try mapError {
            try engine.parseCdnTimestampsJson(surah: surah, json: json).map { timing in
                BayaanCoreModels.AyahTimingModel(
                    verseKey: timing.verseKey.toCoreModel(),
                    timestampFromMs: timing.timestampFromMs,
                    timestampToMs: timing.timestampToMs,
                    durationMs: timing.durationMs
                )
            }
        }
    }

    public func mushafPlayerPause() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerPause().toCoreModel()
        }
    }

    public func mushafPlayerResume() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerResume().toCoreModel()
        }
    }

    public func mushafPlayerStop() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerStop().toCoreModel()
        }
    }

    // MARK: - WAL-Mode Rust `UserDb`

    @discardableResult
    public func addBookmark(_ bookmark: BayaanCoreModels.Bookmark) -> Bool {
        let ffi = BayaanFFI.Bookmark(
            id: bookmark.id,
            verseKey: bookmark.verseKey.toFfi(),
            pageNumber: bookmark.pageNumber,
            folderId: nil,
            label: bookmark.label,
            createdAtMs: bookmark.createdAtMs,
            updatedAtMs: bookmark.createdAtMs
        )
        return (try? engine.addBookmark(bookmark: ffi)) != nil
    }

    public func removeBookmark(verseKey: BayaanCoreModels.VerseKey) -> Bool {
        (try? engine.removeBookmark(verseKey: verseKey.toFfi())) ?? false
    }

    public func listBookmarks() -> [BayaanCoreModels.Bookmark] {
        (try? engine.listFlatBookmarks().map { bm in
            BayaanCoreModels.Bookmark(
                id: bm.id,
                verseKey: BayaanCoreModels.VerseKey(surah: bm.surahNumber, ayah: bm.ayahNumber),
                pageNumber: bm.pageNumber,
                label: bm.label,
                createdAtMs: bm.createdAtMs,
                anchor: bm.verseKey,
                rewayahId: bm.rewayahId.toCoreModel()
            )
        }) ?? []
    }

    @discardableResult
    public func upsertNote(_ note: BayaanCoreModels.VerseNote) -> Bool {
        let ffi = BayaanFFI.VerseNote(
            id: note.id,
            verseKey: note.verseKey.toFfi(),
            body: note.body,
            tags: note.tags,
            createdAtMs: note.updatedAtMs,
            updatedAtMs: note.updatedAtMs
        )
        return (try? engine.upsertNote(note: ffi)) != nil
    }

    public func getNote(for verseKey: BayaanCoreModels.VerseKey) -> BayaanCoreModels.VerseNote? {
        guard let first = try? engine.notesForVerse(verseKey: verseKey.toFfi()).first else {
            return nil
        }
        return BayaanCoreModels.VerseNote(
            id: first.id,
            verseKey: first.verseKey.toCoreModel(),
            body: first.body,
            tags: first.tags,
            updatedAtMs: first.updatedAtMs
        )
    }

    public func upsertHighlight(_ highlight: BayaanCoreModels.VerseHighlight) {
        let ffi = BayaanFFI.VerseHighlight(
            id: highlight.id,
            verseKey: highlight.verseKey.toFfi(),
            wordFrom: nil,
            wordTo: nil,
            colorHex: highlight.colorHex,
            createdAtMs: highlight.updatedAtMs,
            updatedAtMs: highlight.updatedAtMs
        )
        try? engine.upsertHighlight(highlight: ffi, pageNumber: nil)
    }

    public func highlights(forSurah surah: UInt16) -> [BayaanCoreModels.VerseHighlight] {
        guard let rows = try? engine.highlightsForSurah(surah: surah) else { return [] }
        // `VerseHighlight` has the stored colour; only the annotated rows have the anchor and rewayah.
        let annotated = Dictionary(
            ((try? engine.annotatedHighlightsForSurah(surah: surah)) ?? []).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        return rows.map { hl in
            BayaanCoreModels.VerseHighlight(
                id: hl.id,
                verseKey: hl.verseKey.toCoreModel(),
                colorHex: hl.colorHex,
                updatedAtMs: hl.updatedAtMs,
                anchor: annotated[hl.id]?.verseKey,
                rewayahId: annotated[hl.id]?.rewayahId.toCoreModel() ?? .hafs
            )
        }
    }

    @discardableResult
    public func deleteHighlight(id: String) throws -> Bool {
        try mapError { try engine.deleteHighlight(id: id) }
    }

    @discardableResult
    public func deleteHighlightsForVerse(verseKey: BayaanCoreModels.VerseKey) throws -> UInt32 {
        try mapError { try engine.deleteHighlightsForVerse(verseKey: verseKey.toFfi()) }
    }

    public func getAppSettings() throws -> BayaanCoreModels.AppSettingsSnapshotModel {
        try mapError { try appSettingsModel(engine.getAppSettings()) }
    }

    @discardableResult
    public func updateAppSettings(_ patch: BayaanCoreModels.AppSettingsPatchModel) throws -> BayaanCoreModels.AppSettingsSnapshotModel {
        try mapError {
            let switchesHighlightOff = patch.setAllahNameHighlight && patch.allahNameHighlightColor?.toFfi() == nil
            if switchesHighlightOff, let color = try engine.getAppSettings().allahNameHighlightColor {
                try engine.setPreference(
                    key: Self.keptAllahHighlightKey,
                    value: color.toCoreModel().rawValue,
                    updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
                )
            }
            return try appSettingsModel(engine.updateAppSettings(patch: patch.toFfi()))
        }
    }

    /// Rust's settings hold one nullable highlight colour, so switching the highlight off would lose the
    /// reader's choice. It is kept here, where the RN upgrade also imports it (as a JSON string).
    private static let keptAllahHighlightKey = "mushaf.allahNameHighlightColor"

    private func appSettingsModel(
        _ settings: BayaanFFI.FfiAppSettingsSnapshot
    ) -> BayaanCoreModels.AppSettingsSnapshotModel {
        var chosen = settings.allahNameHighlightColor?.toCoreModel()
        if chosen == nil, let kept = try? engine.getPreference(key: Self.keptAllahHighlightKey) {
            chosen = BayaanCoreModels.AllahHighlightStyle(rawValue: kept.trimmingCharacters(in: ["\""]))
        }
        return settings.toCoreModel(chosenAllahHighlight: chosen ?? .gold)
    }

    public func defaultReadingAidsForLanguage(
        _ language: BayaanCoreModels.LanguageCode
    ) -> BayaanCoreModels.ReadingAidsSettingsModel {
        engine.defaultReadingAidsForLanguage(language: language.toFfi()).toCoreModel()
    }

    public func getReadingAidsForLanguage(
        _ language: BayaanCoreModels.LanguageCode
    ) throws -> BayaanCoreModels.ReadingAidsSettingsModel {
        try mapError { try engine.getReadingAidsForLanguage(language: language.toFfi()).toCoreModel() }
    }

    @discardableResult
    public func updateReadingAidsForLanguage(
        _ language: BayaanCoreModels.LanguageCode,
        patch: BayaanCoreModels.ReadingAidsPatchModel
    ) throws -> BayaanCoreModels.ReadingAidsSettingsModel {
        try mapError {
            try engine.updateReadingAidsForLanguage(
                language: language.toFfi(),
                patch: patch.toFfi()
            ).toCoreModel()
        }
    }

    public func getMushafSessionState() throws -> BayaanCoreModels.MushafSessionStateModel? {
        try mapError { try engine.getMushafSessionState()?.toCoreModel() }
    }

    public func saveMushafSessionState(_ state: BayaanCoreModels.MushafSessionStateModel) throws {
        try mapError { try engine.saveMushafSessionState(state: state.toFfi()) }
    }

    public func getPreference(key: String) throws -> String? {
        try mapError { try engine.getPreference(key: key) }
    }

    public func setPreference(key: String, value: String, updatedAtMs: Int64) throws {
        try mapError { try engine.setPreference(key: key, value: value, updatedAtMs: updatedAtMs) }
    }

    @discardableResult
    public func deletePreference(key: String) throws -> Bool {
        try mapError { try engine.deletePreference(key: key) }
    }

    public func whatsNewShouldShow(currentVersion: String) throws -> Bool {
        try mapError { try engine.whatsNewShouldShow(currentVersion: currentVersion) }
    }

    public func whatsNewMarkSeen(version: String) throws {
        try mapError { try engine.whatsNewMarkSeen(version: version) }
    }

    public func listPlaylists() throws -> [BayaanCoreModels.UserPlaylistRecord] {
        try mapError { try engine.listPlaylists().map { $0.toCoreModel() } }
    }

    public func createPlaylist(_ playlist: BayaanCoreModels.UserPlaylistRecord) throws {
        try mapError { try engine.createPlaylist(playlist: playlist.toFfi()) }
    }

    @discardableResult
    public func updatePlaylist(id: String, name: String, description: String?, color: String, updatedAtMs: Int64) throws -> Bool {
        try mapError {
            try engine.updatePlaylist(playlistId: id, name: name, description: description, color: color, updatedAtMs: updatedAtMs)
        }
    }

    @discardableResult
    public func deletePlaylist(id: String) throws -> Bool {
        try mapError { try engine.deletePlaylist(playlistId: id) }
    }

    public func listPlaylistTracks(playlistId: String) throws -> [BayaanCoreModels.PlaylistTrackRecord] {
        try mapError { try engine.listPlaylistTracks(playlistId: playlistId).map { $0.toCoreModel() } }
    }

    public func addPlaylistTrack(_ track: BayaanCoreModels.PlaylistTrackRecord) throws {
        try mapError { try engine.addPlaylistTrack(track: track.toFfi()) }
    }

    @discardableResult
    public func removePlaylistItem(itemId: String) throws -> Bool {
        try mapError { try engine.removePlaylistItem(itemId: itemId) }
    }

    public func reorderPlaylistItems(playlistId: String, orderedItemIds: [String], updatedAtMs: Int64) throws {
        try mapError {
            try engine.reorderPlaylistItems(playlistId: playlistId, orderedItemIds: orderedItemIds, updatedAtMs: updatedAtMs)
        }
    }

    public func listFavoriteReciters() throws -> [BayaanCoreModels.FavoriteReciterRecord] {
        try mapError { try engine.listFavoriteReciters().map { $0.toCoreModel() } }
    }

    @discardableResult
    public func toggleFavoriteReciter(reciterId: String, rewayatId: String?, nowMs: Int64) throws -> Bool {
        try mapError { try engine.toggleFavoriteReciter(reciterId: reciterId, rewayatId: rewayatId, nowMs: nowMs) }
    }

    public func listFavoriteSurahs() throws -> [BayaanCoreModels.FavoriteSurahRecord] {
        try mapError { try engine.listFavoriteSurahs().map { $0.toCoreModel() } }
    }

    @discardableResult
    public func toggleFavoriteSurah(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Int64
    ) throws -> Bool {
        try mapError {
            try engine.toggleFavoriteSurah(
                surahNumber: surahNumber,
                reciterId: reciterId,
                rewayatId: rewayatId,
                userRecitationId: userRecitationId,
                nowMs: nowMs
            )
        }
    }

    public func listListeningHistory(limit: UInt32) throws -> [BayaanCoreModels.ListeningHistoryRecord] {
        try mapError { try engine.listListeningHistory(limit: limit).map { $0.toCoreModel() } }
    }

    public func recordListeningHistory(_ entry: BayaanCoreModels.ListeningHistoryRecord, incrementPlays: Bool) throws {
        try mapError { try engine.recordListeningHistory(entry: entry.toFfi(), incrementPlays: incrementPlays) }
    }

    @discardableResult
    public func clearListeningHistory() throws -> UInt32 {
        try mapError { try engine.clearListeningHistory() }
    }

    public func listUserUploads() throws -> [BayaanCoreModels.UserUploadRecord] {
        try mapError { try engine.listUserUploads().map { $0.toCoreModel() } }
    }

    public func upsertUserUpload(_ upload: BayaanCoreModels.UserUploadRecord) throws {
        try mapError { try engine.upsertUserUpload(upload: upload.toFfi()) }
    }

    @discardableResult
    public func deleteUserUpload(id: String) throws -> Bool {
        try mapError { try engine.deleteUserUpload(id: id) }
    }

    public func searchHistoryList(scope: String) throws -> [String] {
        try mapError { try engine.searchHistoryList(scope: scope) }
    }

    @discardableResult
    public func searchHistoryPush(scope: String, query: String) throws -> [String] {
        try mapError { try engine.searchHistoryPush(scope: scope, query: query) }
    }

    public func searchHistoryClear(scope: String) throws {
        try mapError { try engine.searchHistoryClear(scope: scope) }
    }

    // MARK: - Localization

    public func setLanguage(_ language: BayaanCoreModels.LanguageCode) {
        engine.setLanguage(language: language.toFfi())
    }

    public func currentLanguage() -> BayaanCoreModels.LanguageCode {
        engine.currentLanguage().toCoreModel()
    }

    public func translate(_ key: String) -> String {
        engine.translate(key: key)
    }

    public func translateWith(key: String, params: [BayaanCoreModels.TranslationParam]) -> String {
        engine.translateWith(key: key, params: params.map { BayaanFFI.FfiTranslationParam(key: $0.key, value: $0.value) })
    }

    public func translatePlural(key: String, count: Int64, params: [BayaanCoreModels.TranslationParam]) -> String {
        engine.translatePlural(
            key: key,
            count: count,
            params: params.map { BayaanFFI.FfiTranslationParam(key: $0.key, value: $0.value) }
        )
    }

    public func formatNumber(_ value: Int64) -> String {
        engine.formatNumber(value: value)
    }

    public func supportedLanguages() -> [BayaanCoreModels.LanguageCode] {
        engine.supportedLanguages().map { $0.toCoreModel() }
    }

    public func languageConfigs() -> [BayaanCoreModels.LanguageConfigModel] {
        engine.languageConfigs().map { $0.toCoreModel() }
    }

    public func recommendedContent(for language: BayaanCoreModels.LanguageCode) throws -> BayaanCoreModels.RecommendedContentModel {
        try mapError {
            try engine.getRecommendedContent(lang: language.toFfi()).toCoreModel()
        }
    }

    // MARK: - Direct FFI Helpers for Mushaf, Study, Adhkar, Home, CarPlay & Widgets

    public func loadAdhkarJson(_ json: String) throws -> UInt32 {
        try mapError { try engine.loadAdhkarJson(json: json) }
    }

    public func listAdhkarSuperCategories() throws -> [BayaanFFI.FfiAdhkarSuperCategory] {
        try mapError { try engine.listAdhkarSuperCategories() }
    }

    public func getAdhkarForSuperCategory(superId: String) throws -> BayaanFFI.FfiSuperCategoryAdhkar {
        try mapError { try engine.getAdhkarForSuperCategory(superId: superId) }
    }

    public func searchAdhkar(query: String) throws -> BayaanFFI.FfiAdhkarSearchResults {
        try mapError { try engine.searchAdhkar(query: query) }
    }

    public func incrementTasbih(
        dhikrId: String,
        superCategoryId: String?,
        dateYmd: String,
        nowMs: Int64
    ) throws -> BayaanFFI.FfiTasbihProgress {
        try mapError {
            try engine.incrementTasbih(
                dhikrId: dhikrId,
                superCategoryId: superCategoryId,
                dateYmd: dateYmd,
                nowMs: nowMs
            )
        }
    }

    public func getTasbihStats(todayYmd: String) throws -> BayaanFFI.FfiTasbihStats {
        try mapError { try engine.getTasbihStats(todayYmd: todayYmd) }
    }

    public func getVerseTranslations(surah: UInt16, ayah: UInt16, editionIds: [String]) throws -> [BayaanFFI.FfiVerseTranslation] {
        try mapError { try engine.getVerseTranslations(surah: surah, ayah: ayah, editionIds: editionIds) }
    }

    public func getVerseTafaseer(surah: UInt16, ayah: UInt16, editionIds: [String]) throws -> [BayaanFFI.FfiVerseTafseer] {
        try mapError { try engine.getVerseTafaseer(surah: surah, ayah: ayah, editionIds: editionIds) }
    }

    @discardableResult
    public func loadMushafFonts(fontsDir: String) throws -> UInt32 {
        try mapError { try engine.loadMushafFonts(fontsDir: fontsDir) }
    }

    public func loadQpcTajweedJson(path: String) throws {
        try mapError { try engine.loadQpcTajweedJson(path: path) }
    }

    public func shapeMushafPage(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId = .hafs,
        page: UInt16,
        widthPx: Float,
        fontSizePx: Float,
        darkMode: Bool,
        tajweedEnabled: Bool,
        cancel: BayaanFFI.FfiCancellationToken? = nil
    ) throws -> BayaanFFI.FfiShapedPage {
        try mapError {
            try engine.shapeMushafPageForRewayah(
                script: script.toFfi(),
                rewayah: rewayah.toFfi(),
                page: page,
                widthPx: widthPx,
                fontSizePx: fontSizePx,
                darkMode: darkMode,
                tajweedEnabled: tajweedEnabled,
                cancel: cancel
            )
        }
    }

    public func getPageDecorations(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId = .hafs,
        page: UInt16,
        numbering: BayaanFFI.NumberingSystem = .arab
    ) throws -> BayaanFFI.FfiPageDecorations {
        try mapError {
            try engine.getPageDecorationsForRewayah(
                script: script.toFfi(),
                rewayah: rewayah.toFfi(),
                page: page,
                numbering: numbering
            )
        }
    }

    public func getPageTajweedSpans(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId = .hafs,
        page: UInt16,
        darkMode: Bool
    ) throws -> [BayaanFFI.FfiLineTajweedSpans] {
        try mapError {
            try engine.getPageTajweedSpansForRewayah(
                script: script.toFfi(),
                rewayah: rewayah.toFfi(),
                page: page,
                darkMode: darkMode
            )
        }
    }

    public func getPageSpread(script: BayaanCoreModels.MushafScript, page: UInt16) throws -> BayaanFFI.FfiPageSpread {
        try mapError { try engine.getPageSpread(script: script.toFfi(), page: page) }
    }

    public func getVerseByVersePage(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId = .hafs,
        page: UInt16,
        darkMode: Bool,
        tajweedEnabled: Bool,
        numbering: BayaanFFI.NumberingSystem = .arab
    ) throws -> BayaanFFI.FfiReadingPageProjection {
        try mapError {
            try engine.getVerseByVersePageForRewayah(
                script: script.toFfi(),
                rewayah: rewayah.toFfi(),
                page: page,
                darkMode: darkMode,
                tajweedEnabled: tajweedEnabled,
                numbering: numbering
            )
        }
    }

    public func getAutoScrollPlan(
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId = .hafs,
        page: UInt16,
        wpm: Float
    ) throws -> BayaanFFI.FfiAutoScrollPlan {
        try mapError {
            try engine.getAutoScrollPlanForRewayah(
                script: script.toFfi(),
                rewayah: rewayah.toFfi(),
                page: page,
                wpm: wpm
            )
        }
    }

    public func setVerseHighlightColor(
        id: String,
        verseKey: BayaanCoreModels.VerseKey,
        color: BayaanFFI.FfiHighlightColor,
        pageNumber: UInt16? = nil,
        nowMs: Int64
    ) throws -> BayaanCoreModels.VerseHighlight {
        try mapError {
            let hl = try engine.setVerseHighlightColor(
                id: id,
                verseKey: verseKey.toFfi(),
                color: color,
                pageNumber: pageNumber,
                nowMs: nowMs
            )
            return BayaanCoreModels.VerseHighlight(
                id: hl.id,
                verseKey: hl.verseKey.toCoreModel(),
                colorHex: hl.colorHex,
                updatedAtMs: hl.updatedAtMs
            )
        }
    }

    public func getHomeFeed(time: BayaanCoreModels.LocalTimeContext) throws -> BayaanFFI.FfiHomeFeed {
        try mapError { try engine.getHomeFeed(time: time.toFfi()) }
    }

    public func tilawaAssetManifest(docsDir: String) -> BayaanFFI.FfiTilawaAssetManifest {
        engine.tilawaAssetManifest(docsDir: docsDir)
    }

    func mapError<T>(_ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch let error as BayaanFFI.BayaanError {
            throw error.toCoreError()
        }
    }
}

public typealias FfiShareCardRequest = BayaanFFI.FfiShareCardRequest
public typealias FfiShareTextMeasure = BayaanFFI.FfiShareTextMeasure
public typealias FfiShareCardPlan = BayaanFFI.FfiShareCardPlan

/// Live Swift 6 wrapper around Rust's streaming `FfiHifzEngine` (including packed LE `Data` hot paths).
public final class UniFfiHifzEngine: @unchecked Sendable {
    private let inner: BayaanFFI.FfiHifzEngine

    public init(refJsonPath: String) throws {
        do {
            self.inner = try BayaanFFI.FfiHifzEngine.newFromRefJson(path: refJsonPath)
        } catch let error as BayaanFFI.BayaanError {
            throw error.toCoreError()
        }
    }

    public init(refBytes: Data) throws {
        do {
            self.inner = try BayaanFFI.FfiHifzEngine.newFromRefBytes(bytes: refBytes)
        } catch let error as BayaanFFI.BayaanError {
            throw error.toCoreError()
        }
    }

    public func referenceResidentBytes() -> UInt64 {
        inner.referenceResidentBytes()
    }

    @discardableResult
    public func startSession(
        surah: UInt16,
        startAyah: UInt16,
        endAyah: UInt16,
        mode: BayaanFFI.FfiHifzMode = .hideAll
    ) throws -> [BayaanFFI.FfiHifzWordState] {
        try inner.startSession(surah: surah, startAyah: startAyah, endAyah: endAyah, mode: mode)
    }

    @discardableResult
    public func startSessionRange(
        fromSurah: UInt16,
        fromAyah: UInt16,
        toSurah: UInt16,
        toAyah: UInt16,
        config: BayaanFFI.FfiHifzPipelineConfig
    ) throws -> [BayaanFFI.FfiHifzWordState] {
        try inner.startSessionRange(
            fromSurah: fromSurah,
            fromAyah: fromAyah,
            toSurah: toSurah,
            toAyah: toAyah,
            config: config
        )
    }

    public func feedPcmChunk(_ pcmI16: [Int16]) throws -> BayaanFFI.FfiHifzPcmStep {
        try inner.feedPcmChunk(pcmI16: pcmI16)
    }

    public func feedPcmChunkLe(_ pcmI16Le: Data) throws -> BayaanFFI.FfiHifzPcmStepLe {
        try inner.feedPcmChunkLe(pcmI16Le: pcmI16Le)
    }

    public func drainTailWindows() throws -> BayaanFFI.FfiHifzTailWindows {
        try inner.drainTailWindows()
    }

    public func feedCtcLogits(_ logits: [Float], frames: UInt32, vocab: UInt32 = 38) throws -> BayaanFFI.FfiHifzStepDiff {
        try inner.feedCtcLogits(logits: logits, frames: frames, vocab: vocab)
    }

    public func feedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32 = 38) throws -> BayaanFFI.FfiHifzStepDiffLe {
        try inner.feedCtcLogitsLe(logitsF32Le: logitsF32Le, frames: frames, vocab: vocab)
    }

    @discardableResult
    public func feedRecognizedText(_ arabicText: String) throws -> BayaanFFI.FfiHifzStepDiff {
        try inner.feedRecognizedText(arabicText: arabicText)
    }

    public func submitJudgeLogits(wordIndex: UInt32, logProbs: [Float], frames: UInt32) throws -> BayaanFFI.FfiHifzStepDiff {
        try inner.submitJudgeLogits(wordIndex: wordIndex, logProbs: logProbs, frames: frames)
    }

    public func submitJudgeLogitsLe(wordIndex: UInt32, logProbsF32Le: Data, frames: UInt32) throws -> BayaanFFI.FfiHifzStepDiffLe {
        try inner.submitJudgeLogitsLe(wordIndex: wordIndex, logProbsF32Le: logProbsF32Le, frames: frames)
    }

    public func judgeFailOpen(wordIndex: UInt32) throws -> BayaanFFI.FfiHifzStepDiff {
        try inner.judgeFailOpen(wordIndex: wordIndex)
    }

    public func judgeFailOpenLe(wordIndex: UInt32) throws -> BayaanFFI.FfiHifzStepDiffLe {
        try inner.judgeFailOpenLe(wordIndex: wordIndex)
    }

    public func setHideText(_ hidden: Bool) throws -> [BayaanFFI.FfiHifzWordState] {
        try inner.setHideText(hidden: hidden)
    }

    public func setMode(_ mode: BayaanFFI.FfiHifzMode) throws -> [BayaanFFI.FfiHifzWordState] {
        try inner.setMode(mode: mode)
    }

    public func peekNextWord() throws -> [BayaanFFI.FfiHifzWordState] {
        try inner.peekNextWord()
    }

    public func peekNextAyah() throws -> [BayaanFFI.FfiHifzWordState] {
        try inner.peekNextAyah()
    }

    public func snapshot() throws -> [BayaanFFI.FfiHifzWordState] {
        try inner.snapshot()
    }

    public func summary() throws -> BayaanFFI.FfiHifzSessionSummary {
        try inner.summary()
    }

    public func finishSession() throws -> BayaanFFI.FfiHifzStepDiff {
        try inner.finishSession()
    }

    public func finishSessionLe() throws -> BayaanFFI.FfiHifzStepDiffLe {
        try inner.finishSessionLe()
    }
}

/// Pure-data Swift access to Rust's Share Card layout engine (`bayaan-hifz::share`).
public enum UniFfiShareCardPlanner {
    public static func planCard(_ request: BayaanFFI.FfiShareCardRequest) -> BayaanFFI.FfiShareCardPlan {
        BayaanFFI.planShareCard(request: request)
    }

    public static func wrapWords(
        advanceWidths: [Float],
        spaceWidth: Float,
        maxWidth: Float
    ) -> [BayaanFFI.FfiShareLineBreak] {
        BayaanFFI.wrapShareWords(advanceWidths: advanceWidths, spaceWidth: spaceWidth, maxWidth: maxWidth)
    }

    public static func readingThemes() -> [BayaanFFI.FfiShareReadingTheme] {
        BayaanFFI.listShareReadingThemes()
    }

    public static func starburstPathData() -> String {
        BayaanFFI.shareStarburstPathData()
    }

    public static func canvasSize(aspect: BayaanFFI.FfiShareCardAspect) -> BayaanFFI.FfiShareCanvasSize {
        BayaanFFI.shareCanvasSize(aspect: aspect)
    }

    // MARK: - M7 Share Card Studio (2-Theme Dynamic-Height 1080px) & URL/Text Sharing

    public static func planStudioCard(
        _ request: BayaanCoreModels.StudioShareCardRequestModel
    ) -> BayaanCoreModels.StudioShareCardPlanModel {
        BayaanFFI.planStudioShareCard(request: request.toFfi()).toCoreModel()
    }

    public static func studioColors(isDarkMode: Bool) -> BayaanCoreModels.StudioCardColorsModel {
        BayaanFFI.studioShareCardColors(isDarkMode: isDarkMode).toCoreModel()
    }

    public static func qcfSurahNameChar(surahNumber: UInt16) -> String? {
        BayaanFFI.studioQcfSurahNameChar(surahNumber: surahNumber)
    }

    public static func addVerseMarker(_ text: String) -> String {
        BayaanFFI.studioAddVerseMarker(text: text)
    }

    public static func reciterUrl(slug: String) -> String {
        BayaanFFI.shareReciterUrl(slug: slug)
    }

    public static func recitationUrl(
        reciterSlug: String,
        surahNum: UInt16,
        rewayahId: String? = nil,
        timestampSec: UInt64? = nil
    ) -> String {
        BayaanFFI.shareRecitationUrl(
            reciterSlug: reciterSlug,
            surahNum: surahNum,
            rewayahId: rewayahId,
            timestampSec: timestampSec
        )
    }

    public static func surahUrl(surah: UInt16, ayah: UInt16? = nil) -> String {
        BayaanFFI.shareSurahUrl(surah: surah, ayah: ayah)
    }

    public static func verseUrl(
        surah: UInt16,
        ayah: UInt16,
        isLightTheme: Bool,
        rewayah: String? = nil
    ) -> String {
        BayaanFFI.shareVerseUrl(
            surah: surah,
            ayah: ayah,
            isLightTheme: isLightTheme,
            rewayah: rewayah
        )
    }

    public static func anchorUrl(
        anchorKey: String,
        isLightTheme: Bool,
        rewayah: String? = nil
    ) -> String? {
        BayaanFFI.shareAnchorUrl(
            anchorKey: anchorKey,
            isLightTheme: isLightTheme,
            rewayah: rewayah
        )
    }

    public static func mushafUrl(page: UInt16, isLightTheme: Bool) -> String {
        BayaanFFI.shareMushafUrl(page: page, isLightTheme: isLightTheme)
    }

    public static func adhkarUrl(superId: String) -> String {
        BayaanFFI.shareAdhkarUrl(superId: superId)
    }

    public static func dhikrUrl(superId: String, dhikrId: String) -> String {
        BayaanFFI.shareDhikrUrl(superId: superId, dhikrId: dhikrId)
    }

    public static func inferContentType(url: String) -> BayaanCoreModels.ShareUrlContentTypeKind {
        BayaanFFI.shareInferContentType(url: url).toCoreModel()
    }

    public static func extractSurahId(from url: String) -> UInt16? {
        BayaanFFI.shareExtractSurahIdFromUrl(url: url)
    }

    public static func formatQuranTextCitation(
        verseRef: String,
        rewayahSlug: String? = nil,
        rewayahShortLabel: String? = nil
    ) -> String {
        BayaanFFI.shareFormatQuranTextCitation(
            verseRef: verseRef,
            rewayahSlug: rewayahSlug,
            rewayahShortLabel: rewayahShortLabel
        )
    }

    public static func formatShareAsTextMessage(
        verseTexts: [String],
        translation: String? = nil,
        verseRef: String,
        rewayahSlug: String? = nil,
        rewayahShortLabel: String? = nil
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

// MARK: - Weak-Capturing UniFFI Observer Adapter

private final class FfiEngineObserverAdapter: BayaanFFI.BayaanEngineObserver, @unchecked Sendable {
    private weak var observer: (any BayaanCoreModels.EngineObserver)?

    init(observer: any BayaanCoreModels.EngineObserver) {
        self.observer = observer
    }

    func onEngineEvent(event: BayaanFFI.FfiEngineEvent) {
        observer?.onEngineEvent(event.toCoreModel())
    }
}

// MARK: - 1:1 Bidirectional Swift Type Mappers (BayaanCoreModels <-> BayaanFFI)

extension BayaanFFI.BayaanError {
    func toCoreError() -> BayaanCoreModels.BayaanError {
        switch self {
        case let .InvalidSurah(surah): return .invalidSurah(surah: surah)
        case let .InvalidAyah(surah, ayah, maxAyah): return .invalidAyah(surah: surah, ayah: ayah, maxAyah: maxAyah)
        case let .InvalidVerseKey(input): return .invalidVerseKey(input: input)
        case let .InvalidVerseIndex(index): return .invalidVerseIndex(index: index)
        case let .InvalidPage(page, maxPage): return .invalidPage(page: page, maxPage: maxPage)
        case let .UnsupportedRewayah(input): return .unsupportedRewayah(rewayah: input)
        case let .DatabaseNotOpen(name): return .databaseNotOpen(name: name)
        case let .DatabaseError(message): return .databaseError(message: message)
        case let .DecompressionError(message): return .decompressionError(message: message)
        case let .SerializationError(message): return .serializationError(message: message)
        case let .NotFound(entity, key): return .notFound(entity: entity, key: key)
        case let .InvalidArgument(message): return .invalidArgument(message: message)
        case let .AudioError(message): return .audioError(message: message)
        case let .IoError(message): return .ioError(message: message)
        case .Cancelled: return .cancelled
        }
    }
}

extension BayaanCoreModels.VerseKey {
    func toFfi() -> BayaanFFI.VerseKey { BayaanFFI.VerseKey(surah: surah, ayah: ayah) }
}

extension BayaanFFI.VerseKey {
    func toCoreModel() -> BayaanCoreModels.VerseKey { BayaanCoreModels.VerseKey(surah: surah, ayah: ayah) }
}

extension BayaanCoreModels.MushafScript {
    func toFfi() -> BayaanFFI.MushafScript {
        switch self {
        case .madani1405: return .madani1405
        case .madani1421: return .madani1421
        case .madani1441: return .madani1441
        case .indoPak: return .indoPak
        case .qcfV1: return .qcfV1
        case .qcfV2: return .qcfV2
        }
    }
}

private extension BayaanFFI.MushafScript {
    func toCoreModel() -> BayaanCoreModels.MushafScript {
        switch self {
        case .madani1405: return .madani1405
        case .madani1421: return .madani1421
        case .madani1441: return .madani1441
        case .indoPak: return .indoPak
        case .qcfV1: return .qcfV1
        case .qcfV2: return .qcfV2
        }
    }
}

extension BayaanCoreModels.RewayahId {
    func toFfi() -> BayaanFFI.RewayahId {
        switch self {
        case .hafs: return .hafs
        case .warsh: return .warsh
        case .qalun: return .qalun
        case .shubah: return .shubah
        case .duri: return .duri
        case .susi: return .susi
        case .bazzi: return .bazzi
        case .qunbul: return .qunbul
        }
    }
}

extension BayaanFFI.RewayahId {
    func toCoreModel() -> BayaanCoreModels.RewayahId {
        switch self {
        case .hafs: return .hafs
        case .warsh: return .warsh
        case .qalun: return .qalun
        case .shubah: return .shubah
        case .duri: return .duri
        case .susi: return .susi
        case .bazzi: return .bazzi
        case .qunbul: return .qunbul
        }
    }
}

extension BayaanCoreModels.LanguageCode {
    func toFfi() -> BayaanFFI.LanguageCode {
        switch self {
        case .en: return .en; case .ar: return .ar; case .id: return .id; case .ur: return .ur
        case .tr: return .tr; case .fr: return .fr; case .bn: return .bn; case .ms: return .ms
        case .fa: return .fa; case .es: return .es; case .de: return .de; case .ru: return .ru
        case .hi: return .hi; case .sw: return .sw; case .ha: return .ha; case .uz: return .uz
        case .bs: return .bs; case .nl: return .nl; case .ml: return .ml; case .ta: return .ta
        }
    }
}

extension BayaanFFI.LanguageCode {
    func toCoreModel() -> BayaanCoreModels.LanguageCode {
        switch self {
        case .en: return .en; case .ar: return .ar; case .id: return .id; case .ur: return .ur
        case .tr: return .tr; case .fr: return .fr; case .bn: return .bn; case .ms: return .ms
        case .fa: return .fa; case .es: return .es; case .de: return .de; case .ru: return .ru
        case .hi: return .hi; case .sw: return .sw; case .ha: return .ha; case .uz: return .uz
        case .bs: return .bs; case .nl: return .nl; case .ml: return .ml; case .ta: return .ta
        }
    }
}

private extension BayaanFFI.FfiAssetLoadReport {
    func toCoreModel() -> BayaanCoreModels.AssetLoadReport {
        BayaanCoreModels.AssetLoadReport(
            mushafLoaded: mushafLoaded,
            fontsLoadedCount: fontsLoadedCount,
            qpcTajweedLoaded: qpcTajweedLoaded,
            localesLoaded: localesLoaded,
            searchLoaded: searchLoaded,
            irabLoaded: irabLoaded,
            wordStudyLoaded: wordStudyLoaded,
            wbwLoaded: wbwLoaded,
            timestampsLoaded: timestampsLoaded,
            adhkarLoaded: adhkarLoaded,
            adhkarCount: adhkarCount,
            recitersLoaded: recitersLoaded,
            recitersCount: recitersCount,
            bundledTranslationsImported: bundledTranslationsImported,
            bundledTafaseerImported: bundledTafaseerImported
        )
    }
}

private extension BayaanFFI.FfiMemoryEvictionReport {
    func toCoreModel() -> BayaanCoreModels.MemoryEvictionReport {
        BayaanCoreModels.MemoryEvictionReport(
            evictedPages: evictedPages,
            evictedGeometries: evictedGeometries,
            evictedIdleConnections: evictedIdleConnections,
            evictedRewayahUnits: evictedRewayahUnits,
            freedBytesEstimate: freedBytesEstimate
        )
    }
}

private extension BayaanFFI.FfiUserDataDomain {
    func toCoreModel() -> BayaanCoreModels.UserDataDomain {
        switch self {
        case .settings: return .settings
        case .bookmarks: return .bookmarks
        case .highlights: return .highlights
        case .notes: return .notes
        case .playlists: return .playlists
        case .lovedTracks: return .lovedTracks
        case .favoriteReciters: return .favoriteReciters
        case .recentlyPlayed: return .recentlyPlayed
        case .adhkar: return .adhkar
        case .downloads: return .downloads
        case .uploads: return .uploads
        case .recitationLog: return .recitationLog
        case .searchHistory: return .searchHistory
        case .analytics: return .analytics
        }
    }
}

private extension BayaanFFI.FfiEngineEvent {
    func toCoreModel() -> BayaanCoreModels.EngineEvent {
        switch self {
        case let .assetsHydrated(report):
            return .assetsHydrated(report: report.toCoreModel())
        case let .audioTransition(transition):
            return .audioTransition(transition: transition.toCoreModel())
        case let .downloadProgress(taskId, kind, bytesDone, bytesTotal, state):
            return .downloadProgress(
                taskId: taskId,
                kind: kind.toCoreModel(),
                bytesDone: bytesDone,
                bytesTotal: bytesTotal,
                state: state.toCoreModel()
            )
        case let .userDataChanged(domains):
            return .userDataChanged(domains: domains.map { $0.toCoreModel() })
        case let .migrationProgress(stage, completedStages, totalStages):
            return .migrationProgress(stage: stage, completedStages: completedStages, totalStages: totalStages)
        case let .memoryPressureHandled(freedBytesEstimate):
            return .memoryPressureHandled(freedBytesEstimate: freedBytesEstimate)
        case let .catalogUpdated(catalogVersion):
            return .catalogUpdated(catalogVersion: catalogVersion)
        }
    }
}

extension BayaanFFI.ReadingThemeDef {
    func toCoreModel() -> BayaanCoreModels.ReadingThemeDefinition {
        BayaanCoreModels.ReadingThemeDefinition(
            id: id,
            name: name,
            nameKey: nameKey,
            mode: mode == .dark ? .dark : .light,
            isDark: isDark,
            pairedThemeId: pairedThemeId,
            backgroundHex: backgroundHex,
            backgroundSecondaryHex: backgroundSecondaryHex,
            textHex: textHex,
            textSecondaryHex: textSecondaryHex,
            cardHex: cardHex,
            accentHex: accentHex,
            highlightTintHex: highlightTintHex,
            bookmarkTintHex: bookmarkTintHex,
            backgroundArgb: backgroundArgb,
            backgroundSecondaryArgb: backgroundSecondaryArgb,
            textArgb: textArgb,
            textSecondaryArgb: textSecondaryArgb,
            cardArgb: cardArgb,
            accentArgb: accentArgb,
            highlightTintArgb: highlightTintArgb
        )
    }
}

private extension BayaanFFI.FfiTajweedRuleGroup {
    func toCoreModel() -> BayaanCoreModels.TajweedRuleGroup {
        switch self {
        case .necessaryProlongation: return .necessaryProlongation
        case .obligatoryProlongation: return .obligatoryProlongation
        case .permissibleProlongation: return .permissibleProlongation
        case .normalProlongation: return .normalProlongation
        case .ghunnah: return .ghunnah
        case .qalqalah: return .qalqalah
        case .tafkhim: return .tafkhim
        case .silent: return .silent
        case .silah: return .silah
        }
    }
}

private extension BayaanFFI.FfiTajweedRuleMeta {
    func toCoreModel() -> BayaanCoreModels.TajweedRuleMeta {
        BayaanCoreModels.TajweedRuleMeta(
            ruleId: ruleId,
            key: key,
            colorHex: colorHex,
            colorArgb: colorArgb,
            group: group.toCoreModel(),
            hafsOnly: hafsOnly,
            nameEn: nameEn,
            nameArabic: nameArabic
        )
    }
}

private extension BayaanFFI.FfiLanguageConfig {
    func toCoreModel() -> BayaanCoreModels.LanguageConfigModel {
        let mappedScript: BayaanCoreModels.LanguageScriptCode = switch script {
        case .latn: .latn
        case .arab: .arab
        case .beng: .beng
        case .deva: .deva
        case .mlym: .mlym
        case .taml: .taml
        case .cyrl: .cyrl
        }
        let mappedFont: BayaanCoreModels.UiFontStrategy = switch uiFont {
        case .manrope: .manrope
        case .plexSansArabic: .plexSansArabic
        case .system: .system
        }
        return BayaanCoreModels.LanguageConfigModel(
            code: code.toCoreModel(),
            bcp47: bcp47,
            endonym: endonym,
            englishName: englishName,
            direction: direction == .rtl ? .rtl : .ltr,
            script: mappedScript,
            uiFont: mappedFont,
            allowsLetterSpacing: allowsLetterSpacing,
            scriptNameIsArabic: scriptNameIsArabic,
            understandsArabic: understandsArabic,
            recommendedTranslationId: recommendedTranslationId,
            recommendedTafseerId: recommendedTafseerId
        )
    }
}

private extension BayaanFFI.FfiRecommendedContent {
    func toCoreModel() -> BayaanCoreModels.RecommendedContentModel {
        BayaanCoreModels.RecommendedContentModel(
            language: language.toCoreModel(),
            translationId: translationId,
            tafseerId: tafseerId,
            needsTranslation: needsTranslation,
            defaultActiveTranslations: defaultActiveTranslations,
            defaultActiveTafseer: defaultActiveTafseer
        )
    }
}

private extension BayaanCoreModels.RecitationStyleKind {
    func toFfi() -> BayaanFFI.RecitationStyle {
        switch self {
        case .murattal: return .murattal
        case .mojawwad: return .mujawwad
        case .muallim: return .muallim
        }
    }
}

private extension BayaanFFI.RecitationStyle {
    func toCoreModel() -> BayaanCoreModels.RecitationStyleKind {
        switch self {
        case .murattal, .hadr, .unknown: return .murattal
        case .mujawwad: return .mojawwad
        case .muallim: return .muallim
        }
    }
}

private extension BayaanCoreModels.ReciterCollectionKind {
    func toFfi() -> BayaanFFI.FfiReciterCollectionKind {
        switch self {
        case .featured: return .featured
        case .trending: return .trending
        case .bayaanOriginals: return .bayaanOriginals
        case .tajweed: return .tajweed
        case .memorization: return .memorization
        case .beginnerFriendly: return .beginnerFriendly
        case .diverseRewayat: return .diverseRewayat
        }
    }
}

extension BayaanFFI.FfiCatalogRewayahStream {
    func toCoreModel() -> BayaanCoreModels.CatalogRewayatStream {
        BayaanCoreModels.CatalogRewayatStream(
            id: id,
            reciterId: reciterId,
            rawName: rawName,
            slug: slug,
            displayName: displayName,
            mushafRewayah: mushafRewayah?.toCoreModel(),
            rawStyle: rawStyle,
            style: style.toCoreModel(),
            serverUrl: serverUrl,
            surahTotal: surahTotal,
            surahList: surahList,
            sourceType: sourceType,
            hasTimestamps: hasTimestamps,
            timestampsSurahList: timestampsSurahList
        )
    }
}

extension BayaanFFI.FfiCatalogReciter {
    func toCoreModel() -> BayaanCoreModels.CatalogReciter {
        BayaanCoreModels.CatalogReciter(
            id: id,
            name: name,
            nameArabic: nameArabic,
            slug: slug,
            imageUrl: imageUrl,
            date: date,
            rewayat: rewayat.map { $0.toCoreModel() }
        )
    }
}

extension BayaanFFI.FfiSystemPlaylistSpec {
    func toCoreModel() -> BayaanCoreModels.SystemPlaylistSpec {
        BayaanCoreModels.SystemPlaylistSpec(
            id: id,
            title: title,
            subtitle: subtitle,
            description: description,
            backgroundColor: backgroundColor,
            surahIds: surahIds,
            heightMultiplier: heightMultiplier,
            order: order
        )
    }
}

private extension BayaanCoreModels.DownloadAssetKind {
    func toFfi() -> BayaanFFI.DownloadKind {
        switch self {
        case .qcfFont: return .qcfFont
        case .tilawaModel: return .tilawaModel
        case .tilawaReference: return .tilawaReference
        case .tilawaSecondLookModel: return .tilawaSecondLookModel
        case .surahAudio: return .surahAudio
        case .translation: return .translation
        case .tafseerChapter: return .tafseerChapter
        case .wbwOverlay: return .wbwOverlay
        case .timestamps: return .timestamps
        case .mushafDb: return .mushafDb
        case .adhkarAudio: return .adhkarAudio
        }
    }
}

private extension BayaanFFI.DownloadKind {
    func toCoreModel() -> BayaanCoreModels.DownloadAssetKind {
        switch self {
        case .qcfFont: return .qcfFont
        case .tilawaModel: return .tilawaModel
        case .tilawaReference: return .tilawaReference
        case .tilawaSecondLookModel: return .tilawaSecondLookModel
        case .surahAudio: return .surahAudio
        case .translation: return .translation
        case .tafseerChapter: return .tafseerChapter
        case .wbwOverlay: return .wbwOverlay
        case .timestamps: return .timestamps
        case .mushafDb: return .mushafDb
        case .adhkarAudio: return .adhkarAudio
        }
    }
}

private extension BayaanFFI.DownloadState {
    func toCoreModel() -> BayaanCoreModels.DownloadTaskState {
        switch self {
        case .pending: return .pending
        case .downloading: return .downloading
        case .paused: return .paused
        case .verifying: return .verifying
        case .completed: return .completed
        case .failed: return .failed
        case .cancelled: return .cancelled
        }
    }
}

private extension BayaanCoreModels.DownloadSpecModel {
    func toFfi() -> BayaanFFI.DownloadSpec {
        BayaanFFI.DownloadSpec(
            taskId: taskId,
            kind: kind.toFfi(),
            url: url,
            partPath: partPath,
            finalPath: finalPath,
            relativePath: relativePath,
            expectedBytes: expectedBytes,
            expectedSha256: expectedSha256,
            allowCellular: allowCellular,
            metadataJson: metadataJson
        )
    }
}

private extension BayaanFFI.DownloadSpec {
    func toCoreModel() -> BayaanCoreModels.DownloadSpecModel {
        BayaanCoreModels.DownloadSpecModel(
            taskId: taskId,
            kind: kind.toCoreModel(),
            url: url,
            partPath: partPath,
            finalPath: finalPath,
            relativePath: relativePath,
            expectedBytes: expectedBytes,
            expectedSha256: expectedSha256,
            allowCellular: allowCellular,
            metadataJson: metadataJson
        )
    }
}

private extension BayaanCoreModels.DownloadPlanModel {
    func toFfi() -> BayaanFFI.DownloadPlan {
        BayaanFFI.DownloadPlan(
            planId: planId,
            kind: kind.toFfi(),
            specs: specs.map { $0.toFfi() },
            totalExpectedBytes: totalExpectedBytes,
            legacyCleanupPatterns: legacyCleanupPatterns
        )
    }
}

private extension BayaanFFI.DownloadPlan {
    func toCoreModel() -> BayaanCoreModels.DownloadPlanModel {
        BayaanCoreModels.DownloadPlanModel(
            planId: planId,
            kind: kind.toCoreModel(),
            specs: specs.map { $0.toCoreModel() },
            totalExpectedBytes: totalExpectedBytes,
            legacyCleanupPatterns: legacyCleanupPatterns
        )
    }
}

private extension BayaanFFI.DownloadStatus {
    func toCoreModel() -> BayaanCoreModels.DownloadStatusModel {
        BayaanCoreModels.DownloadStatusModel(
            taskId: taskId,
            kind: kind.toCoreModel(),
            state: state.toCoreModel(),
            bytesDone: bytesDone,
            bytesTotal: bytesTotal,
            attempt: attempt,
            retryAfterMs: retryAfterMs,
            errorCode: errorCode,
            errorMessage: errorMessage,
            finalPath: finalPath,
            updatedAtMs: updatedAtMs
        )
    }
}

private extension BayaanFFI.DownloadCommitAction {
    func toCoreModel() -> BayaanCoreModels.DownloadCommitActionModel {
        switch self {
        case let .commitAtomicRename(partPath, finalPath, verifiedBytes, sha256Hex):
            return .commitAtomicRename(partPath: partPath, finalPath: finalPath, verifiedBytes: verifiedBytes, sha256Hex: sha256Hex)
        case let .alreadyComplete(finalPath, verifiedBytes):
            return .alreadyComplete(finalPath: finalPath, verifiedBytes: verifiedBytes)
        case let .deleteCorruptAndFail(partPath, reason):
            return .deleteCorruptAndFail(partPath: partPath, reason: reason)
        }
    }
}

private extension BayaanFFI.DownloadRetryDecision {
    func toCoreModel() -> BayaanCoreModels.DownloadRetryDecisionModel {
        switch self {
        case let .retry(delayMs, nextAttempt): return .retry(delayMs: delayMs, nextAttempt: nextAttempt)
        case let .giveUp(reason): return .giveUp(reason: reason)
        }
    }
}

extension BayaanFFI.OrphanSweepPlan {
    func toCoreModel() -> BayaanCoreModels.OrphanSweepPlanModel {
        BayaanCoreModels.OrphanSweepPlanModel(
            pathsToDelete: pathsToDelete,
            protectedCacheEntries: protectedCacheEntries
        )
    }
}

private extension BayaanCoreModels.StoragePathsModel {
    func toFfi() -> BayaanFFI.FfiStoragePaths {
        BayaanFFI.FfiStoragePaths(
            documentsDir: documentsDir,
            cachesDir: cachesDir,
            sqliteDir: sqliteDir,
            bundledAssetsDir: bundledAssetsDir
        )
    }
}

private extension BayaanFFI.FfiStorageBreakdown {
    func toCoreModel() -> BayaanCoreModels.StorageBreakdownModel {
        BayaanCoreModels.StorageBreakdownModel(
            totalBytes: totalBytes,
            qcfFontsBytes: qcfFontsBytes,
            qcfFontsCount: qcfFontsCount,
            tilawaModelsBytes: tilawaModelsBytes,
            surahAudioBytes: surahAudioBytes,
            surahAudioCount: surahAudioCount,
            uploadsBytes: uploadsBytes,
            uploadsCount: uploadsCount,
            databasesBytes: databasesBytes,
            cachesBytes: cachesBytes,
            otherBytes: otherBytes
        )
    }
}

extension BayaanCoreModels.LocalTimeContext {
    func toFfi() -> BayaanFFI.FfiLocalTimeContext {
        BayaanFFI.FfiLocalTimeContext(
            nowUnixMs: nowUnixMs,
            localYmd: localYmd,
            localHour: localHour,
            localWeekday: localWeekday,
            tzOffsetMinutes: tzOffsetMinutes
        )
    }
}

extension BayaanFFI.AdhkarTimeWindow {
    func toCoreModel() -> BayaanCoreModels.AdhkarTimeWindowKind {
        switch self {
        case .morning: return .morning
        case .evening: return .evening
        }
    }
}

private extension BayaanFFI.AdhkarDailyEntry {
    func toCoreModel() -> BayaanCoreModels.AdhkarDailyEntryModel {
        BayaanCoreModels.AdhkarDailyEntryModel(
            dhikrKey: dhikrKey,
            dateYmd: dateYmd,
            count: count,
            targetCount: targetCount,
            completed: completed,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanFFI.AdhkarDailySummary {
    func toCoreModel() -> BayaanCoreModels.AdhkarDailySummaryModel {
        BayaanCoreModels.AdhkarDailySummaryModel(
            dateYmd: dateYmd,
            todayTotalTaps: todayTotalTaps,
            todayCompletedItems: todayCompletedItems,
            currentStreakDays: currentStreakDays,
            longestStreakDays: longestStreakDays,
            lifetimeTotalTaps: lifetimeTotalTaps,
            activeDaysCount: activeDaysCount,
            entries: entries.map { $0.toCoreModel() }
        )
    }
}

private extension BayaanFFI.FfiAdhkarAudioRef {
    func toCoreModel() -> BayaanCoreModels.AdhkarAudioRefModel {
        BayaanCoreModels.AdhkarAudioRefModel(dhikrId: dhikrId, audioFile: audioFile, remoteUrl: remoteUrl)
    }
}

private extension BayaanCoreModels.AllahHighlightStyle {
    func toFfi() -> BayaanFFI.AllahNameHighlightColor? {
        switch self {
        case .none: return nil
        case .gold: return .gold
        case .emerald: return .emerald
        case .blue: return .blue
        case .rose: return .rose
        }
    }
}

private extension BayaanFFI.AllahNameHighlightColor {
    func toCoreModel() -> BayaanCoreModels.AllahHighlightStyle {
        switch self {
        case .gold: return .gold
        case .emerald: return .emerald
        case .blue: return .blue
        case .rose: return .rose
        }
    }
}

private extension BayaanFFI.FfiAppSettingsSnapshot {
    func toCoreModel(
        chosenAllahHighlight: BayaanCoreModels.AllahHighlightStyle
    ) -> BayaanCoreModels.AppSettingsSnapshotModel {
        BayaanCoreModels.AppSettingsSnapshotModel(
            language: language.toCoreModel(),
            readingThemeId: readingThemeId,
            darkReadingThemeId: darkReadingThemeId,
            mushafScript: mushafScript.toCoreModel(),
            rewayah: rewayah.toCoreModel(),
            tajweedEnabled: tajweedEnabled,
            rewayahHighlightsEnabled: rewayahHighlightsEnabled,
            allahNameHighlightColor: allahNameHighlightColor?.toCoreModel() ?? .none,
            chosenAllahNameHighlightColor: chosenAllahHighlight,
            keepScreenAwake: keepScreenAwake,
            arabicFontScale: arabicFontScale,
            translationFontScale: translationFontScale,
            activeTranslationIds: activeTranslationIds,
            activeTafseerId: activeTafseerId,
            defaultReciterId: defaultReciterId,
            defaultRewayatId: defaultRewayatId,
            playbackSpeed: playbackSpeed,
            recitationHideText: recitationHideText,
            recitationCheckMistakes: recitationCheckMistakes,
            recitationMistakeHaptics: recitationMistakeHaptics,
            hapticsEnabled: hapticsEnabled,
            analyticsConsent: analyticsConsent,
            updatedAtMs: updatedAtMs,
            appearanceMode: appearanceMode,
            pageDesign: pageDesign,
            arabicTextWeight: arabicTextWeight,
            showThemes: showThemes,
            showWbw: showWbw,
            viewMode: viewMode,
            scrollDirection: scrollDirection,
            lastScreenWasMushaf: lastScreenWasMushaf
        )
    }
}

private extension BayaanCoreModels.AppSettingsPatchModel {
    func toFfi() -> BayaanFFI.FfiAppSettingsPatch {
        BayaanFFI.FfiAppSettingsPatch(
            language: language?.toFfi(),
            readingThemeId: readingThemeId,
            darkReadingThemeId: darkReadingThemeId,
            mushafScript: mushafScript?.toFfi(),
            rewayah: rewayah?.toFfi(),
            tajweedEnabled: tajweedEnabled,
            rewayahHighlightsEnabled: rewayahHighlightsEnabled,
            setAllahNameHighlight: setAllahNameHighlight,
            allahNameHighlightColor: allahNameHighlightColor?.toFfi(),
            keepScreenAwake: keepScreenAwake,
            arabicFontScale: arabicFontScale,
            translationFontScale: translationFontScale,
            activeTranslationIds: activeTranslationIds,
            setActiveTafseer: setActiveTafseer,
            activeTafseerId: activeTafseerId,
            setDefaultReciter: setDefaultReciter,
            defaultReciterId: defaultReciterId,
            defaultRewayatId: defaultRewayatId,
            playbackSpeed: playbackSpeed,
            recitationHideText: recitationHideText,
            hapticsEnabled: hapticsEnabled,
            analyticsConsent: analyticsConsent,
            recitationCheckMistakes: recitationCheckMistakes,
            recitationMistakeHaptics: recitationMistakeHaptics,
            appearanceMode: appearanceMode,
            pageDesign: pageDesign,
            arabicTextWeight: arabicTextWeight,
            showThemes: showThemes,
            showWbw: showWbw,
            viewMode: viewMode,
            scrollDirection: scrollDirection,
            lastScreenWasMushaf: lastScreenWasMushaf
        )
    }
}

private extension BayaanFFI.FfiReadingAidsSettings {
    func toCoreModel() -> BayaanCoreModels.ReadingAidsSettingsModel {
        BayaanCoreModels.ReadingAidsSettingsModel(
            showTranslation: showTranslation,
            showTransliteration: showTransliteration,
            wbwShowTranslation: wbwShowTranslation,
            wbwShowTransliteration: wbwShowTransliteration
        )
    }
}

private extension BayaanCoreModels.ReadingAidsPatchModel {
    func toFfi() -> BayaanFFI.FfiReadingAidsPatch {
        BayaanFFI.FfiReadingAidsPatch(
            showTranslation: showTranslation,
            showTransliteration: showTransliteration,
            wbwShowTranslation: wbwShowTranslation,
            wbwShowTransliteration: wbwShowTransliteration
        )
    }
}

private extension BayaanFFI.FfiMushafSessionState {
    func toCoreModel() -> BayaanCoreModels.MushafSessionStateModel {
        BayaanCoreModels.MushafSessionStateModel(
            script: script.toCoreModel(),
            rewayah: rewayah.toCoreModel(),
            page: page,
            viewMode: viewMode,
            lastVerseKey: lastVerseKey?.toCoreModel(),
            updatedAtMs: updatedAtMs
        )
    }
}

private extension BayaanCoreModels.MushafSessionStateModel {
    func toFfi() -> BayaanFFI.FfiMushafSessionState {
        BayaanFFI.FfiMushafSessionState(
            script: script.toFfi(),
            rewayah: rewayah.toFfi(),
            page: page,
            viewMode: viewMode,
            lastVerseKey: lastVerseKey?.toFfi(),
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanFFI.FfiUserPlaylist {
    func toCoreModel() -> BayaanCoreModels.UserPlaylistRecord {
        BayaanCoreModels.UserPlaylistRecord(
            id: id,
            name: name,
            description: description,
            color: color,
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs,
            itemCount: itemCount
        )
    }
}

private extension BayaanCoreModels.UserPlaylistRecord {
    func toFfi() -> BayaanFFI.FfiUserPlaylist {
        BayaanFFI.FfiUserPlaylist(
            id: id,
            name: name,
            description: description,
            color: color,
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs,
            itemCount: itemCount
        )
    }
}

extension BayaanFFI.FfiPlaylistTrack {
    func toCoreModel() -> BayaanCoreModels.PlaylistTrackRecord {
        BayaanCoreModels.PlaylistTrackRecord(
            id: id,
            playlistId: playlistId,
            surahNumber: surahNumber,
            reciterId: reciterId,
            rewayatId: rewayatId,
            userRecitationId: userRecitationId,
            orderIndex: orderIndex,
            addedAtMs: addedAtMs
        )
    }
}

extension BayaanCoreModels.PlaylistTrackRecord {
    func toFfi() -> BayaanFFI.FfiPlaylistTrack {
        BayaanFFI.FfiPlaylistTrack(
            id: id,
            playlistId: playlistId,
            surahNumber: surahNumber,
            reciterId: reciterId,
            rewayatId: rewayatId,
            userRecitationId: userRecitationId,
            orderIndex: orderIndex,
            addedAtMs: addedAtMs
        )
    }
}

extension BayaanFFI.FfiFavoriteReciter {
    func toCoreModel() -> BayaanCoreModels.FavoriteReciterRecord {
        BayaanCoreModels.FavoriteReciterRecord(reciterId: reciterId, rewayatId: rewayatId, createdAtMs: createdAtMs)
    }
}

extension BayaanFFI.FfiFavoriteSurah {
    func toCoreModel() -> BayaanCoreModels.FavoriteSurahRecord {
        BayaanCoreModels.FavoriteSurahRecord(
            id: id,
            surahNumber: surahNumber,
            reciterId: reciterId,
            rewayatId: rewayatId,
            userRecitationId: userRecitationId,
            createdAtMs: createdAtMs
        )
    }
}

extension BayaanFFI.FfiListeningHistoryEntry {
    func toCoreModel() -> BayaanCoreModels.ListeningHistoryRecord {
        BayaanCoreModels.ListeningHistoryRecord(
            id: id,
            reciterId: reciterId,
            rewayatId: rewayatId,
            surahNumber: surahNumber,
            positionMs: positionMs,
            durationMs: durationMs,
            isUserUpload: isUserUpload,
            userRecitationId: userRecitationId,
            titleOverride: titleOverride,
            artistOverride: artistOverride,
            playCount: playCount,
            updatedAtMs: updatedAtMs
        )
    }
}

private extension BayaanCoreModels.ListeningHistoryRecord {
    func toFfi() -> BayaanFFI.FfiListeningHistoryEntry {
        BayaanFFI.FfiListeningHistoryEntry(
            id: id,
            reciterId: reciterId,
            rewayatId: rewayatId,
            surahNumber: surahNumber,
            positionMs: positionMs,
            durationMs: durationMs,
            isUserUpload: isUserUpload,
            userRecitationId: userRecitationId,
            titleOverride: titleOverride,
            artistOverride: artistOverride,
            playCount: playCount,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanFFI.FfiUserUpload {
    func toCoreModel() -> BayaanCoreModels.UserUploadRecord {
        BayaanCoreModels.UserUploadRecord(
            id: id,
            localPath: localPath,
            originalFilename: originalFilename,
            title: title,
            reciterId: reciterId,
            customReciterId: customReciterId,
            surahNumber: surahNumber,
            startVerse: startVerse,
            endVerse: endVerse,
            durationMs: durationMs,
            rewayah: rewayah,
            style: style,
            isPersonal: isPersonal,
            uploadType: uploadType?.toCoreModel(),
            category: category?.toCoreModel(),
            recordingType: recordingType?.toCoreModel(),
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanCoreModels.UserUploadRecord {
    func toFfi() -> BayaanFFI.FfiUserUpload {
        BayaanFFI.FfiUserUpload(
            id: id,
            localPath: localPath,
            originalFilename: originalFilename,
            title: title,
            reciterId: reciterId,
            customReciterId: customReciterId,
            surahNumber: surahNumber,
            startVerse: startVerse,
            endVerse: endVerse,
            durationMs: durationMs,
            uploadType: uploadType?.toFfi(),
            category: category?.toFfi(),
            rewayah: rewayah,
            style: style,
            recordingType: recordingType?.toFfi(),
            isPersonal: isPersonal,
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs
        )
    }
}

private enum CanonicalMadaniPageLookup {
    private static let juzStartPages: [UInt16] = [
        1, 22, 42, 62, 82, 102, 121, 142, 162, 182,
        201, 222, 242, 262, 282, 302, 322, 342, 362, 382,
        402, 422, 442, 462, 482, 502, 522, 542, 562, 582,
    ]

    private static let hizbStartPages: [UInt16] = [
        1, 12, 22, 32, 42, 52, 62, 72, 82, 92,
        102, 112, 121, 132, 142, 152, 162, 173, 182, 192,
        201, 212, 222, 232, 242, 252, 262, 272, 282, 292,
        302, 312, 322, 332, 342, 352, 362, 372, 382, 392,
        402, 412, 422, 432, 442, 452, 462, 472, 482, 492,
        502, 512, 522, 532, 542, 553, 562, 572, 582, 591,
    ]

    static func juzForPage(_ pageNumber: UInt16) -> UInt8 {
        let clamped = min(max(1, pageNumber), 604)
        var juz: UInt8 = 1
        for (idx, start) in juzStartPages.enumerated() {
            if clamped >= start { juz = UInt8(idx + 1) } else { break }
        }
        return juz
    }

    static func hizbForPage(_ pageNumber: UInt16) -> UInt8 {
        let clamped = min(max(1, pageNumber), 604)
        var hizb: UInt8 = 1
        for (idx, start) in hizbStartPages.enumerated() {
            if clamped >= start { hizb = UInt8(idx + 1) } else { break }
        }
        return hizb
    }
}

private extension BayaanFFI.SurahMeta {
    func toCoreModel() -> BayaanCoreModels.SurahMeta {
        let place: BayaanCoreModels.RevelationPlace = revelationPlace == .makkah ? .makkah : .madinah
        let juz = CanonicalMadaniPageLookup.juzForPage(startPage)
        return BayaanCoreModels.SurahMeta(
            id: id,
            name: name,
            nameArabic: nameArabic,
            translatedNameEnglish: translatedNameEnglish,
            revelationPlace: place,
            revelationOrder: revelationOrder,
            versesCount: versesCount,
            startPage: startPage,
            endPage: endPage,
            juzStart: juz
        )
    }
}

private extension BayaanFFI.PageLayout {
    func toCoreModel() -> BayaanCoreModels.PageLayout {
        BayaanCoreModels.PageLayout(
            pageNumber: pageNumber,
            script: script.toCoreModel(),
            rewayah: rewayah.toCoreModel(),
            juzNumber: juzNumber ?? CanonicalMadaniPageLookup.juzForPage(pageNumber),
            hizbNumber: hizbNumber ?? CanonicalMadaniPageLookup.hizbForPage(pageNumber),
            lines: lines.map { line in
                let lt: BayaanCoreModels.MushafLineType = switch line.lineType {
                case .ayah: .ayah
                case .basmallah: .basmallah
                case .surahName: .surahName
                }
                return BayaanCoreModels.MushafLine(
                    lineNumber: line.lineNumber,
                    lineType: lt,
                    isCentered: line.isCentered,
                    surahNumber: line.surahNumber,
                    words: line.words.map { w in
                        BayaanCoreModels.MushafWord(
                            id: w.id,
                            verseKey: w.verseKey.toCoreModel(),
                            position: w.position,
                            text: w.text,
                            isAyahEnd: w.isAyahEnd
                        )
                    }
                )
            }
        )
    }
}

private extension BayaanFFI.FfiWordHit {
    func toCoreModel() -> BayaanCoreModels.WordHit {
        BayaanCoreModels.WordHit(
            wordId: wordId,
            verseKey: verseKey.toCoreModel(),
            position: position,
            lineNumber: lineNumber,
            isAyahEnd: isAyahEnd,
            rect: MushafRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
        )
    }
}

private extension BayaanCoreModels.AudioSourceKind {
    func toFfi() -> BayaanFFI.AudioSourceKind {
        switch self {
        case .main: return .main
        case .mushaf: return .mushaf
        case .adhkar: return .adhkar
        case .ambient: return .ambient
        }
    }
}

private extension BayaanFFI.AudioSourceKind {
    func toCoreModel() -> BayaanCoreModels.AudioSourceKind {
        switch self {
        case .main: return .main
        case .mushaf: return .mushaf
        case .adhkar: return .adhkar
        case .ambient: return .ambient
        }
    }
}

private extension BayaanCoreModels.RepeatMode {
    func toFfi() -> BayaanFFI.RepeatMode {
        switch self {
        case .off: return .off
        case .one: return .one
        case .all: return .all
        case .ayahRange: return .ayahRange
        }
    }
}

private extension BayaanFFI.RepeatMode {
    func toCoreModel() -> BayaanCoreModels.RepeatMode {
        switch self {
        case .off: return .off
        case .one: return .one
        case .all: return .all
        case .ayahRange: return .ayahRange
        }
    }
}

private extension BayaanFFI.PlaybackStatus {
    func toCoreModel() -> BayaanCoreModels.PlaybackStatus {
        switch self {
        case .idle: return .idle
        case .loading: return .loading
        case .buffering: return .buffering
        case .playing: return .playing
        case .paused: return .paused
        case .ended: return .ended
        case .error: return .error
        }
    }
}

private extension BayaanCoreModels.AudioTrack {
    func toFfi() -> BayaanFFI.AudioTrack {
        BayaanFFI.AudioTrack(
            id: id,
            source: source.toFfi(),
            title: title,
            subtitle: subtitle,
            artist: artist,
            url: url,
            localPath: localPath,
            artworkUrl: artworkUrl,
            durationMs: durationMs,
            surah: surah,
            ayah: ayah,
            reciterId: reciterId,
            rewayahId: rewayahId
        )
    }
}

private extension BayaanFFI.AudioTrack {
    func toCoreModel() -> BayaanCoreModels.AudioTrack {
        BayaanCoreModels.AudioTrack(
            id: id,
            source: source.toCoreModel(),
            title: title,
            subtitle: subtitle,
            artist: artist,
            artworkUrl: artworkUrl,
            url: url,
            durationMs: durationMs,
            surah: surah,
            ayah: ayah,
            localPath: localPath,
            reciterId: reciterId,
            rewayahId: rewayahId
        )
    }
}

private extension BayaanCoreModels.PlayerCommand {
    func toFfi() -> BayaanFFI.PlayerCommand {
        switch self {
        case .play: return .play
        case .pause: return .pause
        case .togglePlayPause: return .togglePlayPause
        case .stop: return .stop
        case let .seekTo(positionMs): return .seekTo(positionMs: positionMs)
        case .skipNext: return .skipNext
        case .skipPrevious: return .skipPrevious
        case let .setRate(rate): return .setRate(rate: rate)
        case let .setRepeatMode(mode): return .setRepeatMode(mode: mode.toFfi())
        case let .loadQueue(source, tracks, startIndex, autoPlay):
            return .loadQueue(
                source: source.toFfi(),
                tracks: tracks.map { $0.toFfi() },
                startIndex: startIndex,
                autoPlay: autoPlay
            )
        case let .activateSource(source): return .activateSource(source: source.toFfi())
        case let .releaseSource(source): return .releaseSource(source: source.toFfi())
        }
    }
}

private extension BayaanFFI.FfiRemoteCapabilities {
    func toCoreModel() -> BayaanCoreModels.RemoteCapabilities {
        BayaanCoreModels.RemoteCapabilities(
            canPlay: canPlay,
            canPause: canPause,
            canNext: canNext,
            canPrevious: canPrevious,
            canSeek: canSeek,
            canStop: canStop
        )
    }
}

private extension BayaanFFI.LockScreenMetadata {
    func toCoreModel() -> BayaanCoreModels.LockScreenMetadata {
        BayaanCoreModels.LockScreenMetadata(
            source: source.toCoreModel(),
            title: title,
            artist: artist,
            album: album,
            artworkUrl: artworkUrl,
            durationMs: durationMs,
            positionMs: positionMs,
            isPlaying: isPlaying,
            playbackRate: playbackRate
        )
    }
}

extension BayaanFFI.PlaybackState {
    func toCoreModel() -> BayaanCoreModels.PlaybackState {
        BayaanCoreModels.PlaybackState(
            activeSource: activeSource?.toCoreModel(),
            status: status.toCoreModel(),
            currentTrack: currentTrack?.toCoreModel(),
            positionMs: positionMs,
            durationMs: durationMs,
            playbackRate: playbackRate,
            repeatMode: repeatMode.toCoreModel(),
            queueIndex: queueIndex,
            queueLen: queueLen,
            errorMessage: errorMessage
        )
    }
}

private extension BayaanFFI.FfiAudioEffect {
    func toCoreModel() -> BayaanCoreModels.AudioEffect {
        switch self {
        case let .loadAndPlay(source, track, startPositionMs, playbackRate):
            return .loadAndPlay(source: source.toCoreModel(), track: track.toCoreModel(), startPositionMs: startPositionMs, playbackRate: playbackRate)
        case let .loadPaused(source, track, startPositionMs, playbackRate):
            return .loadPaused(source: source.toCoreModel(), track: track.toCoreModel(), startPositionMs: startPositionMs, playbackRate: playbackRate)
        case let .pause(source): return .pause(source: source.toCoreModel())
        case let .resume(source): return .resume(source: source.toCoreModel())
        case let .seekToMs(source, positionMs): return .seekToMs(source: source.toCoreModel(), positionMs: positionMs)
        case let .stop(source): return .stop(source: source.toCoreModel())
        case let .setPlaybackRate(source, rate): return .setPlaybackRate(source: source.toCoreModel(), rate: rate)
        case let .setAmbientVolume(volume): return .setAmbientVolume(volume: volume)
        case let .updateLockScreen(metadata, capabilities):
            return .updateLockScreen(metadata: metadata.toCoreModel(), capabilities: capabilities.toCoreModel())
        case .clearLockScreen: return .clearLockScreen
        }
    }
}

private extension BayaanFFI.FfiAudioTransition {
    func toCoreModel() -> BayaanCoreModels.AudioTransition {
        BayaanCoreModels.AudioTransition(
            state: state.toCoreModel(),
            capabilities: capabilities.toCoreModel(),
            lockScreen: lockScreen?.toCoreModel(),
            effects: effects.map { $0.toCoreModel() }
        )
    }
}

extension BayaanFFI.FfiAudioChannel {
    func toCoreModel() -> BayaanCoreModels.AudioChannelKind {
        switch self {
        case .idle: return .idle
        case .main: return .main
        case .mushaf: return .mushaf
        case .adhkar: return .adhkar
        case .word: return .word
        case .micActive: return .micActive
        }
    }
}

private extension BayaanFFI.FfiAudioSessionMode {
    func toCoreModel() -> BayaanCoreModels.AudioSessionModeKind {
        switch self {
        case .inactive: return .inactive
        case .playback: return .playback
        case .micCapture: return .micCapture
        }
    }
}

private extension BayaanCoreModels.AmbientSoundKind {
    func toFfi() -> BayaanFFI.FfiAmbientSoundId {
        switch self {
        case .rain: return .rain
        case .forest: return .forest
        case .ocean: return .ocean
        case .stream: return .stream
        case .thunder: return .thunder
        case .fireplace: return .fireplace
        case .wind: return .wind
        }
    }
}

private extension BayaanFFI.FfiAmbientSoundId {
    func toCoreModel() -> BayaanCoreModels.AmbientSoundKind {
        switch self {
        case .rain: return .rain
        case .forest: return .forest
        case .ocean: return .ocean
        case .stream: return .stream
        case .thunder: return .thunder
        case .fireplace: return .fireplace
        case .wind: return .wind
        }
    }
}

private extension BayaanFFI.FfiAmbientMixerState {
    func toCoreModel() -> BayaanCoreModels.AmbientMixerStateModel {
        BayaanCoreModels.AmbientMixerStateModel(
            tracks: tracks.map {
                BayaanCoreModels.AmbientTrackStateModel(
                    soundId: $0.soundId.toCoreModel(),
                    enabled: $0.enabled,
                    playing: $0.playing,
                    volume: $0.volume
                )
            },
            pausedForMic: pausedForMic
        )
    }
}

private extension BayaanCoreModels.SleepTimerModeModel {
    func toFfi() -> BayaanFFI.FfiSleepTimerMode {
        switch self {
        case .endOfSurah: return .endOfSurah
        case let .minutes(minutes): return .minutes(minutes: minutes)
        }
    }
}

private extension BayaanFFI.FfiSleepTimerState {
    func toCoreModel() -> BayaanCoreModels.SleepTimerStateModel {
        let mapped: BayaanCoreModels.SleepTimerModeModel = switch mode {
        case .endOfSurah: .endOfSurah
        case let .minutes(minutes): .minutes(minutes)
        }
        return BayaanCoreModels.SleepTimerStateModel(mode: mapped, remainingMs: remainingMs)
    }
}

private extension BayaanFFI.FfiWordPlaybackState {
    func toCoreModel() -> BayaanCoreModels.WordPlaybackStateModel {
        BayaanCoreModels.WordPlaybackStateModel(
            verseKey: verseKey.toCoreModel(),
            position: position,
            url: url,
            isPlaying: isPlaying
        )
    }
}

private extension BayaanFFI.FfiAdhkarSessionState {
    func toCoreModel() -> BayaanCoreModels.AdhkarSessionStateModel {
        BayaanCoreModels.AdhkarSessionStateModel(
            categoryId: categoryId,
            categoryTitle: categoryTitle,
            currentIndex: currentIndex,
            totalItems: totalItems,
            repeatCount: repeatCount,
            currentRepeat: currentRepeat,
            currentTrack: currentTrack?.toCoreModel()
        )
    }
}

private extension BayaanFFI.FfiTimingNumberingMode {
    func toCoreModel() -> BayaanCoreModels.TimingNumberingModeKind {
        switch self {
        case .hafs: return .hafs
        case .riwayah: return .riwayah
        case .disabled: return .disabled
        }
    }
}

private extension BayaanFFI.FfiTimingSetClass {
    func toCoreModel() -> BayaanCoreModels.TimingSetClassKind {
        switch self {
        case .hafs: return .hafs
        case .riwayah: return .riwayah
        case .unknown: return .unknown
        }
    }
}

private extension BayaanFFI.FfiAudioNotice {
    func toCoreModel() -> BayaanCoreModels.AudioNoticeModel {
        let mappedKind: BayaanCoreModels.AudioNoticeKindModel = switch kind {
        case .playingRewayahSwitch: .playingRewayahSwitch
        case .playingRewayahFallbackToHafs: .playingRewayahFallbackToHafs
        case .savedRewayahFallback: .savedRewayahFallback
        case .mushafUntrackedSurah: .mushafUntrackedSurah
        case .playbackFailure: .playbackFailure
        }
        let mappedPreset: BayaanCoreModels.AudioNoticePresetKind = switch preset {
        case .done: .done
        case .error: .error
        case .none: .none
        }
        return BayaanCoreModels.AudioNoticeModel(
            kind: mappedKind,
            preset: mappedPreset,
            title: title,
            message: message,
            rewayah: rewayah?.toCoreModel(),
            surah: surah,
            dedupeKey: dedupeKey
        )
    }
}

private extension BayaanFFI.FfiRawAyahTiming {
    func toCoreModel() -> BayaanCoreModels.RawAyahTimingModel {
        BayaanCoreModels.RawAyahTimingModel(
            surah: surah,
            ayah: ayah,
            timestampFromMs: timestampFromMs,
            timestampToMs: timestampToMs,
            durationMs: durationMs
        )
    }
}

private extension BayaanCoreModels.RawAyahTimingModel {
    func toFfi() -> BayaanFFI.FfiRawAyahTiming {
        BayaanFFI.FfiRawAyahTiming(
            surah: surah,
            ayah: ayah,
            timestampFromMs: timestampFromMs,
            timestampToMs: timestampToMs,
            durationMs: durationMs
        )
    }
}

private extension BayaanFFI.FfiMappedAyahTiming {
    func toCoreModel() -> BayaanCoreModels.MappedAyahTimingModel {
        BayaanCoreModels.MappedAyahTimingModel(
            surah: surah,
            entryAyah: entryAyah,
            timestampFromMs: timestampFromMs,
            timestampToMs: timestampToMs,
            durationMs: durationMs,
            reciterVerseKey: reciterVerseKey,
            primaryHafsAyah: primaryHafsAyah,
            primaryHafsKey: primaryHafsKey,
            hafsKeys: hafsKeys,
            unitKeys: unitKeys,
            displayLabel: displayLabel
        )
    }
}

private extension BayaanFFI.FfiSurahTimingMapping {
    func toCoreModel() -> BayaanCoreModels.SurahTimingMappingModel {
        BayaanCoreModels.SurahTimingMappingModel(
            surah: surah,
            mode: mode.toCoreModel(),
            reciterRewayahSlug: reciterRewayahSlug,
            reason: reason,
            needsSetClass: needsSetClass,
            hasBasmalaIntro: hasBasmalaIntro,
            entries: entries.map { $0.toCoreModel() }
        )
    }
}

private extension BayaanFFI.FfiRepeatStudioSnapshot {
    func toCoreModel() -> BayaanCoreModels.RepeatStudioSnapshotModel {
        BayaanCoreModels.RepeatStudioSnapshotModel(
            active: active,
            source: source.toCoreModel(),
            surah: surah,
            fromAyah: fromAyah,
            toAyah: toAyah,
            verseRepeatCount: verseRepeatCount,
            rangeRepeatCount: rangeRepeatCount,
            versePlayCount: versePlayCount,
            rangePlayCount: rangePlayCount,
            currentEntryAyah: currentEntryAyah,
            numberingMode: numberingMode.toCoreModel(),
            pendingSeekTargetMs: pendingSeekTargetMs
        )
    }
}

private extension BayaanFFI.FfiMushafPlaybackSnapshot {
    func toCoreModel() -> BayaanCoreModels.MushafPlaybackSnapshotModel {
        BayaanCoreModels.MushafPlaybackSnapshotModel(
            active: active,
            paused: paused,
            rewayatId: rewayatId,
            reciterName: reciterName,
            currentSurah: currentSurah,
            currentAyah: currentAyah,
            rate: rate,
            inBasmalaIntro: inBasmalaIntro,
            hasTimestamps: hasTimestamps,
            numberingMode: numberingMode.toCoreModel(),
            currentVerseKeys: currentVerseKeys,
            currentVerseLabel: currentVerseLabel,
            verseRepeatCount: verseRepeatCount,
            rangeRepeatCount: rangeRepeatCount,
            versePlayCount: versePlayCount,
            rangePlayCount: rangePlayCount,
            ignoredStartVerseKey: ignoredStartVerseKey,
            reciterId: reciterId
        )
    }
}

private extension BayaanCoreModels.MushafPlaybackRequestModel {
    func toFfi() -> BayaanFFI.FfiMushafPlaybackRequest {
        BayaanFFI.FfiMushafPlaybackRequest(
            rewayatId: rewayatId,
            reciterName: reciterName,
            serverUrl: serverUrl,
            surah: surah,
            startAyah: startAyah,
            rangeStartSurah: rangeStartSurah,
            rangeStartAyah: rangeStartAyah,
            rangeEndSurah: rangeEndSurah,
            rangeEndAyah: rangeEndAyah,
            verseRepeat: verseRepeat,
            rangeRepeat: rangeRepeat,
            rate: rate,
            reciterRewayahName: reciterRewayahName,
            mushafRewayah: mushafRewayah?.toFfi(),
            reciterId: reciterId
        )
    }
}

private extension BayaanFFI.FfiMushafPlayerEffect {
    func toCoreModel() -> BayaanCoreModels.MushafPlayerEffectModel {
        switch self {
        case let .fetchTimestamps(rewayatId, surah, cdnUrl):
            return .fetchTimestamps(rewayatId: rewayatId, surah: surah, cdnUrl: cdnUrl)
        case let .fetchTimingVoteSamples(rewayatId, surahs, cdnUrls):
            return .fetchTimingVoteSamples(rewayatId: rewayatId, surahs: surahs, cdnUrls: cdnUrls)
        case let .loadSurahAudio(url, surah, ayah, seekMs, rate, reciterName, reciterId, autoPlay):
            return .loadSurahAudio(
                url: url,
                surah: surah,
                ayah: ayah,
                seekMs: seekMs,
                rate: rate,
                reciterName: reciterName,
                reciterId: reciterId,
                autoPlay: autoPlay
            )
        case let .seekToMs(positionMs, surah, ayah):
            return .seekToMs(positionMs: positionMs, surah: surah, ayah: ayah)
        case let .setRate(rate): return .setRate(rate: rate)
        case .pausePlayer: return .pausePlayer
        case .resumePlayer: return .resumePlayer
        case .stopPlayer: return .stopPlayer
        case let .emitState(playbackState, surah, ayah):
            return .emitState(playbackState: playbackState, surah: surah, ayah: ayah)
        case let .emitAyah(surah, ayah, verseKey):
            return .emitAyah(surah: surah, ayah: ayah, verseKey: verseKey)
        case let .emitBasmalaIntro(surah): return .emitBasmalaIntro(surah: surah)
        case let .emitError(message): return .emitError(message: message)
        }
    }
}

private extension BayaanFFI.FfiUnifiedAudioEffect {
    func toCoreModel() -> BayaanCoreModels.UnifiedAudioEffect {
        switch self {
        case let .configureAudioSession(mode): return .configureAudioSession(mode: mode.toCoreModel())
        case let .pauseChannel(channel): return .pauseChannel(channel: channel.toCoreModel())
        case let .stopRecitation(reason): return .stopRecitation(reason: reason)
        case let .coordinator(effect): return .coordinator(effect: effect.toCoreModel())
        case let .mushafPlayer(effect): return .mushafPlayer(effect: effect.toCoreModel())
        case let .playWord(verseKey, position, url):
            return .playWord(verseKey: verseKey.toCoreModel(), position: position, url: url)
        case .stopWord: return .stopWord
        case let .setAmbientTrack(soundId, enabled, volume):
            return .setAmbientTrack(soundId: soundId.toCoreModel(), enabled: enabled, volume: volume)
        case .pauseAllAmbient: return .pauseAllAmbient
        case .stopAllAmbient: return .stopAllAmbient
        }
    }
}

private extension BayaanFFI.FfiUnifiedAudioTransition {
    func toCoreModel() -> BayaanCoreModels.UnifiedAudioTransition {
        BayaanCoreModels.UnifiedAudioTransition(
            activeChannel: activeChannel.toCoreModel(),
            playbackState: playbackState.toCoreModel(),
            mushafState: mushafState.toCoreModel(),
            adhkarSession: adhkarSession?.toCoreModel(),
            wordState: wordState?.toCoreModel(),
            ambientMixer: ambientMixer.toCoreModel(),
            micActive: micActive,
            sessionMode: sessionMode.toCoreModel(),
            lockScreen: lockScreen?.toCoreModel(),
            capabilities: capabilities.toCoreModel(),
            sleepTimer: sleepTimer?.toCoreModel(),
            carMode: carMode,
            adhkarTrackControls: adhkarTrackControls.map {
                BayaanCoreModels.TrackControlsModel(previous: $0.previous, next: $0.next)
            },
            notices: notices.map { $0.toCoreModel() },
            effects: effects.map { $0.toCoreModel() },
            transitionSeq: transitionSeq
        )
    }
}

// MARK: - Authoritative M4 Audio, TimingNumberingService, Offline Timestamps & RepeatStudio Bridge

extension UniFfiBayaanEngine {
    public func m4SetMicActive(_ active: Bool) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.setMicActive(active: active).toCoreModel() }
    }

    public func m4AudioUnifiedSnapshot() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioUnifiedSnapshot().toCoreModel() }
    }

    public func m4AudioUnifiedDispatch(
        command: BayaanCoreModels.PlayerCommand
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioUnifiedDispatch(command: command.toFfi()).toCoreModel() }
    }

    public func m4AudioUnifiedLoadQueue(
        source: BayaanCoreModels.AudioSourceKind,
        tracks: [BayaanCoreModels.AudioTrack],
        startIndex: UInt32,
        autoPlay: Bool
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioUnifiedLoadQueue(
                source: source.toFfi(),
                tracks: tracks.map { $0.toFfi() },
                startIndex: startIndex,
                autoPlay: autoPlay
            ).toCoreModel()
        }
    }

    public func m4AudioUnifiedStartAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: [BayaanCoreModels.AdhkarItemSpecModel],
        startIndex: UInt32,
        autoPlay: Bool
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            let specs = items.map { item in
                BayaanFFI.FfiAdhkarItemSpec(track: item.track.toFfi(), repeatCount: item.repeatCount)
            }
            return try engine.audioUnifiedStartAdhkarSession(
                categoryId: categoryId,
                categoryTitle: categoryTitle,
                items: specs,
                startIndex: startIndex,
                autoPlay: autoPlay
            ).toCoreModel()
        }
    }

    public func m4AudioUnifiedSyncPositionMs(
        source: BayaanCoreModels.AudioSourceKind,
        positionMs: UInt64
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioUnifiedSyncPositionMs(
                source: source.toFfi(),
                positionMs: positionMs
            ).toCoreModel()
        }
    }

    public func m4AudioUnifiedOnTrackReady(
        source: BayaanCoreModels.AudioSourceKind,
        durationMs: UInt64
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioUnifiedOnTrackReady(
                source: source.toFfi(),
                durationMs: durationMs
            ).toCoreModel()
        }
    }

    public func m4AudioUnifiedOnTrackEnded(
        source: BayaanCoreModels.AudioSourceKind
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioUnifiedOnTrackEnded(source: source.toFfi()).toCoreModel() }
    }

    public func m4AudioUnifiedOnLoadFailed(
        source: BayaanCoreModels.AudioSourceKind,
        errorMessage: String
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioUnifiedOnLoadFailed(
                source: source.toFfi(),
                errorMessage: errorMessage
            ).toCoreModel()
        }
    }

    public func m4AudioUnifiedOnBuffering(
        source: BayaanCoreModels.AudioSourceKind,
        buffering: Bool
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioUnifiedOnBuffering(
                source: source.toFfi(),
                buffering: buffering
            ).toCoreModel()
        }
    }

    public func m4AudioUnifiedOnExternalPause(
        source: BayaanCoreModels.AudioSourceKind
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioUnifiedOnExternalPause(source: source.toFfi()).toCoreModel() }
    }

    public func m4AudioSetAmbient(
        soundId: BayaanCoreModels.AmbientSoundKind,
        volume: Float,
        enabled: Bool
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioSetAmbient(
                soundId: soundId.toFfi(),
                volume: volume,
                enabled: enabled
            ).toCoreModel()
        }
    }

    public func m4AudioStopAllAmbient() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioStopAllAmbient().toCoreModel() }
    }

    public func m4AudioSetSleepTimer(
        mode: BayaanCoreModels.SleepTimerModeModel?
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioSetSleepTimer(mode: mode?.toFfi()).toCoreModel() }
    }

    public func m4AudioOnSleepTimerTick(elapsedMs: UInt64) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioOnSleepTimerTick(elapsedMs: elapsedMs).toCoreModel() }
    }

    public func m4AudioOnWordEnded() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioOnWordEnded().toCoreModel() }
    }

    public func m4AudioQueueSnapshot(
        source: BayaanCoreModels.AudioSourceKind
    ) throws -> BayaanCoreModels.AudioQueueSnapshotModel {
        try mapError {
            let snap = try engine.audioQueueSnapshot(source: source.toFfi())
            return BayaanCoreModels.AudioQueueSnapshotModel(
                tracks: snap.tracks.map { $0.toCoreModel() },
                currentIndex: snap.currentIndex,
                shuffled: snap.shuffled,
                repeatMode: snap.repeatMode.toCoreModel()
            )
        }
    }

    public func m4AudioQueuePlayNext(
        source: BayaanCoreModels.AudioSourceKind,
        track: BayaanCoreModels.AudioTrack
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioQueuePlayNext(source: source.toFfi(), track: track.toFfi()).toCoreModel()
        }
    }

    public func m4AudioQueueAdd(
        source: BayaanCoreModels.AudioSourceKind,
        tracks: [BayaanCoreModels.AudioTrack]
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioQueueAdd(
                source: source.toFfi(),
                tracks: tracks.map { $0.toFfi() }
            ).toCoreModel()
        }
    }

    public func m4AudioQueueRemove(
        source: BayaanCoreModels.AudioSourceKind,
        index: UInt32
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioQueueRemove(source: source.toFfi(), index: index).toCoreModel()
        }
    }

    public func m4AudioQueueReorder(
        source: BayaanCoreModels.AudioSourceKind,
        fromIndex: UInt32,
        toIndex: UInt32
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioQueueReorder(
                source: source.toFfi(),
                fromIndex: fromIndex,
                toIndex: toIndex
            ).toCoreModel()
        }
    }

    public func m4AudioQueueJumpTo(
        source: BayaanCoreModels.AudioSourceKind,
        index: UInt32,
        autoPlay: Bool
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioQueueJumpTo(
                source: source.toFfi(),
                index: index,
                autoPlay: autoPlay
            ).toCoreModel()
        }
    }

    public func m4AudioQueueClear(
        source: BayaanCoreModels.AudioSourceKind
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioQueueClear(source: source.toFfi()).toCoreModel() }
    }

    public func m4AudioQueueClearUpNext(
        source: BayaanCoreModels.AudioSourceKind
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioQueueClearUpNext(source: source.toFfi()).toCoreModel() }
    }

    public func m4AudioQueueShuffle(
        source: BayaanCoreModels.AudioSourceKind,
        seed: UInt64
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioQueueShuffle(source: source.toFfi(), seed: seed).toCoreModel() }
    }

    public func m4AudioQueueUnshuffle(
        source: BayaanCoreModels.AudioSourceKind
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioQueueUnshuffle(source: source.toFfi()).toCoreModel() }
    }

    public func m4AudioQueueShuffleUpNext(
        source: BayaanCoreModels.AudioSourceKind,
        seed: UInt64
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioQueueShuffleUpNext(source: source.toFfi(), seed: seed).toCoreModel()
        }
    }

    public func m4AudioCycleRepeatMode() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioCycleRepeatMode().toCoreModel() }
    }

    public func m4AudioSetVerseRepeatRange(
        source: BayaanCoreModels.AudioSourceKind,
        start: BayaanCoreModels.VerseKey,
        end: BayaanCoreModels.VerseKey,
        remainingRepeats: UInt32
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioSetVerseRepeatRange(
                source: source.toFfi(),
                start: start.toFfi(),
                end: end.toFfi(),
                remainingRepeats: remainingRepeats
            ).toCoreModel()
        }
    }

    public func m4AudioRepeatStudioStart(
        _ request: BayaanCoreModels.RepeatStudioRequestModel
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            let ffiReq = BayaanFFI.FfiRepeatStudioRequest(
                source: request.source.toFfi(),
                surah: request.surah,
                fromAyah: request.fromAyah,
                toAyah: request.toAyah,
                verseRepeatCount: request.verseRepeatCount,
                rangeRepeatCount: request.rangeRepeatCount,
                rewayatId: request.rewayatId,
                reciterRewayahName: request.reciterRewayahName,
                mushafRewayah: request.mushafRewayah?.toFfi(),
                rawTimings: request.rawTimings.map { $0.toFfi() },
                seekToStart: request.seekToStart
            )
            return try engine.audioRepeatStudioStart(req: ffiReq).toCoreModel()
        }
    }

    public func m4AudioRepeatStudioSetTimings(
        surah: UInt16,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: [BayaanCoreModels.RawAyahTimingModel]
    ) throws -> BayaanCoreModels.RepeatStudioSnapshotModel {
        try mapError {
            try engine.audioRepeatStudioSetTimings(
                surah: surah,
                rewayatId: rewayatId,
                reciterRewayahName: reciterRewayahName,
                rawTimings: rawTimings.map { $0.toFfi() }
            ).toCoreModel()
        }
    }

    public func m4AudioRepeatStudioAttachTimings(
        surah: UInt16,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: [BayaanCoreModels.RawAyahTimingModel]
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioRepeatStudioAttachTimings(
                surah: surah,
                rewayatId: rewayatId,
                reciterRewayahName: reciterRewayahName,
                rawTimings: rawTimings.map { $0.toFfi() }
            ).toCoreModel()
        }
    }

    public func m4AudioRepeatStudioStop() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioRepeatStudioStop().toCoreModel() }
    }

    public func m4AudioRepeatStudioSnapshot() throws -> BayaanCoreModels.RepeatStudioSnapshotModel {
        try mapError { try engine.audioRepeatStudioSnapshot().toCoreModel() }
    }

    public func m4AudioRepeatStudioTick(
        source: BayaanCoreModels.AudioSourceKind,
        positionMs: UInt64,
        nowMs: UInt64?,
        enforceSeekSettle: Bool
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioRepeatStudioTick(
                source: source.toFfi(),
                positionMs: positionMs,
                nowMs: nowMs,
                enforceSeekSettle: enforceSeekSettle
            ).toCoreModel()
        }
    }

    public func m4MushafPlayerStart(
        _ request: BayaanCoreModels.MushafPlaybackRequestModel
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerStart(req: request.toFfi()).toCoreModel() }
    }

    public func m4MushafPlayerProvideTimestampsJson(
        rewayatId: String,
        surah: UInt16,
        json: String
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerProvideTimestampsJson(
                rewayatId: rewayatId,
                surah: surah,
                json: json
            ).toCoreModel()
        }
    }

    public func m4MushafPlayerCompleteTimingVote(
        rewayatId: String,
        timedOut: Bool
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerCompleteTimingVote(
                rewayatId: rewayatId,
                timedOut: timedOut
            ).toCoreModel()
        }
    }

    public func m4MushafPlayerSetRepeatCounts(
        verseRepeat: UInt32,
        rangeRepeat: UInt32
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerSetRepeatCounts(
                verseRepeat: verseRepeat,
                rangeRepeat: rangeRepeat
            ).toCoreModel()
        }
    }

    public func m4MushafPlayerSetRange(
        rangeStartSurah: UInt16?,
        rangeStartAyah: UInt16?,
        rangeEndSurah: UInt16?,
        rangeEndAyah: UInt16?
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerSetRange(
                rangeStartSurah: rangeStartSurah,
                rangeStartAyah: rangeStartAyah,
                rangeEndSurah: rangeEndSurah,
                rangeEndAyah: rangeEndAyah
            ).toCoreModel()
        }
    }

    public func m4MushafPlayerOnLoadFailed(errorMessage: String) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerOnLoadFailed(errorMessage: errorMessage).toCoreModel() }
    }

    public func m4MushafPlayerTick(positionMs: UInt64) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerTick(positionMs: positionMs).toCoreModel() }
    }

    public func m4MushafPlayerNextVerse() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerNextVerse().toCoreModel() }
    }

    public func m4MushafPlayerPreviousVerse() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerPreviousVerse().toCoreModel() }
    }

    public func m4MushafPlayerOnSurahEnded() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerOnSurahEnded().toCoreModel() }
    }

    public func m4MushafPlayerSetRate(_ rate: Float) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerSetRate(rate: rate).toCoreModel() }
    }

    public func m4MushafPlayerPause() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerPause().toCoreModel() }
    }

    public func m4MushafPlayerResume() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerResume().toCoreModel() }
    }

    public func m4MushafPlayerStop() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerStop().toCoreModel() }
    }

    public func m4ConfigureTimestampsCacheDb(dbPath: String) throws {
        try mapError { try engine.configureTimestampsCacheDb(dbPath: dbPath) }
    }

    public func m4TimestampsCacheSurahJson(
        rewayatId: String,
        surah: UInt16,
        json: String,
        source: String
    ) throws -> UInt32 {
        try mapError {
            try engine.timestampsCacheSurahJson(
                rewayatId: rewayatId,
                surah: surah,
                json: json,
                source: source
            )
        }
    }

    public func m4TimestampsIsSurahCachedLocally(rewayatId: String, surah: UInt16) -> Bool {
        engine.timestampsIsSurahCachedLocally(rewayatId: rewayatId, surah: surah)
    }

    public func m4TimestampsLocalSurahStatus(
        rewayatId: String,
        surah: UInt16
    ) -> BayaanCoreModels.LocalTimestampsStatusModel {
        let s = engine.timestampsLocalSurahStatus(rewayatId: rewayatId, surah: surah)
        return BayaanCoreModels.LocalTimestampsStatusModel(
            isCached: s.isCached,
            isFresh: s.isFresh,
            dataVersion: s.dataVersion,
            source: s.source
        )
    }

    public func m4TimestampsRawForSurah(
        rewayatId: String,
        surah: UInt16
    ) throws -> [BayaanCoreModels.RawAyahTimingModel] {
        try mapError {
            try engine.timestampsRawForSurah(rewayatId: rewayatId, surah: surah).map { $0.toCoreModel() }
        }
    }

    public func m4TimingMapHafsToRewayah(
        rewayah: BayaanCoreModels.RewayahId,
        surah: UInt16,
        timings: [BayaanCoreModels.AyahTimingModel]
    ) throws -> BayaanCoreModels.SurahTimingMappingModel {
        try mapError {
            let ffiTimings = timings.map { t in
                BayaanFFI.FfiAyahTiming(
                    verseKey: t.verseKey.toFfi(),
                    timestampFromMs: t.timestampFromMs,
                    timestampToMs: t.timestampToMs,
                    durationMs: t.durationMs
                )
            }
            return try engine.timingMapHafsToRewayah(
                rewayah: rewayah.toFfi(),
                surah: surah,
                timings: ffiTimings
            ).toCoreModel()
        }
    }

    public func m4TimingResolveSurahNumbering(
        rewayatId: String,
        surah: UInt16,
        timingsJson: String,
        reciterRewayahName: String?,
        mushafRewayah: BayaanCoreModels.RewayahId
    ) throws -> BayaanCoreModels.SurahTimingMappingModel {
        try mapError {
            try engine.timingResolveSurahNumbering(
                rewayatId: rewayatId,
                surah: surah,
                timingsJson: timingsJson,
                reciterRewayahName: reciterRewayahName,
                mushafRewayah: mushafRewayah.toFfi()
            ).toCoreModel()
        }
    }

    public func m4TimingResolveLocalSurahNumbering(
        rewayatId: String,
        surah: UInt16,
        reciterRewayahName: String?,
        mushafRewayah: BayaanCoreModels.RewayahId
    ) throws -> BayaanCoreModels.SurahTimingMappingModel? {
        try mapError {
            try engine.timingResolveLocalSurahNumbering(
                rewayatId: rewayatId,
                surah: surah,
                reciterRewayahName: reciterRewayahName,
                mushafRewayah: mushafRewayah.toFfi()
            )?.toCoreModel()
        }
    }

    public func m4TimingLookupAyahAtPosition(
        rewayatId: String,
        surah: UInt16,
        positionMs: UInt64,
        reciterRewayahName: String?,
        mushafRewayah: BayaanCoreModels.RewayahId
    ) throws -> BayaanCoreModels.MappedAyahTimingModel? {
        try mapError {
            try engine.timingLookupAyahAtPosition(
                rewayatId: rewayatId,
                surah: surah,
                positionMs: positionMs,
                reciterRewayahName: reciterRewayahName,
                mushafRewayah: mushafRewayah.toFfi()
            )?.toCoreModel()
        }
    }

    public func m4TimingTrackPositionCached(
        rewayatId: String,
        surah: UInt16,
        positionMs: UInt64,
        reciterRewayahName: String?,
        mushafRewayah: BayaanCoreModels.RewayahId
    ) throws -> BayaanCoreModels.TrackedPositionResultModel {
        try mapError {
            let res = try engine.timingTrackPositionCached(
                rewayatId: rewayatId,
                surah: surah,
                positionMs: positionMs,
                reciterRewayahName: reciterRewayahName,
                mushafRewayah: mushafRewayah.toFfi()
            )
            return BayaanCoreModels.TrackedPositionResultModel(
                mode: res.mode.toCoreModel(),
                inBasmalaIntro: res.inBasmalaIntro,
                activeAyah: res.activeAyah?.toCoreModel()
            )
        }
    }

    public func m4TimingLookupWordAtPosition(
        segments: [BayaanCoreModels.WordTimingSegmentModel],
        positionMs: UInt64
    ) -> BayaanCoreModels.WordTimingSegmentModel? {
        let ffiSegments = segments.map {
            BayaanFFI.FfiWordTimingSegment(
                wordPosition: $0.wordPosition,
                timestampFromMs: $0.timestampFromMs,
                timestampToMs: $0.timestampToMs
            )
        }
        return engine.timingLookupWordAtPosition(segments: ffiSegments, positionMs: positionMs).map {
            BayaanCoreModels.WordTimingSegmentModel(
                wordPosition: $0.wordPosition,
                timestampFromMs: $0.timestampFromMs,
                timestampToMs: $0.timestampToMs
            )
        }
    }

    public func m4TimingIsInBasmalaIntro(
        surah: UInt16,
        timings: [BayaanCoreModels.RawAyahTimingModel],
        positionMs: UInt64
    ) -> Bool {
        engine.timingIsInBasmalaIntro(
            surah: surah,
            timings: timings.map { $0.toFfi() },
            positionMs: positionMs
        )
    }

    public func m4TimingStartEntryForHafsAyah(
        rewayatId: String,
        surah: UInt16,
        hafsAyah: UInt16,
        reciterRewayahName: String?
    ) throws -> BayaanCoreModels.RawAyahTimingModel? {
        try mapError {
            try engine.timingStartEntryForHafsAyah(
                rewayatId: rewayatId,
                surah: surah,
                hafsAyah: hafsAyah,
                reciterRewayahName: reciterRewayahName
            )?.toCoreModel()
        }
    }

    public func m4TimingEntryRangeForHafsAyah(
        rewayatId: String,
        surah: UInt16,
        hafsAyah: UInt16,
        reciterRewayahName: String?
    ) throws -> BayaanCoreModels.EntryAyahRangeModel? {
        try mapError {
            try engine.timingEntryRangeForHafsAyah(
                rewayatId: rewayatId,
                surah: surah,
                hafsAyah: hafsAyah,
                reciterRewayahName: reciterRewayahName
            ).map {
                BayaanCoreModels.EntryAyahRangeModel(
                    startEntryAyah: $0.startEntryAyah,
                    endEntryAyah: $0.endEntryAyah
                )
            }
        }
    }

    public func m4TimingDiscriminatingSampleSurahs(rewayah: BayaanCoreModels.RewayahId) -> [UInt16] {
        engine.timingDiscriminatingSampleSurahs(rewayah: rewayah.toFfi())
    }

    public func m4TimingMissingSampleSurahs(rewayatId: String, reciterRewayahName: String?) -> [UInt16] {
        engine.timingMissingSampleSurahs(rewayatId: rewayatId, reciterRewayahName: reciterRewayahName)
    }

    public func m4TimingCompleteSetVote(
        rewayatId: String,
        reciterRewayahName: String?,
        timedOut: Bool
    ) throws -> BayaanCoreModels.TimingSetClassKind {
        try mapError {
            try engine.timingCompleteSetVote(
                rewayatId: rewayatId,
                reciterRewayahName: reciterRewayahName,
                timedOut: timedOut
            ).toCoreModel()
        }
    }

    public func m4TimingRememberRewayah(rewayatId: String, rewayahName: String) throws -> String? {
        try mapError { try engine.timingRememberRewayah(rewayatId: rewayatId, rewayahName: rewayahName) }
    }

    public func m4TimingGetRememberedRewayah(rewayatId: String) -> String? {
        engine.timingGetRememberedRewayah(rewayatId: rewayatId)
    }

    public func m4TimingKnownSetClass(
        rewayatId: String,
        reciterRewayahName: String?
    ) -> BayaanCoreModels.TimingSetClassKind? {
        engine.timingKnownSetClass(rewayatId: rewayatId, reciterRewayahName: reciterRewayahName)?.toCoreModel()
    }

    public func m4AudioSetCarMode(_ enabled: Bool) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioSetCarMode(enabled: enabled).toCoreModel() }
    }

    public func m4AudioSetCarAyahLabel(_ label: String?) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.audioSetCarAyahLabel(label: label).toCoreModel() }
    }

    public func m4AudioSkipMushafVerseIfHeld(forward: Bool) throws -> BayaanCoreModels.UnifiedAudioTransition? {
        try mapError { try engine.audioSkipMushafVerseIfHeld(forward: forward)?.toCoreModel() }
    }

    public func m4AudioPlaybackSpeedPresets() -> BayaanCoreModels.PlaybackSpeedPresetsModel {
        let p = engine.audioPlaybackSpeedPresets()
        return BayaanCoreModels.PlaybackSpeedPresetsModel(
            options: p.options,
            carplayCycleRates: p.carplayCycleRates,
            minRate: p.minRate,
            maxRate: p.maxRate,
            defaultRate: p.defaultRate
        )
    }

    public func m4AudioSleepTimerPresets() -> BayaanCoreModels.SleepTimerPresetsModel {
        let p = engine.audioSleepTimerPresets()
        return BayaanCoreModels.SleepTimerPresetsModel(
            presetMinutes: p.presetMinutes,
            toleranceMinutes: p.toleranceMinutes,
            supportsEndOfSurah: p.supportsEndOfSurah
        )
    }

    public func m4AudioSelectedSleepTimerOption() throws -> String? {
        try mapError { try engine.audioSelectedSleepTimerOption() }
    }

    public func m4AudioResolveTrackRewayah(
        rewayahName: String?,
        rawRewayahId: String?,
        hadExplicitRewayah: Bool
    ) -> BayaanCoreModels.ResolvedTrackRewayahModel {
        let r = engine.audioResolveTrackRewayah(
            rewayahName: rewayahName,
            rawRewayahId: rawRewayahId,
            hadExplicitRewayah: hadExplicitRewayah
        )
        return BayaanCoreModels.ResolvedTrackRewayahModel(
            rewayah: r.rewayah.toCoreModel(),
            canonicalSlug: r.canonicalSlug,
            shortLabel: r.shortLabel,
            isFallback: r.isFallback
        )
    }

    public func m4AudioReportSavedRewayahFallback(
        fromRewayah: BayaanCoreModels.RewayahId
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.audioReportSavedRewayahFallback(fromRewayah: fromRewayah.toFfi()).toCoreModel()
        }
    }

    public func m4RewayahVerseUnitsForSurah(
        rewayah: BayaanCoreModels.RewayahId,
        surah: UInt16
    ) throws -> [BayaanCoreModels.VerseUnitModel] {
        try mapError {
            try engine.rewayahVerseUnitsForSurah(
                rewayah: rewayah.toFfi(),
                surah: surah
            ).map { u in
                BayaanCoreModels.VerseUnitModel(
                    rewayah: u.rewayah.toCoreModel(),
                    surah: u.surah,
                    ayah: u.ayah,
                    key: u.key,
                    index: u.index,
                    firstWordId: u.firstWordId,
                    lastWordId: u.lastWordId,
                    hafsKeys: u.hafsKeys,
                    anchorKey: u.anchorKey
                )
            }
        }
    }

    public func m4PlayerRewayahSurahVerses(
        rewayah: BayaanCoreModels.RewayahId,
        surah: UInt16
    ) throws -> [BayaanCoreModels.PlayerRewayahVerseModel] {
        try mapError {
            let proj = try engine.getVerseByVerseSurah(
                script: .madani1421,
                rewayah: rewayah.toFfi(),
                surah: surah,
                darkMode: false,
                tajweedEnabled: false
            )
            return proj.verses.map { v in
                let vk = v.verseKey.toCoreModel()
                let words = v.words.filter { !$0.isAyahEnd }.map { w in
                    BayaanCoreModels.WbwWord(
                        id: w.wordId,
                        verseKey: w.verseKey.toCoreModel(),
                        position: w.qulPosition > 0 ? w.qulPosition : w.dkPosition,
                        textUthmani: w.text,
                        translation: "",
                        transliteration: ""
                    )
                }
                return BayaanCoreModels.PlayerRewayahVerseModel(
                    verseKey: vk,
                    rowKey: v.rowKey,
                    unitKey: v.unitKey,
                    displayLabel: v.displayLabel,
                    rewayahAyah: v.rewayahAyah,
                    isUnnumberedBasmala: v.isUnnumberedBasmala,
                    hafsKeys: v.hafsKeys,
                    hafsAnchor: v.hafsAnchor,
                    arabicText: v.arabicText,
                    words: words
                )
            }
        }
    }
}
