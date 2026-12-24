import BayaanCoreModels
import Foundation
import Observation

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

    public static let snapshotDirectoryName = "bayaan-car"
    public static let snapshotFilename = "snapshot.json"

    public let engine: any BayaanEngineProtocol
    public weak var player: BayaanAudioPlayer?

    public private(set) var latestSnapshot: CarSnapshotModel?
    public private(set) var isCarConnected: Bool = false

    private static let diskQueue = DispatchQueue(label: "com.bayaan.car.disk", qos: .utility)

    private let storageDirectoryURL: URL?
    private var lastContentKey: String?
    private var lastRecentlyPlayedKey: String?
    private var debounceTask: Task<Void, Never>?
    private var periodicRefreshTask: Task<Void, Never>?
    private var donationTask: Task<Void, Never>?
    /// Replaced in tests, because Siri's vocabulary cannot be read back.
    @ObservationIgnored var donateVocabulary: @MainActor (CarSnapshotModel) -> Void = { snapshot in
        #if os(iOS) && canImport(Intents)
        BayaanCarSiriHandler.donateVocabulary(from: snapshot)
        #endif
    }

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
            lastRecentlyPlayedKey = nil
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

        // Most rebuilds change nothing the car shows; skip the disk write and the notification then.
        let contentKey = "\(engine.currentLanguage().rawValue)#\(Self.contentKey(of: snapshot))"
        let changed = contentKey != lastContentKey
        lastContentKey = contentKey
        if changed, let dir = storageDirectoryURL, !snapshot.snapshotJson.isEmpty {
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

        donateVocabulary(snapshot)

        if forceNotify || changed {
            NotificationCenter.default.post(
                name: BayaanCarPlayNotifications.snapshotDidUpdate,
                object: self
            )
        }
    }

    /// The snapshot without its build time, which differs on every build.
    private static func contentKey(of snapshot: CarSnapshotModel) -> String {
        var json = snapshot.snapshotJson
        if let builtAt = json.range(of: "\"generatedAtMs\":\(snapshot.generatedAtMs)") {
            json.removeSubrange(builtAt)
        }
        return json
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
            _ = await self.refreshSnapshotAsync()
        }
    }

    /// Playback saves its position every few seconds. The snapshot is rebuilt only when the
    /// car would show a difference.
    public func recentlyPlayedDidChange() {
        guard isCarConnected else { return }
        let key = Self.recentlyPlayedKey((try? engine.listListeningHistory(limit: 50)) ?? [])
        guard key != lastRecentlyPlayedKey else { return }
        lastRecentlyPlayedKey = key
        scheduleRefresh()
    }

    /// Identity, order and progress in tenths (`recentTracksKey`).
    static func recentlyPlayedKey(_ history: [ListeningHistoryRecord]) -> String {
        history.map { entry in
            let progress = entry.durationMs > 0 ? Double(entry.positionMs) / Double(entry.durationMs) : 0
            return "\(entry.id)|\(Int(min(1, progress) * 10))"
        }.joined(separator: "\n")
    }

    /// Updates the Now Playing screen. The snapshot does not hold the player state, so it is
    /// rebuilt by the listening history that playback writes, not here.
    public func notifyPlaybackChanged() {
        guard isCarConnected else { return }
        NotificationCenter.default.post(
            name: BayaanCarPlayNotifications.playbackStateDidUpdate,
            object: self
        )
    }

    // MARK: - Surah Rows

    /// The Surahs tab lists each surah once, under the juz where it starts. `juz30Groups` repeats
    /// the long ones and only stands in when there is nothing else.
    static func surahTabGroups(_ snapshot: CarSnapshotModel) -> [CarJuzGroupModel] {
        snapshot.juzGroups.isEmpty ? snapshot.juz30Groups : snapshot.juzGroups
    }

    static func surahRowTitle(_ surah: CarSurahModel, language: LanguageCode) -> String {
        let number = ListeningFormatting.localizeDigits("\(surah.id)", language: language)
        let name = language == .ar && !surah.nameArabic.isEmpty ? surah.nameArabic : surah.name
        return "\(number). \(name)"
    }

    /// The line under a surah in a reciter's list: the translation in English, nothing in Arabic,
    /// marked when the surah is downloaded.
    static func reciterSurahDetail(
        _ surah: CarSurahModel,
        isDownloaded: Bool,
        downloadedLabel: String,
        language: LanguageCode
    ) -> String? {
        let translation = language == .ar ? "" : surah.translation
        guard isDownloaded else { return translation.isEmpty ? nil : translation }
        return translation.isEmpty ? downloadedLabel : "↓ \(translation)"
    }

    // MARK: - Reciter Rows

    /// The "Play with" row of a surah: the top reciter, in the rewayah last used with them when
    /// it has the surah, else their fullest one that does.
    static func surahShortcut(
        surahId: UInt16,
        in snapshot: CarSnapshotModel
    ) -> (reciter: CarReciterModel, rewayah: CarRewayahModel)? {
        guard let reciter = snapshot.reciters.first(where: { $0.id == snapshot.topReciterId }) else { return nil }
        let holding = reciter.rewayat.filter { $0.surahIds.isEmpty || $0.surahIds.contains(surahId) }
        let lastUsed = topRewayatId(snapshot)
        let fullest = holding.max { $0.surahIds.count < $1.surahIds.count }
        guard let rewayah = holding.first(where: { $0.id == lastUsed }) ?? fullest else { return nil }
        return (reciter, rewayah)
    }

    /// The reciter whose bundled photo stands in for the initials on this row.
    static func reciterPhotoName(of item: CarItemModel) -> String? {
        guard case .browse(.reciter) = item.action else { return nil }
        return item.title
    }

    /// The colour of a playlist tile.
    static func playlistTileHex(_ hex: String?) -> String {
        guard let hex, hex.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil else {
            return "#6366F1"
        }
        return hex
    }

    /// The text of an initials tile. Rust already sends initials, so they are not split again.
    static func monogramText(_ label: String) -> String {
        let text = label.trimmingCharacters(in: .whitespacesAndNewlines).prefix(3)
        return text.isEmpty ? "B" : text.uppercased()
    }

    // MARK: - Siri Vocabulary

    /// Teaches Siri the reciter and playlist names on phones that never meet a car. While a car
    /// is connected, every new snapshot does this.
    public func scheduleVocabularyDonation(delayMilliseconds: UInt64 = 5_000) {
        donationTask?.cancel()
        donationTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int64(delayMilliseconds)))
            guard !Task.isCancelled, let self, !self.isCarConnected else { return }
            #if os(iOS) && canImport(Intents)
            guard BayaanCarSiriHandler.isSiriEnabled else { return }
            #endif
            let engineRef = self.engine
            let snapshot = await Task.detached(priority: .utility) {
                try? engineRef.carBuildSnapshot(time: .now())
            }.value
            guard !Task.isCancelled, let snapshot else { return }
            self.donateVocabulary(snapshot)
        }
    }

    /// The names themselves, so that a rename is donated too.
    static func vocabularyKey(_ voice: CarVoiceSearchMetadataModel) -> String {
        (voice.reciterVocabulary + ["#"] + voice.playlistVocabulary).joined(separator: "|")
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
        guard let reciter = try? engine.reciter(id: reciterId),
              let rewayah = Self.rewayah(of: reciter, id: rewayatId)
        else { return }
        // The whole rewayah is queued, rotated to start at the chosen surah.
        let surahIds = Self.availableSurahIds(rewayah)
        guard let start = surahIds.firstIndex(of: surahId) else { return }
        let ordered = Array(surahIds[start...]) + Array(surahIds[..<start])
        let tracks = ordered.compactMap { buildTrack(surahId: $0, reciter: reciter, rewayah: rewayah) }
        guard let first = tracks.first, first.surah == surahId else { return }

        var startPositionMs: UInt64 = 0
        if let startAt {
            let plannedMs = startAt.isFinite && startAt > 0 ? UInt64((startAt * 1_000).rounded()) : 0
            startPositionMs = resumePositionMs(
                for: first,
                of: reciter,
                requestedAs: reciterId,
                plannedMs: plannedMs,
                player: player
            )
        }
        startQueue(tracks, startPositionMs: startPositionMs, player: player)
    }

    private func playPlaylist(
        playlistId: String,
        isSystem: Bool,
        startIndex: UInt32,
        player: BayaanAudioPlayer
    ) {
        if isSystem {
            let snapshot = latestSnapshot ?? refreshSnapshot(allowWhenDisconnected: true)
            guard let snapshot,
                  let spec = snapshot.systemPlaylists.first(where: { $0.id == playlistId })
            else { return }
            // Same reciter, rewayah and surah filter as the Rust snapshot, so `startIndex`
            // points at the row the car is showing.
            let topReciterId = snapshot.topReciterId ?? BayaanAudioPlayer.defaultReciterId
            guard let reciter = try? engine.reciter(id: topReciterId),
                  let rewayah = Self.rewayah(of: reciter, id: Self.topRewayatId(snapshot))
            else { return }
            let available = Set(Self.availableSurahIds(rewayah))
            let tracks = spec.surahIds
                .filter { available.contains($0) }
                .compactMap { buildTrack(surahId: $0, reciter: reciter, rewayah: rewayah) }
            startQueue(tracks, startIndex: startIndex, player: player)
            return
        }

        // The database lists newest first; the car list is ascending with ties in database order.
        let items = ((try? engine.listPlaylistTracks(playlistId: playlistId)) ?? [])
            .filter { $0.userRecitationId == nil }
            .enumerated()
            .sorted { ($0.element.orderIndex, $0.offset) < ($1.element.orderIndex, $1.offset) }
            .map(\.element)
        let tracks = items.compactMap { item in
            buildListTrack(surahId: item.surahNumber, reciterId: item.reciterId, rewayatId: item.rewayatId)
        }
        startQueue(tracks, startIndex: startIndex, player: player)
    }

    private func playLoved(shuffle: Bool, startIndex: UInt32, player: BayaanAudioPlayer) {
        let favorites = ((try? engine.listFavoriteSurahs()) ?? []).filter { $0.userRecitationId == nil }
        let tracks = favorites.compactMap { fav in
            buildListTrack(surahId: fav.surahNumber, reciterId: fav.reciterId, rewayatId: fav.rewayatId)
        }
        if shuffle {
            startQueue(tracks.shuffled(), player: player)
        } else {
            startQueue(tracks, startIndex: startIndex, player: player)
        }
    }

    private func playDownloads(startIndex: UInt32, player: BayaanAudioPlayer) {
        let downloads = (try? engine.listDownloadedSurahs()) ?? []
        let tracks = downloads.compactMap { dl in
            buildListTrack(
                surahId: dl.surahNumber,
                reciterId: dl.reciterId,
                rewayatId: dl.rewayatId,
                localPath: dl.localPath
            )
        }
        startQueue(tracks, startIndex: startIndex, player: player)
    }

    private func playUploads(startIndex: UInt32, player: BayaanAudioPlayer) {
        let uploads = playableUploads()
        guard let first = uploads.first else { return }
        let target = Int(startIndex) < uploads.count ? uploads[Int(startIndex)] : first
        let tracks = uploads.compactMap { uploadTrack($0) }
        // An upload whose file is gone has a row but no track, so the row is found by its id.
        guard let index = tracks.firstIndex(where: { $0.id == "upload-\(target.id)" }) else { return }
        startQueue(tracks, startIndex: UInt32(index), player: player)
    }

    private func resumeListening(recitationId: String?, player: BayaanAudioPlayer) {
        let history = listeningHistory()
        let uploads = playableUploads()
        if let recitationId {
            guard let upload = uploads.first(where: { $0.id == recitationId }) else { return }
            let entry = history.first { $0.isUserUpload && $0.userRecitationId == recitationId }
            resumeUpload(upload, saved: entry, player: player)
            return
        }
        // The first Jump back in row, whatever is loaded: adhkar and Mushaf audio have no row.
        let uploadsById = Dictionary(uploads.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for entry in history {
            if entry.isUserUpload {
                guard let upload = entry.userRecitationId.flatMap({ uploadsById[$0] }) else { continue }
                resumeUpload(upload, saved: entry, player: player)
                return
            }
            guard let surahNumber = entry.surahNumber else { continue }
            playSurah(
                reciterId: entry.reciterId,
                rewayatId: entry.rewayatId ?? "",
                surahId: surahNumber,
                startAt: Double(entry.positionMs) / 1_000,
                player: player
            )
            return
        }
        if player.mainPlayerTrack != nil {
            player.playMainPlayer()
        } else {
            playRandom(player: player)
        }
    }

    private func resumeUpload(_ upload: UserUploadRecord, saved: ListeningHistoryRecord?, player: BayaanAudioPlayer) {
        // Titled and credited as on its row.
        var listed = upload
        listed.title = uploadTitle(upload)
        let reciter = upload.reciterId.flatMap { try? engine.reciter(id: $0) }
        let state = player.playbackState
        let isCurrent = state.currentTrack?.id == "upload-\(upload.id)" && state.status != .ended
        let savedMs = saved.map {
            HomeRecents.resumePositionMs(positionMs: $0.positionMs, durationMs: $0.durationMs)
        } ?? 0
        _ = player.playUploadedRecitation(
            listed,
            reciterName: uploadArtist(upload, reciter: reciter),
            startPositionMs: isCurrent ? state.positionMs : savedMs
        )
    }

    private func playRandom(player: BayaanAudioPlayer) {
        let seed = Int64(Date().timeIntervalSince1970 * 1_000) ^ Int64.random(in: 1 ... 999_999)
        let picks = (try? engine.pickRandomRecitations(count: Self.randomQueueCount, seed: seed)) ?? []
        let tracks = picks.compactMap { pick in
            buildListTrack(surahId: pick.surahId, reciterId: pick.reciterId, rewayatId: pick.rewayatId)
        }
        startQueue(tracks, player: player)
    }

    // MARK: - Queue Building (`resolveCarRequest.ts`)

    private static let randomQueueCount: UInt32 = 15

    private func startQueue(
        _ tracks: [AudioTrack],
        startIndex: UInt32 = 0,
        startPositionMs: UInt64 = 0,
        player: BayaanAudioPlayer
    ) {
        guard !tracks.isEmpty else { return }
        player.loadQueue(
            source: .main,
            tracks: tracks,
            startIndex: Int(startIndex) < tracks.count ? startIndex : 0,
            autoPlay: true,
            startPositionMs: startPositionMs,
            allowAutoResume: false
        )
    }

    /// Where a resume starts. A row's own position is as old as the row, so the player's
    /// position wins, then the listening history, then the row (`liveResumePosition`).
    private func resumePositionMs(
        for track: AudioTrack,
        of reciter: CatalogReciter,
        requestedAs reciterId: String,
        plannedMs: UInt64,
        player: BayaanAudioPlayer
    ) -> UInt64 {
        let state = player.playbackState
        if let current = state.currentTrack,
           current.source == .main,
           !current.id.hasPrefix("upload-"),
           current.surah == track.surah,
           current.reciterId == track.reciterId,
           current.rewayahId == track.rewayahId
        {
            return state.status == .ended ? 0 : state.positionMs
        }
        let rows = listeningHistory().filter { entry in
            !entry.isUserUpload
                && entry.surahNumber == track.surah
                && (entry.reciterId == reciter.id || entry.reciterId == reciterId)
        }
        // The row behind a card may name no rewayah, or one the reciter no longer has.
        let known = Set(reciter.rewayat.map(\.id))
        let recent = rows.first { $0.rewayatId == track.rewayahId }
            ?? rows.first { !known.contains($0.rewayatId ?? "") }
        return recent.map {
            HomeRecents.resumePositionMs(positionMs: $0.positionMs, durationMs: $0.durationMs)
        } ?? plannedMs
    }

    /// As many rows as the Rust snapshot reads, so every card it shows is found here.
    private func listeningHistory() -> [ListeningHistoryRecord] {
        (try? engine.listListeningHistory(limit: 500)) ?? []
    }

    private func playableUploads() -> [UserUploadRecord] {
        ((try? engine.listUserUploads()) ?? []).filter {
            !$0.localPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// `CarSnapshotModel` has no field for it; the document the snapshot carries does.
    private static func topRewayatId(_ snapshot: CarSnapshotModel) -> String? {
        struct Document: Decodable { let topRewayatId: String? }
        return (try? JSONDecoder().decode(Document.self, from: Data(snapshot.snapshotJson.utf8)))?.topRewayatId
    }

    private static func availableSurahIds(_ rewayah: CatalogRewayatStream) -> [UInt16] {
        guard !rewayah.surahList.isEmpty else { return Array(1 ... 114) }
        return Set(rewayah.surahList.filter { (1 ... 114).contains($0) }).sorted()
    }

    /// The rewayah with `id`, else the reciter's fullest one (the first wins a tie).
    private static func rewayah(of reciter: CatalogReciter, id: String?) -> CatalogRewayatStream? {
        if let exact = reciter.rewayat.first(where: { $0.id == id }) {
            return exact
        }
        var best: CatalogRewayatStream?
        var bestCount = -1
        for candidate in reciter.rewayat {
            let count = availableSurahIds(candidate).count
            if count > bestCount {
                best = candidate
                bestCount = count
            }
        }
        return best
    }

    /// A row of a car list. Returns nil exactly where the snapshot leaves the row out, so that
    /// start indices stay aligned. The id check matters because the engine also resolves merged
    /// legacy reciter ids, which the snapshot does not list.
    private func buildListTrack(
        surahId: UInt16,
        reciterId: String?,
        rewayatId: String?,
        localPath: String? = nil
    ) -> AudioTrack? {
        guard let reciterId,
              let reciter = try? engine.reciter(id: reciterId),
              reciter.id == reciterId,
              let rewayah = Self.rewayah(of: reciter, id: rewayatId)
        else { return nil }
        return buildTrack(surahId: surahId, reciter: reciter, rewayah: rewayah, localPath: localPath)
    }

    private func buildTrack(
        surahId: UInt16,
        reciter: CatalogReciter,
        rewayah: CatalogRewayatStream,
        localPath: String? = nil
    ) -> AudioTrack? {
        guard let surah = try? engine.surah(number: surahId) else { return nil }
        let isArabic = engine.currentLanguage() == .ar
        let title = isArabic && !surah.nameArabic.isEmpty ? surah.nameArabic : surah.name
        let displayName = try? engine.reciterDisplayName(reciterId: reciter.id, arabic: isArabic)
        let artist = displayName.flatMap { $0.isEmpty ? nil : $0 } ?? reciter.name
        let serverUrl = rewayah.serverUrl
        let remoteUrl = (try? engine.buildSurahAudioUrlFromServer(
            serverUrl: serverUrl,
            rewayatId: rewayah.id,
            surah: surah.id
        )) ?? "\(serverUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/\(String(format: "%03d", surah.id)).mp3"

        return AudioTrack(
            id: "\(reciter.id)-\(rewayah.id)-\(surah.id)",
            source: .main,
            title: title,
            subtitle: rewayah.displayName,
            artist: artist,
            artworkUrl: reciter.imageUrl,
            url: remoteUrl,
            durationMs: UInt64(surah.versesCount) * 8_000,
            surah: surah.id,
            ayah: 1,
            localPath: localPath,
            reciterId: reciter.id,
            rewayahId: rewayah.id
        )
    }

    /// Nil when the file is gone. The title is the one on the upload's row.
    private func uploadTrack(_ upload: UserUploadRecord) -> AudioTrack? {
        guard let fileURL = BayaanAudioURLResolver.resolveUploadedRecitationURL(localPath: upload.localPath) else {
            return nil
        }
        let reciter = upload.reciterId.flatMap { try? engine.reciter(id: $0) }
        let artist = uploadArtist(upload, reciter: reciter)
        return AudioTrack(
            id: "upload-\(upload.id)",
            source: .main,
            title: uploadTitle(upload),
            subtitle: artist,
            artist: artist,
            artworkUrl: reciter?.imageUrl,
            url: fileURL.absoluteString,
            durationMs: upload.durationMs,
            surah: upload.surahNumber,
            ayah: upload.startVerse,
            localPath: fileURL.path,
            reciterId: upload.reciterId ?? upload.customReciterId,
            rewayahId: upload.rewayah
        )
    }

    private func uploadTitle(_ upload: UserUploadRecord) -> String {
        if upload.uploadType == .surah,
           let surahNumber = upload.surahNumber,
           let surah = try? engine.surah(number: surahNumber)
        {
            return M5Formatting.surahDisplayName(surah, language: engine.currentLanguage())
        }
        if upload.uploadType == .other, let title = upload.title, !title.isEmpty {
            return title
        }
        return (upload.originalFilename as NSString).deletingPathExtension
    }

    private func uploadArtist(_ upload: UserUploadRecord, reciter: CatalogReciter?) -> String {
        let language = engine.currentLanguage()
        if let reciter {
            return M5Formatting.reciterDisplayName(reciter, engine: engine, language: language)
        }
        if let customId = upload.customReciterId,
           let custom = ((try? engine.listCustomReciters()) ?? []).first(where: { $0.id == customId })
        {
            return custom.name
        }
        return UserAudioUpload.localizedPersonalRecordingLabel(engine: engine, language: language)
    }

    private func startPeriodicRefreshTimer() {
        periodicRefreshTask?.cancel()
        periodicRefreshTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                // 15-minute situational refresh while connected (`develop-ref/services/car/carSnapshot.ts`)
                try? await Task.sleep(for: .seconds(15 * 60))
                guard !Task.isCancelled, let self, self.isCarConnected else { break }
                _ = await self.refreshSnapshotAsync()
            }
        }
    }
}

