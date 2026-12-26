import BayaanCoreModels
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import SwiftUI

#if os(iOS)
import UIKit
public typealias BayaanPlatformImage = UIImage
#elseif os(macOS)
import AppKit
public typealias BayaanPlatformImage = NSImage
#endif

/// Central native asset resolver for bundled & extracted `bayaan_data/` resources:
/// - Registers all bundled UI & Mushaf fonts (`Manrope`, `IBMPlexSansArabic`, `DigitalKhatt*`,
///   `quran-common`, `surah-name-qcf`, `surah-name-v4`, `surah_names`) via CoreText before frame 1.
/// - Indexes all 241 real reciter portraits (`bayaan_data/reciter-images/`) for instant 0ms lookup.
/// - Resolves Adhkar artwork (`bayaan_data/adhkar-images/`) and 7 ambient MP3s (`bayaan_data/audio/ambient/`).
/// - Caches `CTFont` instances directly from `.otf`/`.ttf` files for pixel-identical HarfBuzz glyph drawing.
public final class BayaanAssetResolver: @unchecked Sendable {
    public static let shared = BayaanAssetResolver()

    private let lock = NSLock()
    private var hasScannedDefaultRoots = false
    private var scannedFontRootPaths: Set<String> = []
    private var scannedReciterRootPaths: Set<String> = []
    private var scannedAdhkarRootPaths: Set<String> = []
    private var registeredFontPaths: Set<String> = []
    private var rootDirs: [URL] = []
    private var reciterImageIndex: [String: URL] = [:]
    /// Portrait keys by catalogue reciter id and by Arabic name, which no file is named after.
    private var reciterPortraitAliases: [String: String] = [:]
    private var adhkarImageIndex: [String: URL] = [:]
    private var fontFileIndex: [String: URL] = [:]
    private var cgFontCache: [String: CGFont] = [:]
    private var imageCache = NSCache<NSString, BayaanPlatformImage>()

    init() {
        imageCache.countLimit = 260
        imageCache.totalCostLimit = 24 * 1024 * 1024 // 24 MB decoded image bitmap ceiling
    }

    /// Purges in-memory decoded portrait and Adhkar bitmap caches under iOS memory pressure.
    public func clearMemoryCaches() {
        imageCache.removeAllObjects()
    }

    /// Scans any newly discovered `Bundle.main/bayaan_data`, Application Support `bayaan_data`,
    /// and optional `additionalRoot` directories exactly once per unique path, registers only
    /// unregistered bundled fonts into CoreText, and indexes reciter/adhkar assets.
    public func registerAllAssets(additionalRoot: URL? = nil) {
        let fm = FileManager.default
        var candidateRoots: [URL] = []
        if let additionalRoot, fm.fileExists(atPath: additionalRoot.path) {
            candidateRoots.append(additionalRoot.standardizedFileURL)
        }
        if let bundleRes = Bundle.main.resourceURL?.appendingPathComponent("bayaan_data", isDirectory: true),
           fm.fileExists(atPath: bundleRes.path) {
            candidateRoots.append(bundleRes.standardizedFileURL)
        }
        if let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let extracted = appSupport
                .appendingPathComponent("Bayaan", isDirectory: true)
                .appendingPathComponent("bayaan_data", isDirectory: true)
            if fm.fileExists(atPath: extracted.path) {
                candidateRoots.append(extracted.standardizedFileURL)
            }
        }

        // Deduplicate while preserving priority order (additionalRoot > Bundle > App Support).
        var uniqueRoots: [URL] = []
        var seen: Set<String> = []
        for root in candidateRoots {
            let path = root.path
            if seen.insert(path).inserted {
                uniqueRoots.append(root)
            }
        }

        lock.lock()
        hasScannedDefaultRoots = true
        for root in uniqueRoots where !rootDirs.contains(where: { $0.path == root.path }) {
            rootDirs.append(root)
        }
        let unscannedFontRoots = uniqueRoots.filter { !scannedFontRootPaths.contains($0.path) }
        for root in unscannedFontRoots {
            scannedFontRootPaths.insert(root.path)
        }
        if !unscannedFontRoots.isEmpty {
            indexFontsLocked(unscannedFontRoots)
        }
        let fontsToRegister = fontFileIndex.values.filter { !registeredFontPaths.contains($0.standardizedFileURL.path) }
        for url in fontsToRegister {
            registeredFontPaths.insert(url.standardizedFileURL.path)
        }
        let hasPendingMediaScan = uniqueRoots.contains {
            !scannedReciterRootPaths.contains($0.path) || !scannedAdhkarRootPaths.contains($0.path)
        }
        lock.unlock()

