import BayaanCoreModels
import CryptoKit
import Foundation
#if os(iOS) && canImport(UIKit)
import UIKit
#endif

// MARK: - iOS CarPlay Artwork Cache (`CarArtworkCache.swift` 1:1)

#if os(iOS) && canImport(UIKit)
@MainActor
public final class BayaanCarArtworkCache {
    public static let shared = BayaanCarArtworkCache()

    private nonisolated static let pixelSize: CGFloat = 256
    private nonisolated static let cornerRatio: CGFloat = 12.0 / 46.0
    private static let failureBackoffSeconds: TimeInterval = 60
    private nonisolated static let maxDiskEntries = 200

    private let memoryCache = NSCache<NSString, UIImage>()
    private var failedUntil: [String: Date] = [:]
    /// Everyone waiting for a running load. A row keeps its placeholder for good if its callback is lost.
    private var inFlight: [String: [@MainActor (UIImage) -> Void]] = [:]
    private let diskDirectory: URL?

    private init() {
        memoryCache.countLimit = 400
        memoryCache.totalCostLimit = 64 * 1024 * 1024 // 64 MB decoded tile ceiling
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        self.diskDirectory = caches?.appendingPathComponent("bayaan-car/artwork", isDirectory: true)
    }

    /// Purges in-memory CarPlay tile bitmaps under memory pressure.
    public func clearMemoryCaches() {
        memoryCache.removeAllObjects()
    }

