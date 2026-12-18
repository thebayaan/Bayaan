import BayaanCoreModels
import CryptoKit
import Foundation
import Observation
#if os(iOS) && canImport(UIKit)
import UIKit
#endif
#if os(iOS) && canImport(CarPlay)
import CarPlay
#endif
#if os(iOS) && canImport(Intents)
import Intents
#if targetEnvironment(simulator)
import MachO
#endif
#endif

// MARK: - CarPlay Notifications

public enum BayaanCarPlayNotifications {
    public static let snapshotDidUpdate = Notification.Name("BayaanCarPlaySnapshotDidUpdate")
    public static let playbackStateDidUpdate = Notification.Name("BayaanCarPlayPlaybackStateDidUpdate")
    public static let connectionStateDidChange = Notification.Name("BayaanCarPlayConnectionStateDidChange")
}

// MARK: - Rust-Backed CarPlay Snapshot & Playback Controller

/// Platform-neutral coordinator powering iOS CarPlay (`BayaanCarPlaySceneDelegate`) and Siri
/// (`BayaanCarSiriHandler`) directly from Wave 2 Rust `IR-AND-003` (`carBuildSnapshot`,
/// `carVoiceSearch`, `carResolveTabBar`, `carNextPlaybackRate`, `carBuildSurahArtworkUrl`,
/// `carDownloadKey`).
@MainActor
@Observable
public final class BayaanCarSnapshotController {
    /// Active shared controller wired by `BayaanAppMain` / `BayaanRootView` so the CarPlay
    /// `CPTemplateApplicationSceneDelegate` and Siri `INPlayMediaIntentHandling` connect
    /// seamlessly regardless of whether the phone UI scene is foregrounded.
    public static weak var shared: BayaanCarSnapshotController?

    public static let maxSearchRecents = 6
    public static let snapshotDirectoryName = "bayaan-car"
    public static let snapshotFilename = "snapshot.json"
    public static let searchRecentsFilename = "search-recents.json"

    public let engine: any BayaanEngineProtocol
    public weak var player: BayaanAudioPlayer?

    public private(set) var latestSnapshot: CarSnapshotModel?
    public private(set) var searchRecents: [CarItemModel] = []
    public private(set) var isCarConnected: Bool = false

    private static let diskQueue = DispatchQueue(label: "com.bayaan.car.disk", qos: .utility)

    private let storageDirectoryURL: URL?
    private var lastWrittenSnapshotJson: String?
    private var lastSnapshotSearchRecentIds: [String] = []
    private var hasMutatedSearchRecents: Bool = false
    private var debounceTask: Task<Void, Never>?
    private var periodicRefreshTask: Task<Void, Never>?

    public init(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer? = nil,
        overrideStorageDirectoryURL: URL? = nil
    ) {
        self.engine = engine
        self.player = player
        if let overrideStorageDirectoryURL {
            self.storageDirectoryURL = overrideStorageDirectoryURL
        } else {
            self.storageDirectoryURL = FileManager.default
                .urls(for: .applicationSupportDirectory, in: .userDomainMask)
                .first?
                .appendingPathComponent(Self.snapshotDirectoryName, isDirectory: true)
        }
        loadPersistedSearchRecentsAsync()
    }

    // MARK: - Connection Lifecycle

    public func setCarConnected(_ connected: Bool) {
        guard isCarConnected != connected else { return }
        isCarConnected = connected
        player?.setCarMode(connected)
        NotificationCenter.default.post(
            name: BayaanCarPlayNotifications.connectionStateDidChange,
            object: self,
            userInfo: ["connected": connected]
        )

        if connected {
            _ = refreshSnapshot(forceNotify: true)
            startPeriodicRefreshTimer()
        } else {
            debounceTask?.cancel()
            debounceTask = nil
            periodicRefreshTask?.cancel()
            periodicRefreshTask = nil
        }
    }

    // MARK: - Rust Snapshot Building & Persistence