        // Synchronously register compact UI fonts needed on Frame 1 (`Manrope`, `IBMPlexSansArabic`,
        // `surah_names.ttf`); register heavy Mushaf/QCF/secondary fonts (~12.4 MB) and scan
        // non-critical `reciter-images/` & `adhkar-images/` directories off-main-thread on `.utility` QoS
        // so cold-launch Frame 1 never blocks on 241+ filesystem/string operations.
        var criticalFonts: [URL] = []
        var deferredFonts: [URL] = []
        for url in fontsToRegister {
            let lower = url.lastPathComponent.lowercased()
            if lower.hasPrefix("manrope-")
                || lower.hasPrefix("ibmplexsansarabic-")
                || lower == "surah_names.ttf"
            {
                criticalFonts.append(url)
            } else {
                deferredFonts.append(url)
            }
        }

        for url in criticalFonts {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        if !deferredFonts.isEmpty || hasPendingMediaScan {
            let fontsToDefer = deferredFonts
            DispatchQueue.global(qos: .utility).async { [weak self] in
                for url in fontsToDefer {
                    CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                }
                if hasPendingMediaScan {
                    self?.ensureReciterImagesIndexed()
                    self?.ensureAdhkarImagesIndexed()
                }
            }
        }
    }

    private func ensureDefaultRootsRegistered() {
        lock.lock()
        let initialized = hasScannedDefaultRoots
        lock.unlock()
        if !initialized {
            registerAllAssets(additionalRoot: nil)
        }
    }

    private func indexFontsLocked(_ roots: [URL]) {
        let fm = FileManager.default
        for root in roots {
            let fontsDir = root.appendingPathComponent("fonts", isDirectory: true)
            if let files = try? fm.contentsOfDirectory(at: fontsDir, includingPropertiesForKeys: nil) {
                for url in files {
                    let ext = url.pathExtension.lowercased()
                    guard ext == "ttf" || ext == "otf" else { continue }
                    let key = url.lastPathComponent.lowercased()
                    if fontFileIndex[key] == nil {
                        fontFileIndex[key] = url
                    }
                }
            }
        }
    }

    private func ensureReciterImagesIndexed() {
        lock.lock()
        let pendingRoots = rootDirs.filter { !scannedReciterRootPaths.contains($0.path) }
        lock.unlock()
        guard !pendingRoots.isEmpty else { return }

        let fm = FileManager.default
        var discovered: [(String, URL)] = []
        for root in pendingRoots {
            let recitersDir = root.appendingPathComponent("reciter-images", isDirectory: true)
            if let files = try? fm.contentsOfDirectory(at: recitersDir, includingPropertiesForKeys: nil) {
                for url in files {
                    let stem = url.deletingPathExtension().lastPathComponent
                    discovered.append((Self.normalizeKey(stem), url))
                    discovered.append((stem.lowercased(), url))
                }
            }
        }

        lock.lock()
        for (key, url) in discovered where reciterImageIndex[key] == nil {
            reciterImageIndex[key] = url
        }
        for root in pendingRoots {
            scannedReciterRootPaths.insert(root.path)
        }
        lock.unlock()
    }

    private func ensureAdhkarImagesIndexed() {
        lock.lock()
        let pendingRoots = rootDirs.filter { !scannedAdhkarRootPaths.contains($0.path) }
        lock.unlock()
        guard !pendingRoots.isEmpty else { return }

        let fm = FileManager.default
        var discovered: [(String, URL)] = []
        for root in pendingRoots {
            let adhkarDir = root.appendingPathComponent("adhkar-images", isDirectory: true)
            if let files = try? fm.contentsOfDirectory(at: adhkarDir, includingPropertiesForKeys: nil) {
                for url in files {
                    let stem = url.deletingPathExtension().lastPathComponent.lowercased()
                    discovered.append((stem, url))
                }
            }
        }

        lock.lock()
        for (key, url) in discovered where adhkarImageIndex[key] == nil {
            adhkarImageIndex[key] = url
        }
        for root in pendingRoots {
            scannedAdhkarRootPaths.insert(root.path)
        }
        lock.unlock()
    }

