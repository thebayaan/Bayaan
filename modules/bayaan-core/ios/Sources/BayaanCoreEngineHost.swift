import CoreGraphics
import CoreText
import Foundation
import UIKit

/// Key identifying a shaped Digital Khatt Mushaf page in our bounded in-memory LRU cache.
struct BayaanShapeCacheKey: Hashable {
    let script: MushafScript
    let rewayah: RewayahId
    let page: UInt16
    let widthBucket: Int
    let fontSizeBucket: Int
    let darkMode: Bool
    let tajweedEnabled: Bool
}

struct BayaanVerseSearchRecord {
    let verseKey: String
    let surah: Int
    let ayah: Int
    let arabicText: String
    let translationText: String
    let normalizedTranslation: String
}

/// Thread-safe singleton hosting the compiled Rust `BayaanEngine`, CoreText font cache,
/// background HarfBuzz (`rustybuzz`) 16-page LRU shaper, and hybrid Arabic/English Quran search.
final class BayaanCoreEngineHost: @unchecked Sendable {
    static let shared = BayaanCoreEngineHost()

    private let engineLock = NSLock()
    private let engineInitQueue = DispatchQueue(
        label: "com.bayaan.core.engine.init",
        qos: .userInitiated
    )
    private var rustEngine: BayaanEngine?
    private var cachedAssetsDir: URL?
    private var loadedFontsCount: Int = 0
    private var loadedMushaf: Bool = false
    private var loadedSearch: Bool = false

    private let fontLock = NSLock()
    private var registeredFonts = false
    private var ctFontCache: [String: CTFont] = [:]

    private let cacheLock = NSLock()
    private var shapedCache: [BayaanShapeCacheKey: FfiShapedPage] = [:]
    private var shapedLRUOrder: [BayaanShapeCacheKey] = []
    private let maxCachedPages = 16

    private let verseLock = NSLock()
    private var verseMapLoaded = false
    private var arabicByVerseKey: [String: String] = [:]
    private var translationByVerseKey: [String: String] = [:]
    private var searchRecords: [BayaanVerseSearchRecord] = []

    private let shapeQueue = DispatchQueue(
        label: "com.bayaan.core.harfbuzz.shape",
        qos: .userInteractive,
        attributes: .concurrent
    )
    private let prefetchQueue = DispatchQueue(
        label: "com.bayaan.core.harfbuzz.prefetch",
        qos: .utility,
        attributes: .concurrent
    )
    private let searchQueue = DispatchQueue(
        label: "com.bayaan.core.search",
        qos: .userInitiated
    )
    private let searchDbLock = NSLock()
    private var cachedRoots: [[String: Any]]?

    private init() {}

    // MARK: - Bundle & Engine Bootstrap (Zero Startup Copy)

    func assetsDirectoryURL() -> URL? {
        if let cached = engineLock.withLock({ cachedAssetsDir }) {
            return cached
        }
        let podBundle = Bundle(for: BayaanCoreEngineHost.self)
        var candidates: [URL] = []

        if let dataBundleURL = podBundle.url(forResource: "BayaanCoreData", withExtension: "bundle"),
           let dataBundle = Bundle(url: dataBundleURL),
           let root = dataBundle.resourceURL {
            candidates.append(root.appendingPathComponent("bayaan_core_data", isDirectory: true))
            candidates.append(root)
        }
        if let mainDataBundleURL = Bundle.main.url(forResource: "BayaanCoreData", withExtension: "bundle"),
           let dataBundle = Bundle(url: mainDataBundleURL),
           let root = dataBundle.resourceURL {
            candidates.append(root.appendingPathComponent("bayaan_core_data", isDirectory: true))
            candidates.append(root)
        }
        if let mainRoot = Bundle.main.resourceURL {
            candidates.append(mainRoot.appendingPathComponent("bayaan_core_data", isDirectory: true))
        }

        let fm = FileManager.default
        for url in candidates {
            let dbProbe = url.appendingPathComponent("databases/mushaf/digitalkhatt", isDirectory: true)
            if fm.fileExists(atPath: dbProbe.path) {
                engineLock.withLock { cachedAssetsDir = url }
                return url
            }
        }
        return nil
    }

    var isDataBundlePresent: Bool {
        assetsDirectoryURL() != nil
    }

