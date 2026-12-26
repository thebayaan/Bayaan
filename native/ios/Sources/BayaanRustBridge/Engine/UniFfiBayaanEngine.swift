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

    let engine: BayaanFFI.BayaanEngine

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

    func mapError<T>(_ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch let error as BayaanFFI.BayaanError {
            throw error.toCoreError()
        }
    }
}

private final class FfiEngineObserverAdapter: BayaanFFI.BayaanEngineObserver, @unchecked Sendable {
    private weak var observer: (any BayaanCoreModels.EngineObserver)?

    init(observer: any BayaanCoreModels.EngineObserver) {
        self.observer = observer
    }

    func onEngineEvent(event: BayaanFFI.FfiEngineEvent) {
        observer?.onEngineEvent(event.toCoreModel())
    }
}