    @discardableResult
    public func refreshSnapshot(
        time: LocalTimeContext = .now(),
        forceNotify: Bool = false,
        allowWhenDisconnected: Bool = false
    ) -> CarSnapshotModel? {
        guard isCarConnected || allowWhenDisconnected else {
            return latestSnapshot
        }
        guard let snapshot = try? engine.carBuildSnapshot(time: time) else {
            return latestSnapshot
        }
        applyBuiltSnapshot(snapshot, forceNotify: forceNotify)
        return snapshot
    }

    /// Builds the Rust CarPlay snapshot off `@MainActor` and persists `snapshot.json` on a background queue.
    @discardableResult
    public func refreshSnapshotAsync(
        time: LocalTimeContext = .now(),
        forceNotify: Bool = false,
        allowWhenDisconnected: Bool = false
    ) async -> CarSnapshotModel? {
        guard isCarConnected || allowWhenDisconnected else {
            return latestSnapshot
        }
        let engineRef = self.engine
        let snapshot = await Task.detached(priority: .utility) {
            try? engineRef.carBuildSnapshot(time: time)
        }.value
        guard let snapshot else { return latestSnapshot }
        applyBuiltSnapshot(snapshot, forceNotify: forceNotify)
        return snapshot
    }

    private func applyBuiltSnapshot(_ snapshot: CarSnapshotModel, forceNotify: Bool) {
        latestSnapshot = snapshot
        mergeSearchRecents(from: snapshot)

        var wroteNewBytes = false
        if let dir = storageDirectoryURL,
           !snapshot.snapshotJson.isEmpty,
           snapshot.snapshotJson != lastWrittenSnapshotJson
        {
            lastWrittenSnapshotJson = snapshot.snapshotJson
            wroteNewBytes = true
            let json = snapshot.snapshotJson
            let filename = Self.snapshotFilename
            Self.diskQueue.async {
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let fileURL = dir.appendingPathComponent(filename)
                if let data = json.data(using: .utf8) {
                    try? data.write(to: fileURL, options: .atomic)
                }
            }
        }

        #if os(iOS) && canImport(Intents)
        BayaanCarSiriHandler.donateVocabulary(from: snapshot)
        #endif

        if forceNotify || wroteNewBytes {
            NotificationCenter.default.post(
                name: BayaanCarPlayNotifications.snapshotDidUpdate,
                object: self
            )
        }
    }

    /// 2-second debounced refresh matching `develop-ref/services/car/carSnapshot.ts`.
    /// Strict no-op while CarPlay is disconnected (snapshot rebuilds cleanly on CarPlay connect).
    public func scheduleRefresh(delayMilliseconds: UInt64 = 2_000) {
        debounceTask?.cancel()
        debounceTask = nil
        guard isCarConnected else { return }
        debounceTask = Task { @MainActor [weak self] in
            if delayMilliseconds > 0 {
                try? await Task.sleep(for: .milliseconds(Int64(delayMilliseconds)))
            }
            guard !Task.isCancelled, let self, self.isCarConnected else { return }
            _ = await self.refreshSnapshotAsync(forceNotify: true)
        }
    }

    public func notifyPlaybackChanged() {
        guard isCarConnected else { return }
        NotificationCenter.default.post(
            name: BayaanCarPlayNotifications.playbackStateDidUpdate,
            object: self
        )
        scheduleRefresh(delayMilliseconds: 2_000)
    }

    // MARK: - Rust Car Helpers (Zero Logic Duplication in Swift)

    public func resolveTabBar(siriEnabled: Bool, maxTabCount: UInt32 = 5) -> CarPlayTabBarPlanModel {
        engine.carResolveTabBar(siriEnabled: siriEnabled, maxTabCount: maxTabCount)
    }

    public func nextPlaybackRate(_ current: Double) -> Double {
        engine.carNextPlaybackRate(current)
    }

    public func surahArtworkURL(surahId: UInt16, baseOverride: String? = nil) -> String? {
        let base = baseOverride ?? latestSnapshot?.surahArtworkBase
        return engine.carBuildSurahArtworkUrl(baseOverride: base, surahId: surahId)
    }