    func ensureEngine() -> BayaanEngine? {
        if let existing = engineLock.withLock({ rustEngine }) {
            return existing
        }
        return engineInitQueue.sync {
            if let existing = engineLock.withLock({ rustEngine }) {
                return existing
            }
            guard let assetsDir = assetsDirectoryURL() else {
                return nil
            }

            let t0 = CFAbsoluteTimeGetCurrent()
            registerBundledFontsIfNeeded(assetsDir: assetsDir)

            do {
                let fm = FileManager.default
                let mainRes = Bundle.main.resourceURL
                let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first

                func firstExistingFile(_ candidates: [URL?]) -> String? {
                    for url in candidates {
                        if let u = url, fm.fileExists(atPath: u.path) { return u.path }
                    }
                    return nil
                }

                func firstExistingDir(_ candidates: [URL?], containing probe: String) -> String? {
                    for url in candidates {
                        if let u = url, fm.fileExists(atPath: u.appendingPathComponent(probe).path) {
                            return u.path
                        }
                    }
                    return nil
                }

                var cfg = defaultEngineConfig()
                cfg.initialLanguage = .en
                cfg.memoryTier = .standard4Gb
                cfg.mushafDir = assetsDir.appendingPathComponent("databases/mushaf").path
                cfg.searchDbPath = firstExistingFile([
                    assetsDir.appendingPathComponent("databases/quran-search-v1.db"),
                    mainRes?.appendingPathComponent("assets/assets/data/quran-search-v1.db"),
                ])
                cfg.irabDbPath = firstExistingFile([
                    mainRes?.appendingPathComponent("assets/assets/data/irab-v2.db"),
                    assetsDir.appendingPathComponent("databases/irab-v2.db"),
                ])
                cfg.wordStudyDir = firstExistingDir([
                    mainRes?.appendingPathComponent("assets/assets/data"),
                    assetsDir.appendingPathComponent("databases"),
                ], containing: "gharib-v1.db") ?? firstExistingDir([
                    mainRes?.appendingPathComponent("assets/assets/data"),
                    assetsDir.appendingPathComponent("databases"),
                ], containing: "ayah-themes.db")
                cfg.wbwBaseDbPath = firstExistingFile([
                    mainRes?.appendingPathComponent("assets/data/wbw/wbw-en.db"),
                    assetsDir.appendingPathComponent("databases/wbw-en.db"),
                    docs?.appendingPathComponent("SQLite/wbw-en.db"),
                ])
                if let docs {
                    let sqliteDir = docs.appendingPathComponent("SQLite", isDirectory: true)
                    try? fm.createDirectory(at: sqliteDir, withIntermediateDirectories: true)
                    cfg.userDbPath = sqliteDir.appendingPathComponent("bayaan_native_user.db").path
                }

                let created = try BayaanEngine(config: cfg)

                // Load bundled HarfBuzz fonts, QPC Tajweed JSON, QCF 1440 pages JSON, and live RN SQLite dir
                let fontsDir = assetsDir.appendingPathComponent("fonts").path
                let fontsCount = (try? created.loadMushafFonts(fontsDir: fontsDir)) ?? 0
                if let qpcPath = firstExistingFile([
                    assetsDir.appendingPathComponent("data/qpc-hafs-tajweed.json"),
                    assetsDir.appendingPathComponent("data/qpc-tajweed.json"),
                ]) {
                    try? created.loadQpcTajweedJson(path: qpcPath)
                }
                if let qcfPath = firstExistingFile([
                    assetsDir.appendingPathComponent("databases/mushaf/qcf/qcf-pages.json"),
                    mainRes?.appendingPathComponent("assets/data/mushaf/qcf/qcf-pages.json"),
                    Bundle.main.url(forResource: "qcf-pages", withExtension: "json"),
                ]) {
                    _ = try? created.loadQcfPagesJsonFile(path: qcfPath)
                }
                if let docs {
                    let sqliteDir = docs.appendingPathComponent("SQLite", isDirectory: true)
                    try? created.configureRnSqliteDir(sqliteDir: sqliteDir.path)
                }

                let hasMushaf = cfg.mushafDir != nil
                let hasSearch = cfg.searchDbPath != nil
                let elapsedMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
                NSLog(
                    "[BayaanCorePerf] Rust BayaanEngine initialized in %.1fms (fonts=%d, mushaf=%@, search=%@, irab=%@, study=%@, wbw=%@)",
                    elapsedMs,
                    Int(fontsCount),
                    hasMushaf ? "true" : "false",
                    hasSearch ? "true" : "false",
                    cfg.irabDbPath != nil ? "true" : "false",
                    cfg.wordStudyDir != nil ? "true" : "false",
                    cfg.wbwBaseDbPath != nil ? "true" : "false"
                )
                return engineLock.withLock {
                    self.rustEngine = created
                    self.loadedFontsCount = Int(fontsCount)
                    self.loadedMushaf = hasMushaf
                    self.loadedSearch = hasSearch
                    return created
                }
            } catch {
                NSLog("[BayaanCore] Failed to open Rust BayaanEngine at %@: %@", assetsDir.path, error.localizedDescription)
                return nil
            }
        }
    }

