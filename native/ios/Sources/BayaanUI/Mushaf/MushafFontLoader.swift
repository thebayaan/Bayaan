import BayaanCoreModels
import CoreGraphics
import CoreText
import Foundation
import Observation
import SwiftUI

/// Dynamically registers extracted Bayaan Mushaf OpenType/TrueType fonts
/// (`DigitalKhatt*.otf`, `DigitalKhattIndoPak.otf`, `UthmanicHafs1Ver18.ttf`,
/// `ScheherazadeNew-Regular.ttf`, `quran-common.ttf`, `surah-name-*.ttf`,
/// and per-page QCF V4 `Documents/qcf-fonts/p{page}-v4.ttf` fonts) via
/// `CTFontManagerRegisterGraphicsFont` with bounded 24-entry LRU caching.
public final class MushafFontLoader: @unchecked Sendable {
    public static let shared = MushafFontLoader()

    private struct RegisteredFontEntry {
        let postScriptName: String
        let cgFont: CGFont
    }

    private let lock = NSLock()
    private let maxCachedFonts = 24
    private var registeredFonts: [String: RegisteredFontEntry] = [:]
    private var accessOrder: [String] = []
    private var extraSearchRoots: [URL] = []

    private init() {}

    /// Registers an extracted `bayaan_data/` or `assets-linked/` root directory
    /// so dynamic fonts can be discovered at runtime.
    public func addSearchRoot(_ url: URL) {
        lock.withLock {
            if !extraSearchRoots.contains(url) {
                extraSearchRoots.insert(url, at: 0)
            }
        }
    }

    public func font(
        for scriptOption: MushafScriptOption,
        rewayah: RewayahId,
        pageNumber: UInt16 = 1,
        size: CGFloat,
        weight: Font.Weight = .regular
    ) -> Font {
        let resolved = scriptOption.renderer.effective(for: rewayah)
        let key: String
        if resolved.usesQcfGlyphs(for: rewayah) {
            key = "qcf:p\(pageNumber)"
        } else {
            key = "\(resolved.rawValue):\(rewayah.rawValue)"
        }

        if let postScriptName = resolvePostScriptName(
            cacheKey: key,
            candidates: candidatePaths(for: scriptOption, rewayah: rewayah, pageNumber: pageNumber)
        ) {
            return .custom(postScriptName, size: size)
        }
        return .system(size: size, weight: weight, design: .serif)
    }

    /// Registers a bundled font file resolved via `BayaanAssetResolver` once per process
    /// using `CTFontManagerRegisterGraphicsFont`, returning its registered PostScript name
    /// so SwiftUI `Font.custom(psName, size:)` resolves reliably without falling back to system font.
    public func registerBundledFontIfNeeded(filename: String) -> String? {
        let cacheKey = "bundled:\(filename.lowercased())"
        if let cached = lock.withLock({ () -> String? in
            guard let entry = registeredFonts[cacheKey] else { return nil }
            touchLRU(cacheKey)
            return entry.postScriptName
        }) {
            return cached
        }

        guard let cgFont = BayaanAssetResolver.shared.cgFont(filename: filename) else {
            return nil
        }
        var error: Unmanaged<CFError>?
        _ = CTFontManagerRegisterGraphicsFont(cgFont, &error)
        guard let psName = cgFont.postScriptName as String?, !psName.isEmpty else {
            return nil
        }
        let evicted = lock.withLock {
            storeLRU(key: cacheKey, postScriptName: psName, cgFont: cgFont)
        }
        Self.unregisterFonts(evicted)
        return psName
    }

    /// `fixed` is for a caller that has applied Dynamic Type itself and needs the size unrounded.
    private static func customFont(_ name: String, size: CGFloat, fixed: Bool) -> Font {
        fixed ? .custom(name, fixedSize: size) : .custom(name, size: size)
    }