    public func surahArtworkURL(
        surahId: UInt16,
        isLight: Bool,
        baseOverride: String? = nil
    ) -> String? {
        let base = baseOverride ?? latestSnapshot?.surahArtworkBase
        return engine.carBuildSurahArtworkUrlForStyle(
            baseOverride: base,
            surahId: surahId,
            isLight: isLight
        )
    }

    public func downloadKey(reciterId: String, rewayatId: String, surahId: UInt16) -> String {
        engine.carDownloadKey(reciterId: reciterId, rewayatId: rewayatId, surahId: surahId)
    }

    public func voiceSearch(
        query: String?,
        artistHint: String? = nil,
        wantsPlaylist: Bool = false,
        shuffle: Bool = false,
        maxResults: UInt32 = 10,
        time: LocalTimeContext = .now()
    ) -> [CarVoiceMatchModel] {
        (try? engine.carVoiceSearch(
            query: query,
            artistHint: artistHint,
            wantsPlaylist: wantsPlaylist,
            shuffle: shuffle,
            maxResults: maxResults,
            time: time
        )) ?? []
    }

    // MARK: - 6 CarPlay Search Recents Ring Buffer

    public func recordSearchRecent(_ item: CarItemModel) {
        hasMutatedSearchRecents = true
        var next = searchRecents.filter { $0.id != item.id }
        next.insert(item, at: 0)
        if next.count > Self.maxSearchRecents {
            next = Array(next.prefix(Self.maxSearchRecents))
        }
        searchRecents = next
        persistSearchRecents(next)
        NotificationCenter.default.post(
            name: BayaanCarPlayNotifications.snapshotDidUpdate,
            object: self
        )
    }

    public func clearSearchRecents() {
        hasMutatedSearchRecents = true
        searchRecents = []
        persistSearchRecents([])
        NotificationCenter.default.post(
            name: BayaanCarPlayNotifications.snapshotDidUpdate,
            object: self
        )
    }

    private func mergeSearchRecents(from snapshot: CarSnapshotModel) {
        let incoming = Array(snapshot.searchRecents.prefix(Self.maxSearchRecents))
        let incomingIds = incoming.map(\.id)
        guard !incoming.isEmpty else { return }

        // Refresh whenever snapshot search recents update (e.g. new phone or CarPlay playback)
        // or when local search recents are still empty (`M9-M3`).
        if searchRecents.isEmpty || incomingIds != lastSnapshotSearchRecentIds {
            lastSnapshotSearchRecentIds = incomingIds
            var merged: [CarItemModel] = []
            merged.reserveCapacity(Self.maxSearchRecents)
            var seen: Set<String> = []
            for item in incoming where seen.insert(item.id).inserted {
                merged.append(item)
                if merged.count >= Self.maxSearchRecents { break }
            }
            if merged.count < Self.maxSearchRecents {
                for existing in searchRecents where seen.insert(existing.id).inserted {
                    merged.append(existing)
                    if merged.count >= Self.maxSearchRecents { break }
                }
            }
            searchRecents = merged
            persistSearchRecents(merged)
        }
    }

    private func loadPersistedSearchRecentsAsync() {
        guard let dir = storageDirectoryURL else { return }
        let filename = Self.searchRecentsFilename
        let cap = Self.maxSearchRecents
        Self.diskQueue.async { [weak self] in
            let url = dir.appendingPathComponent(filename)
            guard let data = try? Data(contentsOf: url),
                  let decoded = try? JSONDecoder().decode([CarItemModel].self, from: data)
            else { return }
            let loaded = Array(decoded.prefix(cap))
            guard !loaded.isEmpty else { return }
            Task { @MainActor [weak self] in
                guard let self, !self.hasMutatedSearchRecents, self.searchRecents.isEmpty else { return }
                self.searchRecents = loaded
            }
        }
    }