    /// Fast Mushaf-only warmup (never parses Search JSON on startup).
    func warmup() -> [String: Any] {
        let engine = ensureEngine()
        let stats = engineLock.withLock { (loadedFontsCount, loadedSearch, loadedMushaf) }
        return [
            "ready": engine != nil,
            "rustVersion": coreVersion(),
            "sqliteVersion": bundledSqliteVersion(),
            "fontsLoaded": stats.0,
            "hasSearch": stats.1,
            "hasMushaf": stats.2,
        ]
    }

    /// Pre-warms Rust `BayaanEngine`, CoreText fonts, AND shapes priority pages
    /// (e.g. Page 1 Al-Fatihah, Page 2, and `lastReadPage`) into the 16-page LRU
    /// cache on a background thread so opening the Mushaf hits RAM synchronously on Frame 0.
    func warmupMushaf(
        pages: [UInt16],
        script: MushafScript,
        rewayah: RewayahId,
        widthPx: Float,
        fontSizePx: Float,
        darkMode: Bool,
        tajweedEnabled: Bool
    ) -> [String: Any] {
        let t0 = CFAbsoluteTimeGetCurrent()
        let engine = ensureEngine()
        let stats = engineLock.withLock { (loadedFontsCount, loadedSearch, loadedMushaf) }
        var warmedPages: [Int] = []

        if engine != nil {
            // Pre-warm CoreText font descriptors for the active script + headers
            let scriptFont = Self.fontFilename(for: script)
            _ = ctFont(filename: scriptFont, size: CGFloat(max(12, fontSizePx)))
            _ = ctFont(filename: "quran-common.ttf", size: 100)
            _ = ctFont(filename: "surah-name-qcf.ttf", size: 28)

            let maxPage: UInt16 = (script == .indoPak) ? 610 : 604
            var seen = Set<UInt16>()
            for rawPage in pages {
                let p = max(1, min(maxPage, rawPage))
                guard seen.insert(p).inserted else { continue }
                if shapePageSync(
                    script: script,
                    rewayah: rewayah,
                    page: p,
                    widthPx: widthPx,
                    fontSizePx: fontSizePx,
                    darkMode: darkMode,
                    tajweedEnabled: tajweedEnabled
                ) != nil {
                    warmedPages.append(Int(p))
                }
            }
        }

        let elapsedMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        NSLog(
            "[BayaanCorePerf] warmupMushaf finished in %.1fms (pages=%@, w=%.1f, fs=%.1f)",
            elapsedMs,
            warmedPages.map(String.init).joined(separator: ","),
            widthPx,
            fontSizePx
        )

        return [
            "ready": engine != nil,
            "rustVersion": coreVersion(),
            "sqliteVersion": bundledSqliteVersion(),
            "fontsLoaded": stats.0,
            "hasSearch": stats.1,
            "hasMushaf": stats.2,
            "warmedPages": warmedPages,
            "elapsedMs": elapsedMs,
        ]
    }

    // MARK: - CoreText Font Registry & Cache