    /// Registers and returns `ScheherazadeNew-Regular` for theme swatch glyphs (`ReadingThemeContent.tsx:607`).
    public func scheherazadeRegularFont(size: CGFloat, fixed: Bool = false) -> Font {
        if let psName = registerBundledFontIfNeeded(filename: "ScheherazadeNew-Regular.ttf") {
            return Self.customFont(psName, size: size, fixed: fixed)
        }
        let candidates = [
            "fonts/ScheherazadeNew-Regular.ttf",
            "fonts/app-fonts/ScheherazadeNew-Regular.ttf",
        ]
        if let psName = resolvePostScriptName(cacheKey: "scheherazade_regular", candidates: candidates) {
            return Self.customFont(psName, size: size, fixed: fixed)
        }
        return Self.customFont("ScheherazadeNew-Regular", size: size, fixed: fixed)
    }

    public func arabicReadingFont(size: CGFloat, weight: Font.Weight = .regular, fixed: Bool = false) -> Font {
        for bundled in ["UthmanicHafs1Ver18.ttf", "ScheherazadeNew-Regular.ttf", "DigitalKhattQuranicV1.otf", "DigitalKhattFont.otf"] {
            if let psName = registerBundledFontIfNeeded(filename: bundled) {
                return Self.customFont(psName, size: size, fixed: fixed)
            }
        }
        let candidates = [
            "fonts/app-fonts/UthmanicHafs1Ver18.ttf",
            "fonts/UthmanicHafs1Ver18.ttf",
            "fonts/app-fonts/Uthmani.otf",
            "fonts/Uthmani.otf",
            "fonts/app-fonts/ScheherazadeNew-Regular.ttf",
            "fonts/ScheherazadeNew-Regular.ttf",
            "mushaf/digitalkhatt/DigitalKhattFont.otf",
            "fonts/DigitalKhattFont.otf",
        ]
        if let psName = resolvePostScriptName(cacheKey: "arabic_reading_body", candidates: candidates) {
            return Self.customFont(psName, size: size, fixed: fixed)
        }
        return .system(size: size, weight: weight, design: .serif)
    }

    /// Resolves the active Digital Khatt OpenType font for Reading List / Verse-by-Verse Arabic text
    /// (`origin/develop` `VerseItem.tsx:803-824`), rendering a single crisp ayah rosette via `U+06DD` +
    /// Eastern Arabic digits without `UthmanicHafs1Ver18.ttf`'s embedded-rosette duplication.
    public func digitalKhattReadingFont(
        for renderer: MushafRenderer,
        rewayah: RewayahId = .hafs,
        size: CGFloat,
        fixed: Bool = false
    ) -> Font {
        let effective = renderer.effective(for: rewayah)
        let filename: String
        let candidates: [String]
        let key: String
        switch effective {
        case .dkIndopak:
            filename = "DigitalKhattIndoPak.otf"
            key = "dk_reading_indopak"
            candidates = [
                "fonts/DigitalKhattIndoPak.otf",
                "mushaf/indopak/DigitalKhattIndoPak.otf",
                "fonts/DigitalKhattQuranicV1.otf",
                "fonts/DigitalKhattFont.otf",
            ]
        case .dkV1:
            filename = "DigitalKhattQuranicV1.otf"
            key = "dk_reading_v1"
            candidates = [
                "fonts/DigitalKhattQuranicV1.otf",
                "mushaf/digitalkhatt/DigitalKhattQuranicV1.otf",
                "fonts/DigitalKhattFont.otf",
                "mushaf/digitalkhatt/DigitalKhattFont.otf",
            ]
        case .dkV2, .qcfV2:
            filename = "DigitalKhattFont.otf"
            key = "dk_reading_v2"
            candidates = [
                "fonts/DigitalKhattFont.otf",
                "mushaf/digitalkhatt/DigitalKhattFont.otf",
                "fonts/DigitalKhattQuranicV1.otf",
                "mushaf/digitalkhatt/DigitalKhattQuranicV1.otf",
            ]
        }

        if let psName = registerBundledFontIfNeeded(filename: filename) {
            return Self.customFont(psName, size: size, fixed: fixed)
        }
        if let psName = resolvePostScriptName(cacheKey: key, candidates: candidates) {
            return Self.customFont(psName, size: size, fixed: fixed)
        }
        return arabicReadingFont(size: size, fixed: fixed)
    }

