import BayaanCoreModels
import Foundation
import os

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
    /// The catalogue is known to be current: a source answered and its answer was applied. False
    /// when a request failed and when nothing was due.
    public let refreshed: Bool

    public init(
        backendEnabled: Bool,
        fallbackApplied: Bool,
        catalogVersionUpdatedTo: String?,
        apiPagesFetched: Int,
        activeReciterCount: UInt32?,
        refreshed: Bool = false
    ) {
        self.backendEnabled = backendEnabled
        self.fallbackApplied = fallbackApplied
        self.catalogVersionUpdatedTo = catalogVersionUpdatedTo
        self.apiPagesFetched = apiPagesFetched
        self.activeReciterCount = activeReciterCount
        self.refreshed = refreshed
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
    private nonisolated static let logger = Logger(subsystem: "com.bayaan.app", category: "CatalogSync")
    private static let maxApiPages: UInt32 = 50

    /// Called only when the backend becomes unreachable or reachable again, including on the first
    /// sync of a launch. `usingCache` is false until a catalogue was downloaded in this launch.
    public var onApiHealthChange: (@MainActor (_ isDisrupted: Bool, _ usingCache: Bool) -> Void)?

    private let engine: any BayaanEngineProtocol
    public let configuration: CatalogSyncConfiguration
    private let transport: CatalogSyncHTTPTransport
    private let nowMsProvider: @Sendable () -> Int64

    private var lastVersionPollAtMs: Int64?
    private var lastApiRefreshAtMs: Int64?
    private var isApiDisrupted: Bool = false
    private var hasDownloadedCatalog = false
    private var hasWarnedApiNotConfigured = false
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

    /// Downloads the catalogue again when the network comes back (`services/dataService.ts:384`).
    public func scheduleReconnectSync() {
        Task { @MainActor [weak self] in
            await self?.syncAfterReconnect()
        }
    }

    /// A sync already running may have gone out on the connection that was just replaced: if it gets
    /// through, that is the refresh; if not, sync again at once, whatever the refresh intervals say.
    func syncAfterReconnect() async {
        while let running = inFlightTask {
            if await running.value.refreshed { return }
        }
        _ = await runSync(recheckKillswitch: true, ignoreIntervals: true)
    }

    /// Runs killswitch check, `catalogVersionPoll`, and optional API refresh in Rust-governed order.
    @discardableResult
    public func syncNow(recheckKillswitch: Bool = true) async -> CatalogSyncOutcome {
        await runSync(recheckKillswitch: recheckKillswitch, ignoreIntervals: false)
    }

    private func runSync(recheckKillswitch: Bool, ignoreIntervals: Bool) async -> CatalogSyncOutcome {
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
            return await self.performSync(
                recheckKillswitch: recheckKillswitch,
                ignoreIntervals: ignoreIntervals
            )
        }
        inFlightTask = task
        return await task.value
    }

    private func performSync(recheckKillswitch: Bool, ignoreIntervals: Bool) async -> CatalogSyncOutcome {
        let nowMs = nowMsProvider()
        let apiPlan = engine.catalogPlanApiSync(
            apiBaseUrl: configuration.apiBaseUrl,
            apiKey: configuration.apiKey,
            killswitchUrl: configuration.killswitchUrl,
            lastRefreshAtMs: ignoreIntervals ? nil : lastApiRefreshAtMs,
            isDisrupted: isApiDisrupted,
            nowMs: nowMs
        )

        // When unconfigured (`nil`), Rust returns `shouldPoll = false` (strict no-op).
        let pollPlan = engine.catalogPlanVersionPoll(
            endpointUrl: configuration.catalogVersionEndpoint,
            lastPolledAtMs: ignoreIntervals ? nil : lastVersionPollAtMs,
            nowMs: nowMs
        )
        if !apiPlan.canFetchFromApi, !hasWarnedApiNotConfigured {
            hasWarnedApiNotConfigured = true
            Self.logger.warning("BAYAAN_API_URL or BAYAAN_API_KEY is not set; the live catalogue is off")
        }

        // 1. Optional Remote Killswitch (`services/dataService.ts:31-50`).
        //    Asked only when a request to the backend would follow; unconfigured (`nil`) skips it.
        let engineRef = self.engine
        let isApiRefreshDue = apiPlan.canFetchFromApi && apiPlan.shouldRefreshNow
        if recheckKillswitch,
           isApiRefreshDue || pollPlan.shouldPoll,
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
                    lastApiRefreshAtMs = nowMs
                    lastVersionPollAtMs = nowMs
                    return CatalogSyncOutcome(
                        backendEnabled: false,
                        fallbackApplied: ksResult.fallbackApplied,
                        catalogVersionUpdatedTo: nil,
                        apiPagesFetched: 0,
                        activeReciterCount: ksResult.activeReciterCount,
                        refreshed: true
                    )
                }
            }
        }

        var updatedVersion: String?
        var apiPagesFetched = 0
        var lastReciterCount: UInt32?
        var versionPollSucceeded = false
        var apiRefreshSucceeded: Bool?

        // 2. Optional Catalog Version Poll (`services/catalogVersionPoll.ts`).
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
                versionPollSucceeded = decision?.remoteVersion != nil
                if let decision, decision.shouldRefetch, let remoteVersion = decision.remoteVersion {
                    var refetchSucceeded = true
                    if let versionedUrlString = decision.versionedUrl,
                       let versionedUrl = URL(string: versionedUrlString) {
                        let deadline = Self.deadline(afterMs: apiPlan.refreshTimeoutMs)
                        if let catalogBody = await Self.fetchBody(
                            versionedUrl,
                            headers: [:],
                            deadline: deadline,
                            transport: transport
                        ), let loaded = await applyCatalogPages([catalogBody]) {
                            lastReciterCount = loaded
                            apiPagesFetched += 1
                        } else {
                            refetchSucceeded = false
                        }
                    } else if apiPlan.canFetchFromApi {
                        let result = await refreshFromApi(apiPlan: apiPlan, nowMs: nowMs)
                        apiPagesFetched = result?.pages ?? 0
                        lastReciterCount = result?.reciterCount
                        refetchSucceeded = result != nil
                        apiRefreshSucceeded = refetchSucceeded
                    }
                    versionPollSucceeded = refetchSucceeded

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
           apiRefreshSucceeded == nil,
           isApiRefreshDue {
            let result = await refreshFromApi(apiPlan: apiPlan, nowMs: nowMs)
            apiPagesFetched = result?.pages ?? 0
            lastReciterCount = result?.reciterCount
            apiRefreshSucceeded = result != nil
        }

        return CatalogSyncOutcome(
            backendEnabled: true,
            fallbackApplied: false,
            catalogVersionUpdatedTo: updatedVersion,
            apiPagesFetched: apiPagesFetched,
            activeReciterCount: lastReciterCount,
            refreshed: apiRefreshSucceeded ?? (versionPollSucceeded && !isApiDisrupted)
        )
    }

    /// One paginated download attempt. Records when it ran and whether the backend is reachable.
    private func refreshFromApi(
        apiPlan: CatalogApiSyncPlanModel,
        nowMs: Int64
    ) async -> (pages: Int, reciterCount: UInt32)? {
        lastApiRefreshAtMs = nowMs
        var result: (pages: Int, reciterCount: UInt32)?
        if let pages = await fetchAllApiPages(apiPlan: apiPlan),
           let count = await applyCatalogPages(pages) {
            result = (pages.count, count)
        }
        setApiDisrupted(result == nil)
        return result
    }

    private func setApiDisrupted(_ disrupted: Bool) {
        guard disrupted != isApiDisrupted else { return }
        isApiDisrupted = disrupted
        onApiHealthChange?(disrupted, hasDownloadedCatalog)
    }

    /// Every page of the catalogue, or `nil` when any of them is missing. The refresh time limit
    /// covers all pages together.
    private func fetchAllApiPages(apiPlan: CatalogApiSyncPlanModel) async -> [String]? {
        guard let apiBaseUrl = configuration.apiBaseUrl else { return nil }
        var headers: [String: String] = ["Content-Type": "application/json"]
        if let apiKey = configuration.apiKey?.trimmingCharacters(in: .whitespacesAndNewlines),
           !apiKey.isEmpty {
            headers["Authorization"] = "Bearer \(apiKey)"
        }

        let engineRef = self.engine
        let deadline = Self.deadline(afterMs: apiPlan.refreshTimeoutMs)
        var bodies: [String] = []
        var nextPage: UInt32? = 1
        while let page = nextPage {
            guard page <= Self.maxApiPages,
                  let pageUrlString = engine.catalogBuildRecitersApiPageUrl(
                      apiBaseUrl: apiBaseUrl,
                      page: page,
                      limit: apiPlan.pageSize
                  ),
                  let pageUrl = URL(string: pageUrlString),
                  let body = await Self.fetchBody(
                      pageUrl,
                      headers: headers,
                      deadline: deadline,
                      transport: transport
                  ) else {
                return nil
            }
            bodies.append(body)
            nextPage = await Task.detached(priority: .utility) {
                engineRef.catalogParseRecitersApiNextPage(pageJson: body, currentPage: page)
            }.value
        }
        return bodies
    }

    /// Loads a complete download in one step, so an unreadable page leaves the catalogue unchanged.
    private func applyCatalogPages(_ pages: [String]) async -> UInt32? {
        let engineRef = self.engine
        let count = await Task.detached(priority: .utility) { () -> UInt32? in
            guard let json = Self.combinedCatalogJson(pages) else { return nil }
            return try? engineRef.loadRecitersJson(json)
        }.value
        if count != nil {
            hasDownloadedCatalog = true
        }
        return count
    }

    /// Joins `{"data": [...]}` or `[...]` pages into one payload; `nil` when a page is neither.
    nonisolated static func combinedCatalogJson(_ pages: [String]) -> String? {
        guard pages.count > 1 else { return pages.first }
        var reciters: [Any] = []
        for page in pages {
            guard let json = try? JSONSerialization.jsonObject(with: Data(page.utf8)) else { return nil }
            if let list = json as? [Any] {
                reciters += list
            } else if let list = (json as? [String: Any])?["data"] as? [Any] {
                reciters += list
            } else {
                return nil
            }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: ["data": reciters]) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    private nonisolated static func deadline(afterMs timeoutMs: UInt64) -> TimeInterval {
        ProcessInfo.processInfo.systemUptime + TimeInterval(timeoutMs) / 1000.0
    }

    /// Body of a 2xx answer that is complete before `deadline` (system uptime). The race is needed
    /// because `URLRequest.timeoutInterval` only limits the wait between bytes.
    private nonisolated static func fetchBody(
        _ url: URL,
        headers: [String: String],
        deadline: TimeInterval,
        transport: @escaping CatalogSyncHTTPTransport
    ) async -> String? {
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        guard remaining > 0 else { return nil }
        let response = try? await withThrowingTaskGroup(of: CatalogSyncHTTPResponse.self) { group in
            group.addTask {
                try await transport(url, headers, remaining)
            }
            group.addTask {
                try await Task.sleep(for: .seconds(remaining))
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            return try await group.next()
        }
        guard let response, (200..<300).contains(response.statusCode) else { return nil }
        return response.body
    }
}