    private func registerBundledFontsIfNeeded(assetsDir: URL) {
        let already = fontLock.withLock { () -> Bool in
            if registeredFonts { return true }
            registeredFonts = true
            return false
        }
        if already { return }

        let fontsDir = assetsDir.appendingPathComponent("fonts", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: fontsDir,
            includingPropertiesForKeys: nil
        ) else { return }

        for url in files where ["otf", "ttf"].contains(url.pathExtension.lowercased()) {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    func ctFont(filename: String, size: CGFloat) -> CTFont? {
        let clampedSize = max(8.0, size)
        let key = "\(filename):\(Int((clampedSize * 10.0).rounded()))"
        if let cached = fontLock.withLock({ ctFontCache[key] }) {
            return cached
        }
        guard let assetsDir = assetsDirectoryURL() else { return nil }
        registerBundledFontsIfNeeded(assetsDir: assetsDir)
        let fontURL = assetsDir
            .appendingPathComponent("fonts", isDirectory: true)
            .appendingPathComponent(filename)

        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(fontURL as CFURL) as? [CTFontDescriptor],
              let firstDesc = descriptors.first
        else {
            return nil
        }
        let font = CTFontCreateWithFontDescriptor(firstDesc, clampedSize, nil)
        fontLock.withLock {
            if ctFontCache.count > 120 {
                ctFontCache.removeAll(keepingCapacity: true)
            }
            ctFontCache[key] = font
        }
        return font
    }

    // MARK: - HarfBuzz Shaping & 16-Page LRU Cache

    static func parseScript(_ raw: String?) -> MushafScript {
        switch (raw ?? "madani_1421").lowercased() {
        case "indopak", "dk_indopak", "indopak_15":
            return .indoPak
        case "madani_1405", "dk_v1", "v1", "digitalkhattv1":
            return .madani1405
        case "madani_1441":
            return .madani1441
        default:
            return .madani1421
        }
    }

    static func parseRewayah(_ raw: String?) -> RewayahId {
        switch (raw ?? "hafs").lowercased() {
        case "warsh", "warsh-an-nafi":
            return .warsh
        case "qalun", "qaloon", "qalon-an-nafi":
            return .qalun
        case "al-duri-abi-amr", "doori", "duri", "aldori-an-abi-amr":
            return .duri
        case "al-susi", "soosi", "susi", "assosi-an-abi-amr":
            return .susi
        case "shubah", "shouba", "shuba", "shubah-an-assem":
            return .shubah
        case "al-bazzi", "bazzi", "albizi-an-ibn-katheer":
            return .bazzi
        case "qunbul", "qumbul", "qunbol-an-ibn-katheer":
            return .qunbul
        default:
            return .hafs
        }
    }

    static func fontFilename(for script: MushafScript) -> String {
        switch script {
        case .indoPak:
            return "DigitalKhattIndoPak.otf"
        case .madani1405:
            return "DigitalKhattQuranicV1.otf"
        default:
            return "DigitalKhattFont.otf"
        }
    }

    func makeCacheKey(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16,
        widthPx: Float,
        fontSizePx: Float,
        darkMode: Bool,
        tajweedEnabled: Bool
    ) -> BayaanShapeCacheKey {
        BayaanShapeCacheKey(
            script: script,
            rewayah: rewayah,
            page: page,
            widthBucket: Int(widthPx.rounded()),
            fontSizeBucket: Int((fontSizePx * 4.0).rounded()),
            darkMode: darkMode,
            tajweedEnabled: tajweedEnabled
        )
    }

    func cachedShapedPage(for key: BayaanShapeCacheKey) -> FfiShapedPage? {
        cacheLock.withLock {
            guard let hit = shapedCache[key] else { return nil }
            if let idx = shapedLRUOrder.firstIndex(of: key) {
                shapedLRUOrder.remove(at: idx)
            }
            shapedLRUOrder.append(key)
            return hit
        }
    }

    private func storeShapedPage(_ page: FfiShapedPage, for key: BayaanShapeCacheKey) {
        cacheLock.withLock {
            shapedCache[key] = page
            if let idx = shapedLRUOrder.firstIndex(of: key) {
                shapedLRUOrder.remove(at: idx)
            }
            shapedLRUOrder.append(key)
            while shapedLRUOrder.count > maxCachedPages {
                let oldest = shapedLRUOrder.removeFirst()
                shapedCache.removeValue(forKey: oldest)
            }
        }
    }

    func shapePageSync(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16,
        widthPx: Float,
        fontSizePx: Float,
        darkMode: Bool,
        tajweedEnabled: Bool
    ) -> FfiShapedPage? {
        let key = makeCacheKey(
            script: script,
            rewayah: rewayah,
            page: page,
            widthPx: widthPx,
            fontSizePx: fontSizePx,
            darkMode: darkMode,
            tajweedEnabled: tajweedEnabled
        )
        if let hit = cachedShapedPage(for: key) {
            return hit
        }
        guard let engine = ensureEngine() else { return nil }
        do {
            let shaped = try engine.shapeMushafPageForRewayah(
                script: script,
                rewayah: rewayah,
                page: page,
                widthPx: max(80, widthPx),
                fontSizePx: max(10, fontSizePx),
                darkMode: darkMode,
                tajweedEnabled: tajweedEnabled
            )
            storeShapedPage(shaped, for: key)
            return shaped
        } catch {
            NSLog("[BayaanCore] shapeMushafPageForRewayah failed (page %d): %@", Int(page), error.localizedDescription)
            return nil
        }
    }

    func shapePageAsync(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16,
        widthPx: Float,
        fontSizePx: Float,
        darkMode: Bool,
        tajweedEnabled: Bool,
        completion: @escaping (FfiShapedPage?) -> Void
    ) {
        let key = makeCacheKey(
            script: script,
            rewayah: rewayah,
            page: page,
            widthPx: widthPx,
            fontSizePx: fontSizePx,
            darkMode: darkMode,
            tajweedEnabled: tajweedEnabled
        )
        if let hit = cachedShapedPage(for: key) {
            completion(hit)
            prefetchNeighbors(
                around: page,
                script: script,
                rewayah: rewayah,
                widthPx: widthPx,
                fontSizePx: fontSizePx,
                darkMode: darkMode,
                tajweedEnabled: tajweedEnabled
            )
            return
        }

        shapeQueue.async { [weak self] in
            guard let self else { return }
            let shaped = self.shapePageSync(
                script: script,
                rewayah: rewayah,
                page: page,
                widthPx: widthPx,
                fontSizePx: fontSizePx,
                darkMode: darkMode,
                tajweedEnabled: tajweedEnabled
            )
            DispatchQueue.main.async {
                completion(shaped)
            }
            self.prefetchNeighbors(
                around: page,
                script: script,
                rewayah: rewayah,
                widthPx: widthPx,
                fontSizePx: fontSizePx,
                darkMode: darkMode,
                tajweedEnabled: tajweedEnabled
            )
        }
    }

    func prefetchNeighbors(
        around page: UInt16,
        script: MushafScript,
        rewayah: RewayahId,
        widthPx: Float,
        fontSizePx: Float,
        darkMode: Bool,
        tajweedEnabled: Bool
    ) {
        let maxPage: Int = (script == .indoPak) ? 610 : 604
        let deltas = [1, -1, 2, -2]
        for delta in deltas {
            let candidate = Int(page) + delta
            guard candidate >= 1, candidate <= maxPage else { continue }
            let p = UInt16(candidate)
            let key = makeCacheKey(
                script: script,
                rewayah: rewayah,
                page: p,
                widthPx: widthPx,
                fontSizePx: fontSizePx,
                darkMode: darkMode,
                tajweedEnabled: tajweedEnabled
            )
            if cachedShapedPage(for: key) != nil { continue }
            prefetchQueue.async { [weak self] in
                _ = self?.shapePageSync(
                    script: script,
                    rewayah: rewayah,
                    page: p,
                    widthPx: widthPx,
                    fontSizePx: fontSizePx,
                    darkMode: darkMode,
                    tajweedEnabled: tajweedEnabled
                )
            }
        }
    }

    // MARK: - Page Verse Range Lookup (for Tilawa Follow-Along)

    func pageVerseBounds(
        pageNumber: UInt16,
        script: MushafScript,
        rewayah: RewayahId
    ) -> (fromSurah: UInt16, fromAyah: UInt16, toSurah: UInt16, toAyah: UInt16)? {
        guard let engine = ensureEngine(),
              let layout = try? engine.loadPage(script: script, rewayah: rewayah, pageNumber: pageNumber)
        else {
            return nil
        }

        var first: VerseKey?
        var last: VerseKey?
        for line in layout.lines {
            for word in line.words {
                if first == nil {
                    first = word.verseKey
                }
                last = word.verseKey
            }
        }
        guard let f = first, let l = last else { return nil }
        return (f.surah, f.ayah, l.surah, l.ayah)
    }

    // MARK: - Structured Native Rust Quran Search + Root/Lemma Index (100% Rust `bayaan-db`)

    /// Loads the full roots table directly from compiled Rust `SearchDb::all_roots`.
    func getQuranRootsAsync(completion: @escaping ([[String: Any]]) -> Void) {
        if let cached = searchDbLock.withLock({ cachedRoots }) {
            completion(cached)
            return
        }
        searchQueue.async { [weak self] in
            guard let self else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            let t0 = CFAbsoluteTimeGetCurrent()
            let engine = self.ensureEngine()
            let rows: [[String: Any]] = self.searchDbLock.withLock {
                if let cached = self.cachedRoots { return cached }
                guard let engine, let roots = try? engine.searchAllRoots() else { return [] }
                let mapped: [[String: Any]] = roots.map { r in
                    [
                        "id": Int(r.id),
                        "root": r.root,
                        "words": Int(r.words),
                        "ayahs": Int(r.ayahs),
                    ]
                }
                self.cachedRoots = mapped
                return mapped
            }
            let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            NSLog("[BayaanCorePerf] Rust getQuranRoots loaded %d roots in %.2fms", rows.count, ms)
            DispatchQueue.main.async { completion(rows) }
        }
    }

    /// Queries lemmas + encoded postings for a root directly from compiled Rust `SearchDb`.
    func searchQuranRootLemmasAsync(
        rootId: Int,
        completion: @escaping ([[String: Any]]) -> Void
    ) {
        searchQueue.async { [weak self] in
            guard let self else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            let t0 = CFAbsoluteTimeGetCurrent()
            guard let engine = self.ensureEngine(),
                  let lemmas = try? engine.searchRootLemmas(rootId: UInt32(max(0, rootId)))
            else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            let rows: [[String: Any]] = lemmas.map { l in
                [
                    "id": Int(l.id),
                    "rootId": Int(l.rootId),
                    "lemma": l.lemma ?? NSNull(),
                    "words": Int(l.words),
                    "ayahs": Int(l.ayahs),
                    "postings": l.postings,
                ]
            }
            let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            NSLog("[BayaanCorePerf] Rust searchQuranRoot(id=%d) %.2fms lemmas=%d", rootId, ms, rows.count)
            DispatchQueue.main.async { completion(rows) }
        }
    }

    /// Executes full Arabic Quran text search in compiled Rust (`bayaan-db`) returning exact
    /// `QuranTextResult`-compatible hits with 1-based Digital Khatt matched word spans.
    func searchQuranTextStructuredAsync(
        query: String,
        limit: Int,
        completion: @escaping ([String: Any]) -> Void
    ) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion([
                "kind": "phrase",
                "hits": [],
                "ayahCount": 0,
                "occurrenceCount": 0,
                "elapsedMs": 0.0,
            ])
            return
        }
        let clampedLimit = UInt32(max(1, min(limit, 6236)))
        searchQueue.async { [weak self] in
            guard let self, let engine = self.ensureEngine() else {
                DispatchQueue.main.async {
                    completion([
                        "kind": "phrase",
                        "hits": [],
                        "ayahCount": 0,
                        "occurrenceCount": 0,
                        "elapsedMs": 0.0,
                    ])
                }
                return
            }
            let t0 = CFAbsoluteTimeGetCurrent()
            let rustHits = (try? engine.searchQuranText(text: trimmed, limit: clampedLimit, offset: 0)) ?? []
            let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0

            let wordTokens = trimmed.split(whereSeparator: { $0.isWhitespace })
            let isMultiToken = wordTokens.count >= 2
            var maxMatchLen = 1
            var occurrenceCount = 0
            var jsHits: [[String: Any]] = []
            jsHits.reserveCapacity(rustHits.count)

            for hit in rustHits {
                var spans: [[String: Int]] = []
                spans.reserveCapacity(hit.matches.count)
                for m in hit.matches {
                    let len = max(1, Int(m.length))
                    if len > maxMatchLen { maxMatchLen = len }
                    spans.append([
                        "position": Int(m.position),
                        "length": len,
                    ])
                }
                occurrenceCount += spans.count
                jsHits.append([
                    "verseIndex": Int(hit.verseIndex),
                    "verseKey": "\(hit.verseKey.surah):\(hit.verseKey.ayah)",
                    "score": Int(hit.score),
                    "matches": spans,
                ])
            }

            let kind = (isMultiToken && maxMatchLen == 1 && !jsHits.isEmpty) ? "allWords" : "phrase"
            NSLog("[BayaanCorePerf] Rust QuranSearchText('%@') %.2fms hits=%d kind=%@", trimmed, ms, jsHits.count, kind)
            let payload: [String: Any] = [
                "kind": kind,
                "hits": jsHits,
                "ayahCount": jsHits.count,
                "occurrenceCount": occurrenceCount,
                "elapsedMs": ms,
            ]
            DispatchQueue.main.async { completion(payload) }
        }
    }