    public func quranCommonFont(size: CGFloat) -> Font? {
        let candidates = [
            "mushaf/quran-common.ttf",
            "fonts/quran-common.ttf",
        ]
        guard let psName = resolvePostScriptName(cacheKey: "quran_common", candidates: candidates) else {
            return nil
        }
        return .custom(psName, size: size)
    }

    public func surahNameFont(size: CGFloat) -> Font? {
        let candidates = [
            "mushaf/surah-name-v4.ttf",
            "mushaf/surah-name-v2.ttf",
            "fonts/app-fonts/surah_names.ttf",
            "fonts/surah_names.ttf",
        ]
        guard let psName = resolvePostScriptName(cacheKey: "surah_names", candidates: candidates) else {
            return nil
        }
        return .custom(psName, size: size)
    }

    public func clearCache() {
        let evicted: [CGFont] = lock.withLock {
            var seenPS = Set<String>()
            var fonts: [CGFont] = []
            for entry in registeredFonts.values where seenPS.insert(entry.postScriptName).inserted {
                fonts.append(entry.cgFont)
            }
            registeredFonts.removeAll()
            accessOrder.removeAll()
            return fonts
        }
        Self.unregisterFonts(evicted)
    }

    public func candidatePaths(
        for scriptOption: MushafScriptOption,
        rewayah: RewayahId = .hafs,
        pageNumber: UInt16
    ) -> [String] {
        let effective = scriptOption.renderer.effective(for: rewayah)
        switch effective {
        case .dkIndopak:
            return [
                "mushaf/indopak/DigitalKhattIndoPak.otf",
                "fonts/DigitalKhattIndoPak.otf",
                "fonts/app-fonts/Uthmani.otf",
                "fonts/app-fonts/ScheherazadeNew-Regular.ttf",
            ]
        case .qcfV2:
            if rewayah == .hafs {
                return [
                    "qcf-fonts/p\(pageNumber)-v4.ttf",
                    "mushaf/qcf/v4/p\(pageNumber).ttf",
                    "fonts/qcf_v4/p\(pageNumber).ttf",
                ]
            }
            return [
                "mushaf/digitalkhatt/DigitalKhattFont.otf",
                "fonts/DigitalKhattFont.otf",
                "fonts/app-fonts/UthmanicHafs1Ver18.ttf",
            ]
        case .dkV1:
            return [
                "mushaf/digitalkhatt/DigitalKhattQuranicV1.otf",
                "fonts/DigitalKhattQuranicV1.otf",
                "mushaf/digitalkhatt/DigitalKhattFont.otf",
                "fonts/DigitalKhattFont.otf",
                "fonts/app-fonts/UthmanicHafs1Ver18.ttf",
            ]
        case .dkV2:
            return [
                "mushaf/digitalkhatt/DigitalKhattFont.otf",
                "fonts/DigitalKhattFont.otf",
                "fonts/app-fonts/UthmanicHafs1Ver18.ttf",
                "fonts/app-fonts/Uthmani.otf",
                "fonts/app-fonts/ScheherazadeNew-Regular.ttf",
            ]
        }
    }

    private func resolvePostScriptName(cacheKey: String, candidates: [String]) -> String? {
        if let cached = lock.withLock({ () -> String? in
            guard let entry = registeredFonts[cacheKey] else { return nil }
            touchLRU(cacheKey)
            return entry.postScriptName
        }) {
            return cached
        }

        let roots = defaultSearchRoots()
        for rel in candidates {
            for root in roots {
                let candidateURL = root.appendingPathComponent(rel)
                if FileManager.default.fileExists(atPath: candidateURL.path),
                   let registered = registerFontFile(at: candidateURL) {
                    let evicted = lock.withLock {
                        storeLRU(key: cacheKey, postScriptName: registered.postScriptName, cgFont: registered.cgFont)
                    }
                    Self.unregisterFonts(evicted)
                    return registered.postScriptName
                }
            }
        }
        return nil
    }

