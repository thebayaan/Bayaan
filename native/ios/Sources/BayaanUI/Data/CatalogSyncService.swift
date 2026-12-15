import BayaanCoreModels
import Foundation

/// Lightweight HTTP response returned by `CatalogSyncHTTPTransport`.
public struct CatalogSyncHTTPResponse: Sendable, Equatable {
    public let statusCode: Int
    public let body: String

    public init(statusCode: Int, body: String) {
        self.statusCode = statusCode
        self.body = body
    }
}

/// Injectable thin HTTP transport closure for `CatalogSyncService` (default uses `URLSession.shared`;
/// tests inject deterministic mocks without network I/O).
public typealias CatalogSyncHTTPTransport = @Sendable (
    _ url: URL,
    _ headers: [String: String],
    _ timeoutSeconds: TimeInterval
) async throws -> CatalogSyncHTTPResponse

/// Native runtime configuration for `F-CT-01` catalog sync (`BayaanApiBaseURL`, `BayaanApiKey`,
/// optional `BAYAAN_KILLSWITCH_URL`, optional `BAYAAN_CATALOG_VERSION_ENDPOINT`).
///
/// Zero `EXPO_PUBLIC_*` lookups; unconfigured killswitch / version-poll endpoints remain strict
/// no-ops matching `origin/develop`.
public struct CatalogSyncConfiguration: Sendable, Equatable {
    public let apiBaseUrl: String?
    public let apiKey: String?
    public let killswitchUrl: String?
    public let catalogVersionEndpoint: String?

    public init(
        apiBaseUrl: String? = nil,
        apiKey: String? = nil,
        killswitchUrl: String? = nil,
        catalogVersionEndpoint: String? = nil
    ) {
        self.apiBaseUrl = apiBaseUrl
        self.apiKey = apiKey
        self.killswitchUrl = killswitchUrl
        self.catalogVersionEndpoint = catalogVersionEndpoint
    }

    public static func fromBundleAndEnvironment(
        bundle: Bundle = .main,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> CatalogSyncConfiguration {
        func lookup(envKey: String, plistKey: String) -> String? {
            if let env = environment[envKey]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !env.isEmpty {
                return env
            }
            if let plist = (bundle.object(forInfoDictionaryKey: plistKey) as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !plist.isEmpty {
                return plist
            }
            return nil
        }

        return CatalogSyncConfiguration(
            apiBaseUrl: lookup(envKey: "BAYAAN_API_URL", plistKey: "BayaanApiBaseURL"),
            apiKey: lookup(envKey: "BAYAAN_API_KEY", plistKey: "BayaanApiKey"),
            killswitchUrl: lookup(envKey: "BAYAAN_KILLSWITCH_URL", plistKey: "BAYAAN_KILLSWITCH_URL"),
            catalogVersionEndpoint: lookup(
                envKey: "BAYAAN_CATALOG_VERSION_ENDPOINT",
                plistKey: "BAYAAN_CATALOG_VERSION_ENDPOINT"
            )
        )
    }
}

/// Summary of one `CatalogSyncService.syncNow` execution.
public struct CatalogSyncOutcome: Sendable, Equatable {
    public let backendEnabled: Bool
    public let fallbackApplied: Bool
    public let catalogVersionUpdatedTo: String?
    public let apiPagesFetched: Int
    public let activeReciterCount: UInt32?

    public init(
        backendEnabled: Bool,
        fallbackApplied: Bool,
        catalogVersionUpdatedTo: String?,
        apiPagesFetched: Int,
        activeReciterCount: UInt32?
    ) {
        self.backendEnabled = backendEnabled
        self.fallbackApplied = fallbackApplied
        self.catalogVersionUpdatedTo = catalogVersionUpdatedTo
        self.apiPagesFetched = apiPagesFetched
        self.activeReciterCount = activeReciterCount
    }
}

/// Thin fail-open Swift `URLSession` runtime hook for `F-CT-01`:
/// - Remote killswitch evaluation (`services/dataService.ts:31-50`) reverting to Rust bundled 224-reciter fallback
/// - Catalog version polling (`services/catalogVersionPoll.ts`) updating `bayaan:lastSeenCatalogVersion`
/// - Optional paginated `/v1/reciters` refresh (`services/dataService.ts:135-171`)
///
/// All JSON parsing, fail-open rules, debounce windows, pagination URL construction, watermark
/// comparison, and `RECITER_MERGES` folding live exclusively in Rust (`bayaan-content::catalog_sync`).
@MainActor
public final class CatalogSyncService {
    private let engine: any BayaanEngineProtocol
    public let configuration: CatalogSyncConfiguration
    private let transport: CatalogSyncHTTPTransport
    private let nowMsProvider: @Sendable () -> Int64

    private var lastVersionPollAtMs: Int64?
    private var lastApiRefreshAtMs: Int64?
    private var isApiDisrupted: Bool = false
    private var inFlightTask: Task<CatalogSyncOutcome, Never>?

    public init(
        engine: any BayaanEngineProtocol,
        configuration: CatalogSyncConfiguration = .fromBundleAndEnvironment(),
        transport: CatalogSyncHTTPTransport? = nil,
        nowMsProvider: (@Sendable () -> Int64)? = nil
    ) {
        self.engine = engine
        self.configuration = configuration
        self.transport = transport ?? Self.defaultURLSessionTransport
        self.nowMsProvider = nowMsProvider ?? { Int64(Date().timeIntervalSince1970 * 1000.0) }
    }

    public static let defaultURLSessionTransport: CatalogSyncHTTPTransport = { url, headers, timeoutSeconds in
        var request = URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: max(0.5, timeoutSeconds)
        )
        request.httpMethod = "GET"
        for (header, value) in headers {
            request.setValue(value, forHTTPHeaderField: header)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        let body = String(data: data, encoding: .utf8) ?? ""
        return CatalogSyncHTTPResponse(statusCode: statusCode, body: body)
    }

    /// Triggers an asynchronous fail-open cold-start catalog sync (no-op when unconfigured).
    public func scheduleLaunchSync() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            _ = await self.syncNow(recheckKillswitch: true)
        }
    }