    // MARK: - Hybrid 0.2ms Rust Arabic + Fast Native English Quran Search

    private func ensureVerseTextIndexLoaded() {
        let already = verseLock.withLock { verseMapLoaded }
        if already { return }
        guard let assetsDir = assetsDirectoryURL() else { return }

        let quranURL = assetsDir.appendingPathComponent("data/quran.json")
        let saheehURL = assetsDir.appendingPathComponent("data/saheeh.json")

        var arMap: [String: String] = [:]
        var enMap: [String: String] = [:]
        var orderedKeys: [(id: Int, surah: Int, ayah: Int, key: String)] = []

        if let data = try? Data(contentsOf: quranURL),
           let raw = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] {
            arMap.reserveCapacity(raw.count)
            orderedKeys.reserveCapacity(raw.count)
            for (_, entry) in raw {
                guard let key = entry["verse_key"] as? String,
                      let text = entry["text"] as? String,
                      let surah = entry["surah_number"] as? Int,
                      let ayah = entry["ayah_number"] as? Int
                else { continue }
                let id = (entry["id"] as? Int) ?? (surah * 1000 + ayah)
                arMap[key] = text
                orderedKeys.append((id, surah, ayah, key))
            }
        }

        if let data = try? Data(contentsOf: saheehURL),
           let raw = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] {
            enMap.reserveCapacity(raw.count)
            for (key, entry) in raw {
                if let rawText = entry["t"] as? String {
                    enMap[key] = Self.stripHtmlFootnotes(rawText)
                }
            }
        }

        orderedKeys.sort { $0.id < $1.id }
        var records: [BayaanVerseSearchRecord] = []
        records.reserveCapacity(orderedKeys.count)
        for item in orderedKeys {
            let ar = arMap[item.key] ?? ""
            let en = enMap[item.key] ?? ""
            records.append(BayaanVerseSearchRecord(
                verseKey: item.key,
                surah: item.surah,
                ayah: item.ayah,
                arabicText: ar,
                translationText: en,
                normalizedTranslation: en.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            ))
        }

        verseLock.withLock {
            guard !verseMapLoaded else { return }
            arabicByVerseKey = arMap
            translationByVerseKey = enMap
            searchRecords = records
            verseMapLoaded = true
        }
    }

    private static func stripHtmlFootnotes(_ html: String) -> String {
        guard html.contains("<") else { return html }
        var output = ""
        output.reserveCapacity(html.count)
        var i = html.startIndex
        while i < html.endIndex {
            if html[i] == "<" {
                let remaining = html[i...]
                if remaining.hasPrefix("<sup") {
                    if let closeRange = html.range(of: "</sup>", range: i..<html.endIndex) {
                        i = closeRange.upperBound
                        continue
                    }
                }
                if let gt = html[i...].firstIndex(of: ">") {
                    i = html.index(after: gt)
                    continue
                }
            }
            output.append(html[i])
            i = html.index(after: i)
        }
        return output
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func containsArabic(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x0600...0x06FF).contains(v) || (0x0750...0x077F).contains(v) || (0x08A0...0x08FF).contains(v) {
                return true
            }
        }
        return false
    }

    func searchQuranAsync(
        query: String,
        limit: Int,
        offset: Int,
        completion: @escaping ([[String: Any]]) -> Void
    ) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            completion([])
            return
        }

        searchQueue.async { [weak self] in
            guard let self else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            let engine = self.ensureEngine()
            self.ensureVerseTextIndexLoaded()

            let clampedLimit = max(1, min(limit, 80))
            let clampedOffset = max(0, offset)
            var results: [[String: Any]] = []

            if Self.containsArabic(trimmed), let engine {
                if let hits = try? engine.searchQuranText(
                    text: trimmed,
                    limit: UInt32(clampedLimit),
                    offset: UInt32(clampedOffset)
                ) {
                    let (arMap, enMap) = self.verseLock.withLock { (self.arabicByVerseKey, self.translationByVerseKey) }
                    results.reserveCapacity(hits.count)
                    for hit in hits {
                        let vk = hit.verseKey
                        let keyStr = "\(vk.surah):\(vk.ayah)"
                        let page = (try? engine.pageForVerse(script: .madani1421, verseKey: vk)) ?? 1
                        let ar = arMap[keyStr] ?? hit.snippet ?? ""
                        let en = enMap[keyStr] ?? ""
                        results.append([
                            "verseKey": keyStr,
                            "surah": Int(vk.surah),
                            "ayah": Int(vk.ayah),
                            "pageNumber": Int(page),
                            "arabicText": ar,
                            "translationText": en,
                            "score": Int(hit.score),
                            "matchType": "arabic",
                        ])
                    }
                }
            } else {
                // Fast native English translation search over pre-folded Saheeh International corpus (<3ms)
                let foldedQuery = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                let tokens = foldedQuery.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
                if !tokens.isEmpty {
                    let records = self.verseLock.withLock { self.searchRecords }
                    var scored: [(record: BayaanVerseSearchRecord, score: Int)] = []
                    scored.reserveCapacity(64)

                    for rec in records {
                        let hay = rec.normalizedTranslation
                        if hay.isEmpty { continue }
                        if hay.contains(foldedQuery) {
                            scored.append((rec, 1000 - min(hay.count, 400)))
                            continue
                        }
                        if tokens.count > 1 {
                            var allFound = true
                            for tok in tokens {
                                if !hay.contains(tok) {
                                    allFound = false
                                    break
                                }
                            }
                            if allFound {
                                scored.append((rec, 500 - min(hay.count, 300)))
                            }
                        }
                    }

                    scored.sort { $0.score > $1.score }
                    let slice = scored.dropFirst(clampedOffset).prefix(clampedLimit)
                    results.reserveCapacity(slice.count)
                    for item in slice {
                        let vk = VerseKey(surah: UInt16(item.record.surah), ayah: UInt16(item.record.ayah))
                        let page = (try? engine?.pageForVerse(script: .madani1421, verseKey: vk)) ?? 1
                        results.append([
                            "verseKey": item.record.verseKey,
                            "surah": item.record.surah,
                            "ayah": item.record.ayah,
                            "pageNumber": Int(page),
                            "arabicText": item.record.arabicText,
                            "translationText": item.record.translationText,
                            "score": item.score,
                            "matchType": "translation",
                        ])
                    }
                }
            }

            DispatchQueue.main.async {
                completion(results)
            }
        }
    }

    func parseNavigationAsync(
        input: String,
        scriptRaw: String?,
        completion: @escaping ([String: Any]?) -> Void
    ) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion(nil)
            return
        }
        let script = Self.parseScript(scriptRaw)
        searchQueue.async { [weak self] in
            guard let self, let engine = self.ensureEngine(),
                  let cmd = engine.parseNavigationCommand(input: trimmed, script: script)
            else {
                DispatchQueue.main.async { completion(nil) }
                return
            }

            var payload: [String: Any]?
            switch cmd {
            case let .verse(vk):
                let page = (try? engine.pageForVerse(script: script, verseKey: vk)) ?? 1
                payload = [
                    "kind": "verse",
                    "surah": Int(vk.surah),
                    "ayah": Int(vk.ayah),
                    "verseKey": "\(vk.surah):\(vk.ayah)",
                    "pageNumber": Int(page),
                ]
            case let .page(p):
                payload = [
                    "kind": "page",
                    "pageNumber": Int(p),
                ]
            case let .surah(s):
                let page = (try? engine.pageForVerse(script: script, verseKey: VerseKey(surah: s, ayah: 1))) ?? 1
                payload = [
                    "kind": "surah",
                    "surah": Int(s),
                    "pageNumber": Int(page),
                ]
            case let .juz(j):
                let page = (try? engine.pageForJuz(juz: j, script: script)) ?? 1
                payload = [
                    "kind": "juz",
                    "juz": Int(j),
                    "pageNumber": Int(page),
                ]
            case let .hizb(h):
                let approxJuz = max(1, min(30, UInt8((Int(h) + 1) / 2)))
                let page = (try? engine.pageForJuz(juz: approxJuz, script: script)) ?? 1
                payload = [
                    "kind": "hizb",
                    "hizb": Int(h),
                    "pageNumber": Int(page),
                ]
            case .ayahInCurrentSurah:
                payload = nil
            }

            DispatchQueue.main.async {
                completion(payload)
            }
        }
    }
}