// MARK: - CarPlay Tab Signatures (`CarTemplateBuilder.swift`)

/// What each CarPlay tab shows, so a snapshot refresh rebuilds only the tabs whose content
/// changed and the others keep their rows and scroll position.
enum BayaanCarTabSignature {
    /// Progress counts in tenths, the step at which the RN app rebuilds its snapshot.
    static func home(_ snapshot: CarSnapshotModel?) -> String {
        let sections = snapshot?.homeSections ?? []
        return sections.map { section in
            let rows = section.items.map { row in
                "\(item(row))|\(target(row))|\(Int(min(1, max(0, row.progress ?? 0)) * 10))"
            }
            return "\(section.id)|\(section.title)|\(section.style.rawValue)\n" + rows.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    static func library(_ snapshot: CarSnapshotModel?) -> String {
        (snapshot?.libraryItems ?? []).map(item).joined(separator: "\n")
    }

    static func reciters(_ snapshot: CarSnapshotModel?) -> String {
        let reciters = snapshot?.reciters ?? []
        return reciters.map { reciter in
            let rewayat = "\(reciter.rewayat.count)|\(reciter.rewayat.first?.name ?? "")"
            return "\(reciter.id)|\(reciter.name)|\(reciter.isFavorite)|\(reciter.artwork)|\(rewayat)"
        }.joined(separator: "\n")
    }

    static func surahs(_ snapshot: CarSnapshotModel?) -> String {
        guard let snapshot else { return "" }
        let groups = (snapshot.juz30Groups + snapshot.juzGroups).map { group in
            "\(group.number):\(group.title):\(group.surahIds)"
        }
        return groups.joined(separator: ",") + "|\(snapshot.surahs.count)|\(snapshot.surahArtworkBase)"
    }

    static func search(_ recents: [CarItemModel]) -> String {
        recents.map(item).joined(separator: "\n")
    }

    /// The Friday and bedtime cards keep their id and texts when the reciter behind them changes.
    private static func target(_ item: CarItemModel) -> String {
        guard case let .play(.surah(reciterId, rewayatId, surahId, _)) = item.action else { return "" }
        return "\(reciterId):\(rewayatId):\(surahId)"
    }

    private static func item(_ item: CarItemModel) -> String {
        "\(item.id)|\(item.title)|\(item.subtitle ?? "")|\(item.artwork)|\(item.isDownloaded)"
    }
}