    /// Triggers an asynchronous fail-open foreground catalog sync obeying Rust debounce intervals.
    public func scheduleForegroundSync() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            _ = await self.syncNow(recheckKillswitch: true)
        }
    }

    /// Runs killswitch check, `catalogVersionPoll`, and optional API refresh in Rust-governed order.
    @discardableResult
    public func syncNow(recheckKillswitch: Bool = true) async -> CatalogSyncOutcome {
        if let existing = inFlightTask {
            return await existing.value
        }

        let task = Task { @MainActor [weak self] () -> CatalogSyncOutcome in
            guard let self else {
                return CatalogSyncOutcome(
                    backendEnabled: true,
                    fallbackApplied: false,
                    catalogVersionUpdatedTo: nil,
                    apiPagesFetched: 0,
                    activeReciterCount: nil
                )
            }
            defer { self.inFlightTask = nil }
            return await self.performSync(recheckKillswitch: recheckKillswitch)
        }
        inFlightTask = task
        return await task.value
    }

    private func performSync(recheckKillswitch: Bool) async -> CatalogSyncOutcome {
        let nowMs = nowMsProvider()
        let apiPlan = engine.catalogPlanApiSync(
            apiBaseUrl: configuration.apiBaseUrl,
            apiKey: configuration.apiKey,
            killswitchUrl: configuration.killswitchUrl,
            lastRefreshAtMs: lastApiRefreshAtMs,
            isDisrupted: isApiDisrupted,
            nowMs: nowMs
        )

        // 1. Optional Remote Killswitch (`services/dataService.ts:31-50`).
        //    When unconfigured (`nil`), skips with zero network calls.
        let engineRef = self.engine
        if recheckKillswitch,
           let ksUrlString = apiPlan.killswitchUrl,
           let ksUrl = URL(string: ksUrlString) {
            let timeout = TimeInterval(apiPlan.killswitchTimeoutMs) / 1000.0
            if let response = try? await transport(ksUrl, [:], timeout) {
                let status = UInt16(clamping: max(0, response.statusCode))
                let body = response.body
                let ksResult = await Task.detached(priority: .utility) {
                    try? engineRef.catalogEvaluateKillswitchResponse(
                        httpStatus: status,
                        body: body
                    )
                }.value
                if let ksResult, !ksResult.useBackendApi {
                    return CatalogSyncOutcome(
                        backendEnabled: false,
                        fallbackApplied: ksResult.fallbackApplied,
                        catalogVersionUpdatedTo: nil,
                        apiPagesFetched: 0,
                        activeReciterCount: ksResult.activeReciterCount
                    )
                }
            }
        }

        var updatedVersion: String?
        var apiPagesFetched = 0
        var lastReciterCount: UInt32?

        // 2. Optional Catalog Version Poll (`services/catalogVersionPoll.ts`).
        //    When unconfigured (`nil`), Rust returns `shouldPoll = false` (strict no-op).
        let pollPlan = engine.catalogPlanVersionPoll(
            endpointUrl: configuration.catalogVersionEndpoint,
            lastPolledAtMs: lastVersionPollAtMs,
            nowMs: nowMs
        )
        if pollPlan.shouldPoll,
           let endpointString = pollPlan.endpointUrl,
           let endpointUrl = URL(string: endpointString) {
            lastVersionPollAtMs = nowMs
            let timeout = TimeInterval(pollPlan.timeoutMs) / 1000.0
            if let response = try? await transport(endpointUrl, [:], timeout) {
                let status = UInt16(clamping: max(0, response.statusCode))
                let body = response.body
                let decision = await Task.detached(priority: .utility) {
                    try? engineRef.catalogEvaluateVersionPollResponse(
                        httpStatus: status,
                        body: body
                    )
                }.value
                if let decision, decision.shouldRefetch, let remoteVersion = decision.remoteVersion {
                    var refetchSucceeded = true
                    if let versionedUrlString = decision.versionedUrl,
                       let versionedUrl = URL(string: versionedUrlString) {
                        let fetchTimeout = TimeInterval(apiPlan.refreshTimeoutMs) / 1000.0
                        if let catalogResponse = try? await transport(versionedUrl, [:], fetchTimeout),
                           (200..<300).contains(catalogResponse.statusCode),
                           let loaded = await Self.loadRecitersJsonOffMain(
                               engine: engineRef,
                               body: catalogResponse.body
                           ) {
                            lastReciterCount = loaded
                            apiPagesFetched += 1
                        } else {
                            refetchSucceeded = false
                        }
                    } else if apiPlan.canFetchFromApi {
                        let (pages, count, ok) = await fetchPaginatedApiCatalog(
                            apiPlan: apiPlan,
                            timeoutMs: apiPlan.refreshTimeoutMs
                        )
                        apiPagesFetched += pages
                        if let count {
                            lastReciterCount = count
                        }
                        refetchSucceeded = ok
                        if ok {
                            lastApiRefreshAtMs = nowMs
                            isApiDisrupted = false
                        } else {
                            isApiDisrupted = true
                        }
                    }

                    if refetchSucceeded,
                       let committed = try? engine.catalogCheckVersion(remoteVersion: remoteVersion),
                       committed {
                        updatedVersion = remoteVersion
                    }
                }
            }
        }

        // 3. Optional Paginated Backend API Refresh (`services/dataService.ts:135-171`).
        //    Only runs when BOTH `BayaanApiBaseURL` and `BayaanApiKey` are configured.
        if apiPagesFetched == 0,
           apiPlan.canFetchFromApi,
           apiPlan.shouldRefreshNow {
            let timeoutMs = lastApiRefreshAtMs == nil ? apiPlan.firstLoadTimeoutMs : apiPlan.refreshTimeoutMs
            lastApiRefreshAtMs = nowMs
            let (pages, count, ok) = await fetchPaginatedApiCatalog(
                apiPlan: apiPlan,
                timeoutMs: timeoutMs
            )
            apiPagesFetched += pages
            if let count {
                lastReciterCount = count
            }
            isApiDisrupted = !ok
        }

        return CatalogSyncOutcome(
            backendEnabled: true,
            fallbackApplied: false,
            catalogVersionUpdatedTo: updatedVersion,
            apiPagesFetched: apiPagesFetched,
            activeReciterCount: lastReciterCount
        )
    }

    private func fetchPaginatedApiCatalog(
        apiPlan: CatalogApiSyncPlanModel,
        timeoutMs: UInt64
    ) async -> (pagesFetched: Int, activeReciterCount: UInt32?, succeeded: Bool) {
        guard let apiBaseUrl = configuration.apiBaseUrl else {
            return (0, nil, false)
        }
        var headers: [String: String] = ["Content-Type": "application/json"]
        if let apiKey = configuration.apiKey?.trimmingCharacters(in: .whitespacesAndNewlines),
           !apiKey.isEmpty {
            headers["Authorization"] = "Bearer \(apiKey)"
        }

        let timeout = TimeInterval(timeoutMs) / 1000.0
        var page: UInt32 = 1
        var fetched = 0
        var latestCount: UInt32?

        let engineRef = self.engine
        while page <= 50 {
            guard let pageUrlString = engine.catalogBuildRecitersApiPageUrl(
                apiBaseUrl: apiBaseUrl,
                page: page,
                limit: apiPlan.pageSize
            ), let pageUrl = URL(string: pageUrlString) else {
                return (fetched, latestCount, fetched > 0)
            }
            guard let response = try? await transport(pageUrl, headers, timeout),
                  (200..<300).contains(response.statusCode) else {
                return (fetched, latestCount, false)
            }
            let currentPage = page
            let pageBody = response.body
            let (loadedCount, nextPage) = await Task.detached(priority: .utility) { () -> (UInt32?, UInt32?) in
                guard let count = try? engineRef.loadRecitersJson(pageBody) else {
                    return (nil, nil)
                }
                let next = engineRef.catalogParseRecitersApiNextPage(
                    pageJson: pageBody,
                    currentPage: currentPage
                )
                return (count, next)
            }.value
            guard let count = loadedCount else {
                return (fetched, latestCount, false)
            }
            fetched += 1
            latestCount = count
            guard let nextPage else {
                break
            }
            page = nextPage
        }

        return (fetched, latestCount, fetched > 0)
    }

    private nonisolated static func loadRecitersJsonOffMain(
        engine: any BayaanEngineProtocol,
        body: String
    ) async -> UInt32? {
        await Task.detached(priority: .utility) {
            try? engine.loadRecitersJson(body)
        }.value
    }
}