    private func registerFontFile(at url: URL) -> RegisteredFontEntry? {
        guard let provider = CGDataProvider(url: url as CFURL),
              let cgFont = CGFont(provider)
        else {
            return nil
        }

        var error: Unmanaged<CFError>?
        _ = CTFontManagerRegisterGraphicsFont(cgFont, &error)
        if let psName = cgFont.postScriptName as String?, !psName.isEmpty {
            return RegisteredFontEntry(postScriptName: psName, cgFont: cgFont)
        }
        return nil
    }

    private func defaultSearchRoots() -> [URL] {
        var roots = lock.withLock { extraSearchRoots }
        let fm = FileManager.default
        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            roots.append(docs)
        }
        if let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            roots.append(appSupport.appendingPathComponent("bayaan_data", isDirectory: true))
            roots.append(appSupport)
        }
        if let bundleRes = Bundle.main.resourceURL {
            roots.append(bundleRes.appendingPathComponent("bayaan_data", isDirectory: true))
            roots.append(bundleRes)
        }
        return roots
    }

    private func touchLRU(_ key: String) {
        if let idx = accessOrder.firstIndex(of: key) {
            accessOrder.remove(at: idx)
        }
        accessOrder.append(key)
    }

    private func storeLRU(key: String, postScriptName: String, cgFont: CGFont) -> [CGFont] {
        registeredFonts[key] = RegisteredFontEntry(postScriptName: postScriptName, cgFont: cgFont)
        touchLRU(key)
        var evictedToUnregister: [CGFont] = []
        while accessOrder.count > maxCachedFonts {
            let eldest = accessOrder.removeFirst()
            if let evicted = registeredFonts.removeValue(forKey: eldest) {
                let stillReferenced = registeredFonts.values.contains { $0.postScriptName == evicted.postScriptName }
                if !stillReferenced {
                    evictedToUnregister.append(evicted.cgFont)
                }
            }
        }
        return evictedToUnregister
    }

    private static func unregisterFonts(_ fonts: [CGFont]) {
        for cgFont in fonts {
            var error: Unmanaged<CFError>?
            _ = CTFontManagerUnregisterGraphicsFont(cgFont, &error)
        }
    }
}

// MARK: - QCF V4 24-Typeface LRU + M1 Rust Download Coordinator Integration

/// Loaded QCF V4 font handle carrying the CoreGraphics `CGFont` and disk path for off-main-thread
/// Rust `layoutQcfPageFromFontFile` / `layoutQcfPageByNumber` layout calculation.
public struct QCFTypefaceHandle: @unchecked Sendable {
    public let pageNumber: UInt16
    public let variant: QcfFontVariantKind
    public let cgFont: CGFont
    public let localFilePath: String
    public let byteSize: UInt64

    public init(
        pageNumber: UInt16,
        variant: QcfFontVariantKind,
        cgFont: CGFont,
        localFilePath: String,
        byteSize: UInt64
    ) {
        self.pageNumber = pageNumber
        self.variant = variant
        self.cgFont = cgFont
        self.localFilePath = localFilePath
        self.byteSize = byteSize
    }
}

public enum QCFV4FontError: Error, LocalizedError, Equatable, Sendable {
    case invalidPage(UInt16)
    case downloadUnavailable
    case downloadFailed(String)
    case corruptFontFile(UInt16)

    public var errorDescription: String? {
        switch self {
        case let .invalidPage(p): return "Invalid QCF page number: \(p)"
        case .downloadUnavailable: return "Unable to download QCF page font."
        case let .downloadFailed(msg): return msg
        case let .corruptFontFile(p): return "QCF font for page \(p) is corrupted and was removed."
        }
    }
}