    private func persistSearchRecents(_ items: [CarItemModel]) {
        guard let dir = storageDirectoryURL else { return }
        let filename = Self.searchRecentsFilename
        Self.diskQueue.async {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent(filename)
            if let data = try? JSONEncoder().encode(items) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    // MARK: - Execute All 7 CarPlay Playback Requests

    public func execute(playRequest: CarPlayRequestModel) {
        guard let player else { return }
        switch playRequest {
        case let .surah(reciterId, rewayatId, surahId, startAt):
            playSurah(
                reciterId: reciterId,
                rewayatId: rewayatId,
                surahId: surahId,
                startAt: startAt,
                player: player
            )

        case let .playlist(playlistId, system, startIndex):
            playPlaylist(
                playlistId: playlistId,
                isSystem: system,
                startIndex: startIndex ?? 0,
                player: player
            )

        case let .loved(shuffle, startIndex):
            playLoved(shuffle: shuffle ?? false, startIndex: startIndex ?? 0, player: player)

        case let .downloads(startIndex):
            playDownloads(startIndex: startIndex ?? 0, player: player)

        case let .uploads(startIndex):
            playUploads(startIndex: startIndex ?? 0, player: player)

        case let .resume(recitationId):
            resumeListening(recitationId: recitationId, player: player)

        case .random:
            playRandom(player: player)
        }
        notifyPlaybackChanged()
    }

    private func playSurah(
        reciterId: String,
        rewayatId: String,
        surahId: UInt16,
        startAt: Double?,
        player: BayaanAudioPlayer
    ) {
        let clampedSurah = max(UInt16(1), min(UInt16(114), surahId))
        guard let surah = try? engine.surah(number: clampedSurah) else { return }
        let reciter = (try? engine.reciter(id: reciterId))
            ?? (try? engine.reciter(id: BayaanAudioPlayer.defaultReciterId))
        let chosenReciterId = reciter?.id ?? (reciterId.isEmpty ? BayaanAudioPlayer.defaultReciterId : reciterId)
        let chosenReciterName = reciter?.name ?? BayaanAudioPlayer.defaultReciterName
        let rewayah = reciter?.rewayat.first(where: { $0.id == rewayatId })
            ?? reciter?.rewayat.first(where: { $0.surahList.contains(clampedSurah) })
            ?? reciter?.rewayat.first
        let chosenRewayahId = rewayah?.id ?? (rewayatId.isEmpty ? BayaanAudioPlayer.defaultRewayahId : rewayatId)
        let chosenServer = rewayah?.serverUrl ?? BayaanAudioPlayer.defaultAudioServer

        player.playSurah(
            surah,
            reciterId: chosenReciterId,
            reciterName: chosenReciterName,
            rewayahId: chosenRewayahId,
            audioBaseUrl: chosenServer,
            rewayahSubtitle: rewayah?.displayName
        )

        if let startAt, startAt > 0 {
            let ms = UInt64((startAt * 1000.0).rounded())
            player.dispatch(.seekTo(positionMs: ms))
        }
    }

    private func playPlaylist(
        playlistId: String,
        isSystem: Bool,
        startIndex: UInt32,
        player: BayaanAudioPlayer
    ) {
        if isSystem {
            let snapshot = latestSnapshot ?? refreshSnapshot(allowWhenDisconnected: true)
            guard let spec = snapshot?.systemPlaylists.first(where: { $0.id == playlistId }) else {
                return
            }
            let preferredReciterId = snapshot?.topReciterId ?? BayaanAudioPlayer.defaultReciterId
            let tracks = spec.surahIds.compactMap { surahId in
                buildTrack(surahId: surahId, reciterId: preferredReciterId, rewayatId: nil)
            }
            guard !tracks.isEmpty else { return }
            let clamped = min(startIndex, UInt32(tracks.count - 1))
            player.playPlaylist(tracks: tracks, startIndex: clamped, autoPlay: true)
            return
        }

        let items = (try? engine.listPlaylistTracks(playlistId: playlistId)) ?? []
        let tracks = items.compactMap { item in
            buildTrack(surahId: item.surahNumber, reciterId: item.reciterId, rewayatId: item.rewayatId)
        }
        guard !tracks.isEmpty else { return }
        let clamped = min(startIndex, UInt32(tracks.count - 1))
        player.playPlaylist(tracks: tracks, startIndex: clamped, autoPlay: true)
    }

    private func playLoved(shuffle: Bool, startIndex: UInt32, player: BayaanAudioPlayer) {
        let favorites = (try? engine.listFavoriteSurahs()) ?? []
        var tracks = favorites.compactMap { fav in
            buildTrack(surahId: fav.surahNumber, reciterId: fav.reciterId, rewayatId: fav.rewayatId)
        }
        guard !tracks.isEmpty else { return }
        if shuffle {
            tracks.shuffle()
            player.playPlaylist(tracks: tracks, startIndex: 0, autoPlay: true)
        } else {
            let clamped = min(startIndex, UInt32(tracks.count - 1))
            player.playPlaylist(tracks: tracks, startIndex: clamped, autoPlay: true)
        }
    }

    private func playDownloads(startIndex: UInt32, player: BayaanAudioPlayer) {
        let downloads = (try? engine.listDownloadedSurahs()) ?? []
        let tracks = downloads.compactMap { dl in
            buildTrack(
                surahId: dl.surahNumber,
                reciterId: dl.reciterId,
                rewayatId: dl.rewayatId,
                localPath: dl.localPath
            )
        }
        guard !tracks.isEmpty else { return }
        let clamped = min(startIndex, UInt32(tracks.count - 1))
        player.playPlaylist(tracks: tracks, startIndex: clamped, autoPlay: true)
    }

    private func playUploads(startIndex: UInt32, player: BayaanAudioPlayer) {
        let uploads = (try? engine.listUserUploads()) ?? []
        guard !uploads.isEmpty else { return }
        let idx = min(Int(startIndex), uploads.count - 1)
        let target = uploads[idx]
        let surahMeta = target.surahNumber.flatMap { try? engine.surah(number: $0) }
        let reciterName = target.reciterId.flatMap { try? engine.reciter(id: $0)?.name }
        _ = player.playUploadedRecitation(target, reciterName: reciterName, surahMeta: surahMeta)
    }

    private func resumeListening(recitationId: String?, player: BayaanAudioPlayer) {
        if recitationId == nil, player.playbackState.currentTrack != nil {
            player.dispatch(.play)
            return
        }
        let history = (try? engine.listListeningHistory(limit: 20)) ?? []
        let matched: ListeningHistoryRecord? = {
            if let recitationId, !recitationId.isEmpty {
                return history.first(where: { $0.id == recitationId }) ?? history.first
            }
            return history.first
        }()
        guard let matched else {
            playRandom(player: player)
            return
        }
        if matched.isUserUpload, let uploadId = matched.userRecitationId,
           let upload = (try? engine.listUserUploads())?.first(where: { $0.id == uploadId })
        {
            let surahMeta = upload.surahNumber.flatMap { try? engine.surah(number: $0) }
            let reciterName = upload.reciterId.flatMap { try? engine.reciter(id: $0)?.name }
            _ = player.playUploadedRecitation(upload, reciterName: reciterName, surahMeta: surahMeta)
            if matched.positionMs > 0 {
                player.dispatch(.seekTo(positionMs: matched.positionMs))
            }
            return
        }
        guard let surahNumber = matched.surahNumber else {
            playRandom(player: player)
            return
        }
        let reciterId = matched.reciterId.isEmpty ? BayaanAudioPlayer.defaultReciterId : matched.reciterId
        let rewayatId = matched.rewayatId ?? BayaanAudioPlayer.defaultRewayahId
        let startSec = matched.positionMs > 0 ? Double(matched.positionMs) / 1000.0 : nil
        playSurah(
            reciterId: reciterId,
            rewayatId: rewayatId,
            surahId: surahNumber,
            startAt: startSec,
            player: player
        )
    }

    private func playRandom(player: BayaanAudioPlayer) {
        let snapshot = latestSnapshot ?? refreshSnapshot(allowWhenDisconnected: true)
        let surahId = snapshot?.surahOfTheDay ?? UInt16.random(in: 1 ... 114)
        let reciterId = snapshot?.topReciterId
            ?? snapshot?.reciters.first?.id
            ?? BayaanAudioPlayer.defaultReciterId
        let rewayatId = snapshot?.reciters.first(where: { $0.id == reciterId })?.rewayat.first?.id
            ?? BayaanAudioPlayer.defaultRewayahId
        playSurah(
            reciterId: reciterId,
            rewayatId: rewayatId,
            surahId: surahId,
            startAt: nil,
            player: player
        )
    }

    private func buildTrack(
        surahId: UInt16,
        reciterId: String?,
        rewayatId: String?,
        localPath: String? = nil
    ) -> AudioTrack? {
        guard let surah = try? engine.surah(number: surahId) else { return nil }
        let reciter = reciterId.flatMap { try? engine.reciter(id: $0) }
            ?? (try? engine.reciter(id: BayaanAudioPlayer.defaultReciterId))
        let chosenReciterId = reciter?.id ?? reciterId ?? BayaanAudioPlayer.defaultReciterId
        let chosenReciterName = reciter?.name ?? BayaanAudioPlayer.defaultReciterName
        let rewayah = reciter?.rewayat.first(where: {
            if let rewayatId, !rewayatId.isEmpty { return $0.id == rewayatId }
            return $0.surahList.contains(surahId)
        }) ?? reciter?.rewayat.first
        let chosenRewayahId = rewayah?.id ?? rewayatId ?? BayaanAudioPlayer.defaultRewayahId
        let serverUrl = rewayah?.serverUrl ?? BayaanAudioPlayer.defaultAudioServer
        let remoteUrl = (try? engine.buildSurahAudioUrlFromServer(
            serverUrl: serverUrl,
            rewayatId: chosenRewayahId,
            surah: surah.id
        )) ?? "\(serverUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/\(String(format: "%03d", surah.id)).mp3"

        return AudioTrack(
            id: "\(chosenReciterId)-\(chosenRewayahId)-\(surah.id)",
            source: .main,
            title: surah.name,
            subtitle: rewayah?.displayName ?? surah.nameArabic,
            artist: chosenReciterName,
            url: remoteUrl,
            durationMs: UInt64(surah.versesCount) * 8_000,
            surah: surah.id,
            ayah: 1,
            localPath: localPath,
            reciterId: chosenReciterId,
            rewayahId: chosenRewayahId
        )
    }

    private func startPeriodicRefreshTimer() {
        periodicRefreshTask?.cancel()
        periodicRefreshTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                // 15-minute situational refresh while connected (`develop-ref/services/car/carSnapshot.ts`)
                try? await Task.sleep(for: .seconds(15 * 60))
                guard !Task.isCancelled, let self, self.isCarConnected else { break }
                _ = await self.refreshSnapshotAsync(forceNotify: true)
            }
        }
    }
}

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
    private var inFlight: Set<String> = []
    private let diskDirectory: URL?

    private init() {
        memoryCache.countLimit = 180
        memoryCache.totalCostLimit = 16 * 1024 * 1024 // 16 MB decoded tile ceiling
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

    /// Returns a crisp 256×256 image immediately for local/monogram/icon tiles or cached URLs,
    /// and invokes `onLoaded` asynchronously when a remote surah/reciter portrait arrives.
    public func image(
        for artwork: CarArtworkModel,
        isDark: Bool,
        controller: BayaanCarSnapshotController?,
        onLoaded: (@MainActor (UIImage) -> Void)? = nil
    ) -> UIImage {
        switch artwork {
        case let .icon(name, hex):
            return renderIconTile(name: name, hex: hex, isDark: isDark)

        case let .monogram(label, hex):
            return renderMonogramTile(label: label, hex: hex, isDark: isDark)

        case let .color(label, hex):
            return renderMonogramTile(label: label, hex: hex, isDark: isDark)

        case let .asset(uri):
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
        if let cached = memoryCache.object(forKey: cacheKey as NSString) {
            return cached
        }
        if let retryAfter = failedUntil[cacheKey], retryAfter > Date() {
            return placeholder
        }
        guard !inFlight.contains(cacheKey), let url = URL(string: urlString) else {
            return placeholder
        }

        inFlight.insert(cacheKey)
        let diskDir = diskDirectory
        Task { @MainActor [weak self] in
            // Perform disk lookup, network fetch, rounded tile render, PNG encode, atomic write,
            // and disk cache pruning completely off `@MainActor`.
            let loadedImage: UIImage? = await Task.detached(priority: .utility) {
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
            }.value

            guard let self else { return }
            self.inFlight.remove(cacheKey)
            if let loadedImage {
                self.memoryCache.setObject(
                    loadedImage,
                    forKey: cacheKey as NSString,
                    cost: Self.estimatedImageCost(loadedImage)
                )
                self.failedUntil.removeValue(forKey: cacheKey)
                onLoaded?(loadedImage)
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

        let (symbolName, defaultHex): (String, String) = switch name {
        case .loved: ("heart.fill", "#E5484D")
        case .playlists: ("music.note.list", "#5B67CA")
        case .downloads: ("arrow.down.circle.fill", "#2E8B57")
        case .uploads: ("waveform", "#C27803")
        case .reciters: ("person.2.fill", "#0D9488")
        case .random: ("shuffle", "#7C3AED")
        case .playlist: ("music.note.list", "#1B7A5E")
        }

        let fillColor = uiColor(hex: hex ?? defaultHex)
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

    public func renderMonogramTile(label: String, hex: String, isDark: Bool) -> UIImage {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let initials = trimmed
            .split(separator: " ")
            .prefix(2)
            .compactMap(\.first)
            .map { String($0).uppercased() }
            .joined()
        let text = initials.isEmpty ? "B" : initials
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

// MARK: - Siri INPlayMediaIntentHandler (`CarSiri.swift` 1:1 Backed by Rust `carVoiceSearch`)

#if os(iOS) && canImport(Intents)
/// Handles CarPlay & Siri "Hey Siri, play Surah Al-Kahf on Bayaan" intents by delegating
/// query resolution, alias matching (`loved`/`downloads`/`uploads`), and reciter ranking
/// strictly to Wave 2 Rust `engine.carVoiceSearch(...)`.
public final class BayaanCarSiriHandler: NSObject, INPlayMediaIntentHandling, @unchecked Sendable {
    public static let shared = BayaanCarSiriHandler()

    @MainActor private static var lastDonatedKey: String = ""

    /// Safe entitlement check matching `CarSiri.swift`: verifies `INPlayMediaIntent` in
    /// `Info.plist` and `com.apple.developer.siri` in the embedded provisioning profile when
    /// present so unentitled dev builds never crash when mounting `CPAssistantCellConfiguration`.
    public static var isSiriEnabled: Bool {
        let intents = Bundle.main.object(forInfoDictionaryKey: "INIntentsSupported") as? [String] ?? []
        guard intents.contains("INPlayMediaIntent") else { return false }
        #if targetEnvironment(simulator)
        return simulatorBinaryHasSiriEntitlement()
        #else
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let raw = String(data: data, encoding: .isoLatin1)
        else {
            return true
        }
        return raw.contains("com.apple.developer.siri")
        #endif
    }

    #if targetEnvironment(simulator)
    private static func simulatorBinaryHasSiriEntitlement() -> Bool {
        guard let header = _dyld_get_image_header(0) else { return false }
        var size: UInt = 0
        guard let ptr = getsectiondata(
            UnsafeRawPointer(header).assumingMemoryBound(to: mach_header_64.self),
            "__TEXT",
            "__entitlements",
            &size
        ), size > 0 else {
            return false
        }
        let data = Data(bytes: ptr, count: Int(size))
        guard let xml = String(data: data, encoding: .utf8) else { return false }
        return xml.contains("com.apple.developer.siri")
    }
    #endif

    @MainActor
    public static func donateVocabulary(from snapshot: CarSnapshotModel) {
        guard isSiriEnabled, let voice = snapshot.voiceSearch else { return }
        let key = "\(voice.reciterVocabulary.count):\(voice.playlistVocabulary.count):\(snapshot.surahs.count)"
        guard key != lastDonatedKey else { return }
        lastDonatedKey = key

        if !voice.reciterVocabulary.isEmpty {
            INVocabulary.shared().setVocabularyStrings(
                NSOrderedSet(array: voice.reciterVocabulary),
                of: .mediaMusicArtistName
            )
        }
        if !voice.playlistVocabulary.isEmpty {
            INVocabulary.shared().setVocabularyStrings(
                NSOrderedSet(array: voice.playlistVocabulary),
                of: .mediaPlaylistTitle
            )
        }
        let context = INMediaUserContext()
        context.numberOfLibraryItems = snapshot.surahs.count
        context.becomeCurrent()
    }

    public func resolveMediaItems(
        for intent: INPlayMediaIntent,
        with completion: @escaping ([INPlayMediaMediaItemResolutionResult]) -> Void
    ) {
        let search = intent.mediaSearch
        let query = search?.mediaName ?? intent.mediaContainer?.title
        let artistHint = search?.artistName
        let wantsPlaylist = search?.mediaType == .playlist || intent.mediaContainer?.type == .playlist
        let shuffle = intent.playShuffled ?? false
        nonisolated(unsafe) let reply = completion

        Task { @MainActor in
            guard let controller = BayaanCarSnapshotController.shared else {
                reply([.unsupported(forReason: .serviceUnavailable)])
                return
            }
            let matches = controller.voiceSearch(
                query: query,
                artistHint: artistHint,
                wantsPlaylist: wantsPlaylist,
                shuffle: shuffle,
                maxResults: 5
            )
            guard !matches.isEmpty else {
                reply([.unsupported()])
                return
            }

            let items: [INMediaItem] = matches.map { match in
                let type: INMediaItemType = match.kind == .playlist ? .playlist : .song
                return INMediaItem(
                    identifier: Self.encodeMatchIdentifier(match),
                    title: match.title,
                    type: type,
                    artwork: nil,
                    artist: match.artist
                )
            }
            reply(INPlayMediaMediaItemResolutionResult.successes(with: items))
        }
    }

    public func handle(
        intent: INPlayMediaIntent,
        completion: @escaping (INPlayMediaIntentResponse) -> Void
    ) {
        let firstIdentifier = intent.mediaItems?.first?.identifier
        let search = intent.mediaSearch
        let query = search?.mediaName ?? intent.mediaContainer?.title
        let artistHint = search?.artistName
        let wantsPlaylist = search?.mediaType == .playlist
        let shuffle = intent.playShuffled ?? false
        nonisolated(unsafe) let reply = completion

        Task { @MainActor in
            guard let controller = BayaanCarSnapshotController.shared else {
                reply(INPlayMediaIntentResponse(code: .failureRequiringAppLaunch, userActivity: nil))
                return
            }

            if let firstIdentifier,
               let request = Self.decodePlayRequest(from: firstIdentifier)
            {
                controller.execute(playRequest: request)
                reply(INPlayMediaIntentResponse(code: .success, userActivity: nil))
                return
            }

            let matches = controller.voiceSearch(
                query: query,
                artistHint: artistHint,
                wantsPlaylist: wantsPlaylist,
                shuffle: shuffle,
                maxResults: 1
            )
            if let top = matches.first {
                controller.execute(playRequest: top.request)
                reply(INPlayMediaIntentResponse(code: .success, userActivity: nil))
            } else {
                controller.execute(playRequest: .resume(recitationId: nil))
                reply(INPlayMediaIntentResponse(code: .success, userActivity: nil))
            }
        }
    }

    private static func encodeMatchIdentifier(_ match: CarVoiceMatchModel) -> String {
        guard let data = try? JSONEncoder().encode(match.request),
              let b64 = String(data: data.base64EncodedData(), encoding: .utf8)
        else { return match.identifier }
        return "bayaan.req.\(b64)"
    }

    private static func decodePlayRequest(from identifier: String) -> CarPlayRequestModel? {
        guard identifier.hasPrefix("bayaan.req.") else { return nil }
        let b64 = String(identifier.dropFirst("bayaan.req.".count))
        guard let data = Data(base64Encoded: b64) else { return nil }
        return try? JSONDecoder().decode(CarPlayRequestModel.self, from: data)
    }
}
#endif