    /// Deterministic cross-launch SHA-256 hex digest (replaces per-process randomized `String.hashValue`).
    public nonisolated static func stableCacheKeyHash(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    /// Returns a 256×256 image immediately (icon, initials or a cached picture), and invokes
    /// `onLoaded` when a surah picture or reciter portrait arrives. `reciterName` replaces a
    /// reciter's initials with their bundled photo.
    public func image(
        for artwork: CarArtworkModel,
        isDark: Bool,
        controller: BayaanCarSnapshotController?,
        reciterName: String? = nil,
        onLoaded: (@MainActor (UIImage) -> Void)? = nil
    ) -> UIImage {
        switch artwork {
        case let .icon(name, hex):
            return renderIconTile(name: name, hex: hex, isDark: isDark)

        case let .monogram(label, hex):
            let tile = renderMonogramTile(label: label, hex: hex, isDark: isDark)
            guard let reciterName,
                  let photo = BayaanAssetResolver.shared.reciterPortraitURL(name: reciterName)
            else { return tile }
            return portraitTile(photo, placeholder: tile, onLoaded: onLoaded)

        case let .color(label, hex):
            return renderMonogramTile(label: label, hex: hex, isDark: isDark)

        case let .asset(uri):
            if uri.hasPrefix("reciter-images/") {
                return bundledPortraitTile(path: uri, isDark: isDark, onLoaded: onLoaded)
            }
            if let bundled = UIImage(named: uri) {
                return roundedTile(from: bundled)
            }
            if uri.hasPrefix("http://") || uri.hasPrefix("https://") {
                return remoteImage(
                    urlString: uri,
                    cacheKey: "asset_\(Self.stableCacheKeyHash(uri))",
                    placeholder: renderIconTile(name: .playlist, hex: nil, isDark: isDark),
                    onLoaded: onLoaded
                )
            }
            return renderIconTile(name: .playlist, hex: nil, isDark: isDark)

        case let .surah(surahId):
            let isLight = !isDark
            let themeSuffix = isLight ? "light" : "dark"
            let urlString = controller?.surahArtworkURL(surahId: surahId, isLight: isLight)
                ?? "https://cdn.thebayaan.com/assets/car/surah/\(surahId)\(isLight ? "-light" : "").png"
            let placeholder = renderSurahFallbackTile(surahId: surahId, isDark: isDark)
            return remoteImage(
                urlString: urlString,
                cacheKey: "surah_\(surahId)_\(themeSuffix)",
                placeholder: placeholder,
                onLoaded: onLoaded
            )

        case let .url(urlString):
            let placeholder = renderIconTile(name: .reciters, hex: nil, isDark: isDark)
            return remoteImage(
                urlString: urlString,
                cacheKey: "url_\(Self.stableCacheKeyHash(urlString))",
                placeholder: placeholder,
                onLoaded: onLoaded
            )
        }
    }

    private func remoteImage(
        urlString: String,
        cacheKey: String,
        placeholder: UIImage,
        onLoaded: (@MainActor (UIImage) -> Void)?
    ) -> UIImage {
        guard let url = URL(string: urlString) else { return placeholder }
        let diskDir = diskDirectory
        return loadedTile(cacheKey: cacheKey, placeholder: placeholder, onLoaded: onLoaded) {
            if let disk = Self.loadFromDiskOffMain(dir: diskDir, key: cacheKey) {
                return disk
            }
            guard let (data, response) = try? await URLSession.shared.data(from: url),
                  let http = response as? HTTPURLResponse,
                  (200 ... 299).contains(http.statusCode),
                  let raw = UIImage(data: data)
            else { return nil }
            let tile = Self.roundedTileOffMain(from: raw)
            Self.saveToDiskOffMain(tile, dir: diskDir, key: cacheKey)
            return tile
        }
    }

    /// The cached tile, else `placeholder` while `produce` runs off the main actor. A call that
    /// arrives during a load joins it.
    private func loadedTile(
        cacheKey: String,
        placeholder: UIImage,
        onLoaded: (@MainActor (UIImage) -> Void)?,
        produce: @escaping @Sendable () async -> UIImage?
    ) -> UIImage {
        if let cached = memoryCache.object(forKey: cacheKey as NSString) {
            return cached
        }
        if let retryAfter = failedUntil[cacheKey], retryAfter > Date() {
            return placeholder
        }
        if inFlight[cacheKey] != nil {
            if let onLoaded {
                inFlight[cacheKey]?.append(onLoaded)
            }
            return placeholder
        }
        inFlight[cacheKey] = onLoaded.map { [$0] } ?? []
        Task { @MainActor [weak self] in
            let loadedImage: UIImage? = await Task.detached(priority: .utility) {
                await produce()
            }.value

            guard let self else { return }
            let waiting = self.inFlight.removeValue(forKey: cacheKey) ?? []
            if let loadedImage {
                self.memoryCache.setObject(
                    loadedImage,
                    forKey: cacheKey as NSString,
                    cost: Self.estimatedImageCost(loadedImage)
                )
                self.failedUntil.removeValue(forKey: cacheKey)
                for callback in waiting {
                    callback(loadedImage)
                }
            } else {
                self.failedUntil[cacheKey] = Date().addingTimeInterval(Self.failureBackoffSeconds)
            }
        }
        return placeholder
    }

    // MARK: - Tile Rendering (Exact 256×256 + 12/46 Corner Radius)

    public func renderIconTile(name: CarIconNameKind, hex: String?, isDark: Bool) -> UIImage {
        let key = "icon_\(name.rawValue)_\(hex ?? "def")_\(isDark ? "d" : "l")" as NSString
        if let cached = memoryCache.object(forKey: key) { return cached }

        // The tiles of the phone's Collection screen. A playlist is its colour under a white glyph;
        // the other pictures bring their own background and corners, in light and dark.
        let playlistHex = name == .playlist ? BayaanCarSnapshotController.playlistTileHex(hex) : nil
        let resource = name == .playlist
            ? "car_icon_playlist_glyph"
            : "car_icon_\(name.rawValue)\(isDark ? "" : "_light")"
        if let picture = UIImage(named: resource) {
            let background = playlistHex.map { uiColor(hex: $0) } ?? .clear
            let img = drawTile(backgroundColor: background) { rect in
                picture.draw(in: rect)
            }
            memoryCache.setObject(img, forKey: key)
            return img
        }

        let (symbolName, defaultHex): (String, String) = switch name {
        case .loved: ("heart.fill", "#E5484D")
        case .playlists: ("music.note.list", "#5B67CA")
        case .downloads: ("arrow.down.circle.fill", "#2E8B57")
        case .uploads: ("waveform", "#C27803")
        case .reciters: ("person.2.fill", "#0D9488")
        case .random: ("shuffle", "#7C3AED")
        case .playlist: ("music.note.list", "#6366F1")
        }

        let fillColor = uiColor(hex: playlistHex ?? hex ?? defaultHex)
        let img = drawTile(backgroundColor: fillColor) { rect in
            let config = UIImage.SymbolConfiguration(pointSize: rect.width * 0.44, weight: .semibold)
            if let sym = UIImage(systemName: symbolName, withConfiguration: config)?
                .withTintColor(.white, renderingMode: .alwaysOriginal)
            {
                let symSize = sym.size
                let origin = CGPoint(
                    x: (rect.width - symSize.width) / 2,
                    y: (rect.height - symSize.height) / 2
                )
                sym.draw(in: CGRect(origin: origin, size: symSize))
            }
        }
        memoryCache.setObject(img, forKey: key)
        return img
    }

    /// A bundled reciter photo, else the initials of its file name. The photo is looked up by
    /// name among the bundled ones, so the path in the snapshot is never opened.
    private func bundledPortraitTile(
        path: String,
        isDark: Bool,
        onLoaded: (@MainActor (UIImage) -> Void)?
    ) -> UIImage {
        let stem = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let initials = String(stem.split(separator: "-").prefix(2).compactMap(\.first))
        let tile = renderMonogramTile(label: initials, hex: "#0F766E", isDark: isDark)
        guard let photo = BayaanAssetResolver.shared.reciterPortraitURL(slug: stem) else { return tile }
        return portraitTile(photo, placeholder: tile, onLoaded: onLoaded)
    }

    /// Decoded off the main actor: the Reciters tab asks for some two hundred at once.
    private func portraitTile(
        _ file: URL,
        placeholder: UIImage,
        onLoaded: (@MainActor (UIImage) -> Void)?
    ) -> UIImage {
        let cacheKey = "portrait_\(file.lastPathComponent)"
        return loadedTile(cacheKey: cacheKey, placeholder: placeholder, onLoaded: onLoaded) {
            guard let photo = UIImage(contentsOfFile: file.path) else { return nil }
            return Self.roundedTileOffMain(from: photo)
        }
    }

    public func renderMonogramTile(label: String, hex: String, isDark: Bool) -> UIImage {
        let text = BayaanCarSnapshotController.monogramText(label)
        let key = "mono_\(text)_\(hex)_\(isDark ? "d" : "l")" as NSString
        if let cached = memoryCache.object(forKey: key) { return cached }

        let bg = uiColor(hex: hex)
        let img = drawTile(backgroundColor: bg) { rect in
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: rect.width * 0.38, weight: .bold),
                .foregroundColor: UIColor.white,
            ]
            let size = (text as NSString).size(withAttributes: attrs)
            let point = CGPoint(
                x: (rect.width - size.width) / 2,
                y: (rect.height - size.height) / 2
            )
            (text as NSString).draw(at: point, withAttributes: attrs)
        }
        memoryCache.setObject(img, forKey: key)
        return img
    }

    public func renderSurahFallbackTile(surahId: UInt16, isDark: Bool) -> UIImage {
        let key = "surah_fb_\(surahId)_\(isDark ? "d" : "l")" as NSString
        if let cached = memoryCache.object(forKey: key) { return cached }
        let bg = isDark ? UIColor(red: 0.11, green: 0.14, blue: 0.17, alpha: 1) : UIColor(red: 0.94, green: 0.93, blue: 0.90, alpha: 1)
        let fg = isDark ? UIColor.white : UIColor(red: 0.10, green: 0.10, blue: 0.11, alpha: 1)
        let label = "\(surahId)"
        let img = drawTile(backgroundColor: bg) { rect in
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: rect.width * 0.34, weight: .semibold),
                .foregroundColor: fg,
            ]
            let size = (label as NSString).size(withAttributes: attrs)
            let point = CGPoint(
                x: (rect.width - size.width) / 2,
                y: (rect.height - size.height) / 2
            )
            (label as NSString).draw(at: point, withAttributes: attrs)
        }
        memoryCache.setObject(img, forKey: key)
        return img
    }

    private func roundedTile(from image: UIImage) -> UIImage {
        Self.roundedTileOffMain(from: image)
    }

    private nonisolated static func roundedTileOffMain(from image: UIImage) -> UIImage {
        let size = CGSize(width: Self.pixelSize, height: Self.pixelSize)
        let rect = CGRect(origin: .zero, size: size)
        let radius = Self.pixelSize * Self.cornerRatio
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            UIBezierPath(roundedRect: rect, cornerRadius: radius).addClip()
            let scale = max(size.width / max(1, image.size.width), size.height / max(1, image.size.height))
            let scaled = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let origin = CGPoint(x: (size.width - scaled.width) / 2, y: (size.height - scaled.height) / 2)
            image.draw(in: CGRect(origin: origin, size: scaled))
        }
    }

    private nonisolated static func estimatedImageCost(_ image: UIImage) -> Int {
        if let cg = image.cgImage {
            return max(1, cg.bytesPerRow * cg.height)
        }
        let dim = Int(Self.pixelSize)
        return dim * dim * 4
    }

    private func drawTile(backgroundColor: UIColor, overlay: (CGRect) -> Void) -> UIImage {
        let size = CGSize(width: Self.pixelSize, height: Self.pixelSize)
        let rect = CGRect(origin: .zero, size: size)
        let radius = Self.pixelSize * Self.cornerRatio
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            let path = UIBezierPath(roundedRect: rect, cornerRadius: radius)
            backgroundColor.setFill()
            path.fill()
            overlay(rect)
        }
    }

    private func uiColor(hex: String) -> UIColor {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        var rgb: UInt64 = 0
        guard Scanner(string: clean).scanHexInt64(&rgb) else {
            return UIColor(red: 0.11, green: 0.48, blue: 0.37, alpha: 1)
        }
        let r = CGFloat((rgb & 0xFF0000) >> 16) / 255.0
        let g = CGFloat((rgb & 0x00FF00) >> 8) / 255.0
        let b = CGFloat(rgb & 0x0000FF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: 1.0)
    }

    private nonisolated static func loadFromDiskOffMain(dir: URL?, key: String) -> UIImage? {
        guard let dir else { return nil }
        let safe = key.replacingOccurrences(of: "/", with: "_")
        let file = dir.appendingPathComponent("\(safe).png")
        guard let data = try? Data(contentsOf: file) else { return nil }
        return UIImage(data: data)
    }

    private nonisolated static func saveToDiskOffMain(_ image: UIImage, dir: URL?, key: String) {
        guard let dir, let png = image.pngData() else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safe = key.replacingOccurrences(of: "/", with: "_")
        let file = dir.appendingPathComponent("\(safe).png")
        try? png.write(to: file, options: .atomic)
        pruneDiskIfNeededOffMain(in: dir)
    }

    private nonisolated static func pruneDiskIfNeededOffMain(in dir: URL) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: .skipsHiddenFiles
        ), files.count > Self.maxDiskEntries else { return }

        let sorted = files.sorted { lhs, rhs in
            let d1 = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let d2 = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return d1 < d2
        }
        for file in sorted.prefix(files.count - Self.maxDiskEntries) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
#endif