/// Authoritative QCF 1440 (`qcf_v2`) V4 Font Manager matching `origin/develop`
/// `services/mushaf/QCFFontLoader.ts` + `mushaf_contract_reference.json` 1:1:
/// - Persists strictly to `Documents/qcf-fonts/p{page}-v4.ttf` via M1's `BayaanDownloadExecutor`
/// - Sweeps legacy `QCF2\d{3}\.ttf(\.download)?` + stale `.part` files once per session via Rust
/// - Single shared **24-typeface LRU** across `v4`, `v4-dark`, and `v4-mono` (synchronized with Rust)
/// - Pure-Rust OpenType `COLR`/`CPAL` patching off the main thread (`patchQcfFontVariant`)
/// - Automatic corrupt-file eviction so retries cleanly re-download
/// - Neighbor prefetch offsets `[+1, -1, +2, -2, +3, -3]`
public final class QCFV4FontCache: @unchecked Sendable {
    public static let shared = QCFV4FontCache()
    public static let maxCachedTypefaces = 24
    public static let prefetchOffsets: [Int] = [1, -1, 2, -2, 3, -3]

    private let lock = NSLock()
    private var cache: [String: QCFTypefaceHandle] = [:]
    private var lruOrder: [String] = []
    private var didSweepLegacy = false
    private var inFlightDownloads: [UInt16: [CheckedContinuation<String, Error>]] = [:]
    private var prefetchTask: Task<Void, Never>?

    public init() {}

    public static func cacheKey(page: UInt16, variant: QcfFontVariantKind) -> String {
        "p\(page)-\(variant.rawValue)"
    }

    /// Resolves `Documents` directory path (or custom override for tests).
    public static func defaultDocumentsDirectory() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    /// Resolves exact `Documents/qcf-fonts/p{page}-v4.ttf` path via Rust (falling back to canonical subpath).
    public func localFontPath(
        page: UInt16,
        documentsDir: String,
        dataSource: (any MushafStudyDataSource)?
    ) -> String {
        if let rustPath = dataSource?.qcfFontPathForPage(documentsDir: documentsDir, pageNumber: page),
           !rustPath.isEmpty {
            return rustPath
        }
        return URL(fileURLWithPath: documentsDir, isDirectory: true)
            .appendingPathComponent("qcf-fonts", isDirectory: true)
            .appendingPathComponent("p\(page)-v4.ttf")
            .path
    }

    /// O(1) read without mutating LRU recency (`QCFFontLoader.peekTypeface` parity).
    public func peekTypeface(page: UInt16, variant: QcfFontVariantKind) -> QCFTypefaceHandle? {
        let key = Self.cacheKey(page: page, variant: variant)
        return lock.withLock { cache[key] }
    }

    /// O(1) read promoting the accessed key to MRU tail (`QCFFontLoader.getTypeface` parity).
    public func getTypeface(page: UInt16, variant: QcfFontVariantKind) -> QCFTypefaceHandle? {
        let key = Self.cacheKey(page: page, variant: variant)
        return lock.withLock {
            guard let hit = cache[key] else { return nil }
            touchLocked(key)
            return hit
        }
    }

    public var cachedTypefaceCount: Int {
        lock.withLock { cache.count }
    }

    /// Clears all in-memory `CGFont` typefaces (invoked on memory warning).
    public func clearMemoryCache() {
        let pendingPrefetch: Task<Void, Never>? = lock.withLock {
            cache.removeAll(keepingCapacity: false)
            lruOrder.removeAll(keepingCapacity: false)
            let task = prefetchTask
            prefetchTask = nil
            return task
        }
        pendingPrefetch?.cancel()
    }

    /// Runs the legacy `QCF2\d{3}\.ttf(\.download)?` sweep at most once per app session off-main.
    public func sweepLegacyFontsOnceIfNeeded(
        documentsDir: String,
        dataSource: (any MushafStudyDataSource)?
    ) {
        let shouldRun = lock.withLock { () -> Bool in
            guard !didSweepLegacy else { return false }
            didSweepLegacy = true
            return true
        }
        guard shouldRun else { return }
        Task.detached(priority: .utility) {
            _ = dataSource?.qcfSweepLegacyFonts(documentsDir: documentsDir)
        }
    }