    private static func estimatedBitmapCost(_ image: BayaanPlatformImage, fallbackPixelSize: Int) -> Int {
        #if os(iOS)
        if let cg = image.cgImage {
            return max(1, cg.bytesPerRow * cg.height)
        }
        #elseif os(macOS)
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return max(1, cg.bytesPerRow * cg.height)
        }
        #endif
        return max(1, fallbackPixelSize * fallbackPixelSize * 4)
    }

    public static func normalizeKey(_ raw: String) -> String {
        raw.lowercased()
            .replacingOccurrences(of: "_", with: "-")
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: "--", with: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: "- "))
    }

    /// Catalogue names whose key is not the photo's file name (`utils/reciterImageKey.ts`).
    private static let renamedReciterPortraits: [String: String] = [
        "mahmood-alsheimy": "mahmoud-el-sheimy",
    ]

    private static func portraitKey(_ name: String) -> String {
        let key = normalizeKey(name)
        return renamedReciterPortraits[key] ?? key
    }

    /// Lets portraits be found by a catalogue reciter's id or Arabic name. Players only know the
    /// name on screen, while the photos are named in English. Call again when the catalogue changes.
    public func registerReciters(_ reciters: [CatalogReciter]) {
        var aliases: [String: String] = [:]
        for reciter in reciters {
            let portrait = Self.portraitKey(reciter.name)
            for alias in [reciter.id, reciter.nameArabic ?? ""] {
                let key = Self.normalizeKey(alias)
                if !key.isEmpty {
                    aliases[key] = portrait
                }
            }
        }
        lock.withLock {
            reciterPortraitAliases.merge(aliases) { _, new in new }
        }
    }

    /// Resolves the on-disk URL for a bundled font file (e.g. `"DigitalKhattFont.otf"`).
    public func fontURL(filename: String) -> URL? {
        ensureDefaultRootsRegistered()
        lock.lock()
        let url = fontFileIndex[filename.lowercased()]
        lock.unlock()
        return url
    }

    /// Loads (and caches) a `CGFont` directly from disk so `CTFontDrawGlyphs` uses the exact
    /// glyph IDs produced by Rust `rustybuzz` (100% immune to font-family name ambiguity).
    public func cgFont(filename: String) -> CGFont? {
        ensureDefaultRootsRegistered()
        let key = filename.lowercased()
        lock.lock()
        if let cached = cgFontCache[key] {
            lock.unlock()
            return cached
        }
        let url = fontFileIndex[key]
        lock.unlock()

        guard let url,
              let provider = CGDataProvider(url: url as CFURL),
              let font = CGFont(provider)
        else {
            return nil
        }

        lock.lock()
        cgFontCache[key] = font
        lock.unlock()
        return font
    }

    /// Creates a `CTFont` at `size` directly from a bundled `.otf`/`.ttf` file.
    public func ctFont(filename: String, size: CGFloat) -> CTFont? {
        guard let cg = cgFont(filename: filename) else { return nil }
        return CTFontCreateWithGraphicsFont(cg, size, nil, nil)
    }

    /// Decodes a hardware-downsampled thumbnail using `ImageIO` so large JPEGs/PNGs never
    /// allocate multi-megapixel bitmaps or stall scroll performance.
    private static func decodeThumbnail(at url: URL, maxPixelSize: Int) -> BayaanPlatformImage? {
        let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOpts as CFDictionary) else {
            return nil
        }
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary) else {
            return nil
        }
        #if os(iOS)
        return UIImage(cgImage: cg)
        #elseif os(macOS)
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        #endif
    }

    /// Resolves the on-disk portrait URL without decoding image bytes. Matches whole names only
    /// (`utils/reciterImageLookup.ts`), so a custom reciter never gets someone else's photo.
    public func reciterPortraitURL(slug: String? = nil, id: String? = nil, name: String? = nil) -> URL? {
        ensureDefaultRootsRegistered()
        ensureReciterImagesIndexed()
        let candidates = [slug, id, name]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .flatMap { [$0.lowercased(), Self.portraitKey($0)] }

        lock.lock()
        defer { lock.unlock() }
        for cand in candidates {
            if let url = reciterImageIndex[cand] {
                return url
            }
            if let portrait = reciterPortraitAliases[cand], let url = reciterImageIndex[portrait] {
                return url
            }
        }
        return nil
    }

    /// Instant O(1) memory-cache check for a reciter portrait (never hits disk on main thread).
    public func cachedReciterPortrait(slug: String? = nil, id: String? = nil, name: String? = nil, maxPixelSize: Int = 360) -> BayaanPlatformImage? {
        guard let url = reciterPortraitURL(slug: slug, id: id, name: name) else { return nil }
        let cacheKey = "\(url.path)#\(maxPixelSize)" as NSString
        return imageCache.object(forKey: cacheKey)
    }

    /// Decodes a downsampled reciter portrait asynchronously off the main thread.
    public func loadReciterPortraitAsync(slug: String? = nil, id: String? = nil, name: String? = nil, maxPixelSize: Int = 360) async -> BayaanPlatformImage? {
        guard let url = reciterPortraitURL(slug: slug, id: id, name: name) else { return nil }
        let cacheKey = "\(url.path)#\(maxPixelSize)" as NSString
        if let cached = imageCache.object(forKey: cacheKey) {
            return cached
        }
        return await Task.detached(priority: .userInitiated) { [weak self] in
            guard let img = Self.decodeThumbnail(at: url, maxPixelSize: maxPixelSize) else {
                return nil
            }
            let cost = Self.estimatedBitmapCost(img, fallbackPixelSize: maxPixelSize)
            self?.imageCache.setObject(img, forKey: cacheKey, cost: cost)
            return img
        }.value
    }

    /// Resolves the bundled real portrait image for a reciter (downsampled & cached).
    public func reciterPortraitImage(slug: String? = nil, id: String? = nil, name: String? = nil, maxPixelSize: Int = 360) -> BayaanPlatformImage? {
        guard let url = reciterPortraitURL(slug: slug, id: id, name: name) else { return nil }
        let cacheKey = "\(url.path)#\(maxPixelSize)" as NSString
        if let cached = imageCache.object(forKey: cacheKey) {
            return cached
        }
        guard let img = Self.decodeThumbnail(at: url, maxPixelSize: maxPixelSize) else { return nil }
        let cost = Self.estimatedBitmapCost(img, fallbackPixelSize: maxPixelSize)
        imageCache.setObject(img, forKey: cacheKey, cost: cost)
        return img
    }

    private func adhkarImageURL(named stem: String) -> URL? {
        ensureDefaultRootsRegistered()
        ensureAdhkarImagesIndexed()
        let key = stem.lowercased()
        return lock.withLock {
            adhkarImageIndex[key] ?? adhkarImageIndex[Self.normalizeKey(stem)]
        }
    }

    /// The list's dark illustration as a file, for the lock screen artwork.
    public func adhkarImageFileURL(superId: String) -> URL? {
        adhkarImageURL(named: "\(superId)-dark")
    }

    /// Resolves a bundled Adhkar artwork image by filename stem (downsampled & cached).
    public func adhkarImage(named stem: String, maxPixelSize: Int = 420) -> BayaanPlatformImage? {
        guard let url = adhkarImageURL(named: stem) else { return nil }
        let cacheKey = "\(url.path)#\(maxPixelSize)" as NSString
        if let cached = imageCache.object(forKey: cacheKey) {
            return cached
        }
        guard let img = Self.decodeThumbnail(at: url, maxPixelSize: maxPixelSize) else { return nil }
        let cost = Self.estimatedBitmapCost(img, fallbackPixelSize: maxPixelSize)
        imageCache.setObject(img, forKey: cacheKey, cost: cost)
        return img
    }

    public func loadAdhkarImageAsync(named stem: String, maxPixelSize: Int = 420) async -> BayaanPlatformImage? {
        guard let url = adhkarImageURL(named: stem) else { return nil }
        let cacheKey = "\(url.path)#\(maxPixelSize)" as NSString
        if let cached = imageCache.object(forKey: cacheKey) {
            return cached
        }
        return await Task.detached(priority: .userInitiated) { [weak self] in
            guard let img = Self.decodeThumbnail(at: url, maxPixelSize: maxPixelSize) else {
                return nil
            }
            let cost = Self.estimatedBitmapCost(img, fallbackPixelSize: maxPixelSize)
            self?.imageCache.setObject(img, forKey: cacheKey, cost: cost)
            return img
        }.value
    }

    /// Resolves the local file URL for one of the 7 bundled ambient MP3 tracks.
    public func ambientAudioURL(trackName: String) -> URL? {
        ensureDefaultRootsRegistered()
        let file = trackName.lowercased().hasSuffix(".mp3") ? trackName.lowercased() : "\(trackName.lowercased()).mp3"
        lock.lock()
        let roots = rootDirs
        lock.unlock()
        for root in roots {
            let candidate = root
                .appendingPathComponent("audio", isDirectory: true)
                .appendingPathComponent("ambient", isDirectory: true)
                .appendingPathComponent(file)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    /// Resolves a file inside `bayaan_data/data/` (e.g. `"qpc-hafs-tajweed.json"`).
    public func dataFileURL(filename: String) -> URL? {
        ensureDefaultRootsRegistered()
        lock.lock()
        let roots = rootDirs
        lock.unlock()
        for root in roots {
            let candidate = root
                .appendingPathComponent("data", isDirectory: true)
                .appendingPathComponent(filename)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    /// Returns the directory containing bundled/extracted Mushaf fonts (`bayaan_data/fonts`).
    public func fontsDirectoryURL() -> URL? {
        ensureDefaultRootsRegistered()
        lock.lock()
        let roots = rootDirs
        lock.unlock()
        for root in roots {
            let dir = root.appendingPathComponent("fonts", isDirectory: true)
            if FileManager.default.fileExists(atPath: dir.path) {
                return dir
            }
        }
        return nil
    }

    public var reciterPortraitCount: Int {
        ensureDefaultRootsRegistered()
        ensureReciterImagesIndexed()
        lock.lock()
        defer { lock.unlock() }
        return Set(reciterImageIndex.values).count
    }
}