    /// Ensures the QCF V4 typeface for `(page, variant)` is loaded into the 24-typeface LRU,
    /// downloading `p{page}-v4.ttf` via M1's `BayaanDownloadExecutor` off-main if not on disk.
    public func ensureTypeface(
        page: UInt16,
        variant: QcfFontVariantKind,
        dataSource: (any MushafStudyDataSource)?,
        downloadExecutor: BayaanDownloadExecutor?,
        documentsDir: String? = nil
    ) async throws -> QCFTypefaceHandle {
        guard (1...MushafRenderer.totalPagesAllRenderers).contains(page) else {
            throw QCFV4FontError.invalidPage(page)
        }
        let docsDir = documentsDir ?? Self.defaultDocumentsDirectory().path
        sweepLegacyFontsOnceIfNeeded(documentsDir: docsDir, dataSource: dataSource)

        if let hit = getTypeface(page: page, variant: variant) {
            recordUse(of: hit, dataSource: dataSource)
            return hit
        }

        let fontPath: String
        let expectedPath = localFontPath(page: page, documentsDir: docsDir, dataSource: dataSource)
        let readyOnDisk: Bool = {
            if let ds = dataSource, ds.isQcfPageReady(documentsDir: docsDir, pageNumber: page) {
                return true
            }
            if FileManager.default.fileExists(atPath: expectedPath),
               let attrs = try? FileManager.default.attributesOfItem(atPath: expectedPath),
               let size = attrs[.size] as? NSNumber,
               size.intValue > 1024 {
                return true
            }
            return false
        }()

        if readyOnDisk {
            fontPath = expectedPath
        } else {
            fontPath = try await downloadPageFontViaExecutor(
                page: page,
                documentsDir: docsDir,
                expectedPath: expectedPath,
                downloadExecutor: downloadExecutor
            )
        }

        // Build & patch CGFont off the main thread via Rust `patchQcfFontVariant`.
        return try await Task.detached(priority: .userInitiated) { [self] in
            let url = URL(fileURLWithPath: fontPath)
            guard let raw = try? Data(contentsOf: url), raw.count > 1024 else {
                try? FileManager.default.removeItem(at: url)
                throw QCFV4FontError.corruptFontFile(page)
            }
            let patched: Data
            if variant == .v4 {
                patched = raw
            } else if let ds = dataSource {
                patched = ds.patchQcfFontVariant(ttfBytes: raw, variant: variant)
            } else {
                patched = raw
            }
            guard let provider = CGDataProvider(data: patched as CFData),
                  let cgFont = CGFont(provider)
            else {
                // Corrupt cache recovery (`mushaf_contract_reference.json:108`): delete idempotently.
                try? FileManager.default.removeItem(at: url)
                throw QCFV4FontError.corruptFontFile(page)
            }

            let handle = QCFTypefaceHandle(
                pageNumber: page,
                variant: variant,
                cgFont: cgFont,
                localFilePath: fontPath,
                byteSize: UInt64(patched.count)
            )
            self.recordUse(of: handle, dataSource: dataSource)
            return handle
        }.value
    }

    /// Prefetches neighbor pages `[+1, -1, +2, -2, +3, -3]` at `.utility` priority,
    /// cancelling any superseded prefetch task from earlier pages during fast swipes.
    public func prefetchNeighbors(
        around page: UInt16,
        variant: QcfFontVariantKind,
        dataSource: (any MushafStudyDataSource)?,
        downloadExecutor: BayaanDownloadExecutor?,
        documentsDir: String? = nil
    ) {
        let targets = Self.prefetchOffsets.compactMap { delta -> UInt16? in
            let next = Int(page) + delta
            guard next >= 1, next <= Int(MushafRenderer.totalPagesAllRenderers) else { return nil }
            return UInt16(next)
        }
        let docsDir = documentsDir ?? Self.defaultDocumentsDirectory().path
        let previousTask: Task<Void, Never>? = lock.withLock {
            let prev = prefetchTask
            let nextTask = Task.detached(priority: .utility) { [self] in
                for target in targets {
                    if Task.isCancelled { return }
                    if self.peekTypeface(page: target, variant: variant) != nil { continue }
                    _ = try? await self.ensureTypeface(
                        page: target,
                        variant: variant,
                        dataSource: dataSource,
                        downloadExecutor: downloadExecutor,
                        documentsDir: docsDir
                    )
                }
            }
            prefetchTask = nextTask
            return prev
        }
        previousTask?.cancel()
    }

    // MARK: - Private M1 Download Executor Bridge & LRU Eviction

    private func downloadPageFontViaExecutor(
        page: UInt16,
        documentsDir: String,
        expectedPath: String,
        downloadExecutor: BayaanDownloadExecutor?
    ) async throws -> String {
        guard let executor = downloadExecutor else {
            throw QCFV4FontError.downloadUnavailable
        }

        return try await withCheckedThrowingContinuation { continuation in
            let shouldStart = lock.withLock { () -> Bool in
                if inFlightDownloads[page] != nil {
                    inFlightDownloads[page]?.append(continuation)
                    return false
                }
                inFlightDownloads[page] = [continuation]
                return true
            }
            guard shouldStart else { return }

            Task { @MainActor [self] in
                do {
                    let plan = try executor.downloadQcfFont(page: page)
                    guard let spec = plan.specs.first else {
                        self.completeDownload(page: page, result: .failure(QCFV4FontError.downloadUnavailable))
                        return
                    }
                    let taskId = spec.taskId
                    let finalPath = spec.finalPath.isEmpty ? expectedPath : spec.finalPath

                    // Await reactive `@Observable` transitions on `executor.tasks` (zero `@MainActor` polling loops!).
                    let result = await Self.awaitExecutorCompletion(
                        executor: executor,
                        taskId: taskId,
                        fallbackPath: finalPath,
                        page: page,
                        timeoutSeconds: 35
                    )
                    self.completeDownload(page: page, result: result)
                } catch {
                    self.completeDownload(page: page, result: .failure(error))
                }
            }
        }
    }

    @MainActor
    private static func awaitExecutorCompletion(
        executor: BayaanDownloadExecutor,
        taskId: String,
        fallbackPath: String,
        page: UInt16,
        timeoutSeconds: UInt64
    ) async -> Result<String, Error> {
        // Fast-path check off-main if the file was already committed before observation attached.
        let alreadyOnDisk = await Task.detached(priority: .utility) {
            Self.isValidFontFile(atPath: fallbackPath)
        }.value
        if alreadyOnDisk {
            return .success(fallbackPath)
        }

        final class CompletionBox: @unchecked Sendable {
            let lock = NSLock()
            var finished = false
            var continuation: CheckedContinuation<Result<String, Error>, Never>?
            var timeoutTask: Task<Void, Never>?

            func resolve(_ result: Result<String, Error>) {
                let cont: CheckedContinuation<Result<String, Error>, Never>? = lock.withLock {
                    guard !finished else { return nil }
                    finished = true
                    timeoutTask?.cancel()
                    timeoutTask = nil
                    let c = continuation
                    continuation = nil
                    return c
                }
                cont?.resume(returning: result)
            }
        }

        @MainActor
        final class DownloadTaskObserver {
            let executor: BayaanDownloadExecutor
            let taskId: String
            let fallbackPath: String
            let box: CompletionBox

            init(
                executor: BayaanDownloadExecutor,
                taskId: String,
                fallbackPath: String,
                box: CompletionBox
            ) {
                self.executor = executor
                self.taskId = taskId
                self.fallbackPath = fallbackPath
                self.box = box
            }

            func evaluateCurrentStatus() -> Result<String, Error>? {
                guard let status = executor.tasks[taskId] else { return nil }
                switch status.state {
                case .completed:
                    let resolvedPath = status.finalPath.isEmpty ? fallbackPath : status.finalPath
                    return .success(resolvedPath)
                case .failed:
                    return .failure(QCFV4FontError.downloadFailed(status.errorMessage ?? "Failed to download QCF font"))
                case .cancelled:
                    return .failure(QCFV4FontError.downloadFailed("QCF font download cancelled"))
                case .pending, .downloading, .paused, .verifying:
                    return nil
                }
            }

            func observeNext() {
                if let terminal = evaluateCurrentStatus() {
                    box.resolve(terminal)
                    return
                }
                withObservationTracking {
                    _ = executor.tasks[taskId]
                } onChange: { [weak self] in
                    Task { @MainActor [weak self] in
                        self?.observeNext()
                    }
                }
            }
        }

        let box = CompletionBox()
        let observer = DownloadTaskObserver(
            executor: executor,
            taskId: taskId,
            fallbackPath: fallbackPath,
            box: box
        )

        let outcome: Result<String, Error> = await withCheckedContinuation { continuation in
            box.lock.withLock {
                box.continuation = continuation
            }

            box.timeoutTask = Task {
                try? await Task.sleep(for: .seconds(timeoutSeconds))
                box.resolve(.failure(QCFV4FontError.downloadFailed("Timed out downloading QCF page \(page)")))
            }

            observer.observeNext()
        }
        _ = observer

        switch outcome {
        case let .success(path):
            let valid = await Task.detached(priority: .utility) {
                Self.isValidFontFile(atPath: path)
            }.value
            return valid
                ? .success(path)
                : .failure(QCFV4FontError.downloadFailed("Missing committed font file"))
        case let .failure(err):
            return .failure(err)
        }
    }

    private nonisolated static func isValidFontFile(atPath path: String) -> Bool {
        guard FileManager.default.fileExists(atPath: path),
              let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let size = attrs[.size] as? NSNumber
        else {
            return false
        }
        return size.intValue > 1024
    }

    private func completeDownload(page: UInt16, result: Result<String, Error>) {
        let waiters = lock.withLock { () -> [CheckedContinuation<String, Error>] in
            inFlightDownloads.removeValue(forKey: page) ?? []
        }
        for waiter in waiters {
            waiter.resume(with: result)
        }
    }

    /// Makes `handle` the most recently used typeface here and in Rust, which names the one to evict.
    /// Cache hits count too: otherwise Rust would name the font loaded first, even while it is on screen.
    private func recordUse(of handle: QCFTypefaceHandle, dataSource: (any MushafStudyDataSource)?) {
        let eviction = dataSource?.qcfRecordTypefaceLoaded(
            pageNumber: handle.pageNumber,
            variant: handle.variant,
            byteSize: handle.byteSize
        )
        insertIntoLRU(handle: handle, rustEviction: eviction)
    }

    private func insertIntoLRU(handle: QCFTypefaceHandle, rustEviction: QcfTypefaceInsertResultModel?) {
        let key = Self.cacheKey(page: handle.pageNumber, variant: handle.variant)
        lock.withLock {
            cache[key] = handle
            touchLocked(key)
            if let evictedPage = rustEviction?.evictedPage,
               let evictedVariantRaw = rustEviction?.evictedVariant,
               let evictedVariant = QcfFontVariantKind(rawValue: evictedVariantRaw) {
                let evictedKey = Self.cacheKey(page: evictedPage, variant: evictedVariant)
                if evictedKey != key {
                    cache.removeValue(forKey: evictedKey)
                    lruOrder.removeAll(where: { $0 == evictedKey })
                }
            }
            while lruOrder.count > Self.maxCachedTypefaces {
                let oldest = lruOrder.removeFirst()
                cache.removeValue(forKey: oldest)
            }
        }
    }

    private func touchLocked(_ key: String) {
        if let idx = lruOrder.firstIndex(of: key) {
            lruOrder.remove(at: idx)
        }
        lruOrder.append(key)
    }
}
