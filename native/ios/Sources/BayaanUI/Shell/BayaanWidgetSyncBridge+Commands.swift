import BayaanCoreModels
import Foundation

extension BayaanWidgetSyncBridge {
    /// Executes a single Rust-parsed `WidgetCommandModel` (shared by AppIntent command queue
    /// and `bayaan://widget-action?...` deep links).
    public func execute(command: WidgetCommandModel) {
        guard let player else { return }

        switch command {
        case let .setPlayback(playing):
            // Widgets, Control Center and Siri act on the Main player, as RN's do, never on the
            // adhkar or Mushaf one.
            if playing {
                restoreSavedSessionIfIdle(player)
                // Rust pauses the Mushaf player and stops the microphone even when it then finds
                // nothing to activate in Main, and Play would start the other player.
                guard (try? engine.audioQueueSnapshot(source: .main))?.tracks.isEmpty == false else { return }
                if player.activeChannel != .main {
                    player.dispatch(.activateSource(source: .main))
                }
                player.dispatch(.play)
            } else if player.activeChannel == .main {
                player.dispatch(.pause)
            }

        case let .playTrack(surahId, reciterId, rewayatId, ayah):
            let reciter: CatalogReciter?
            if let reciterId, !reciterId.isEmpty {
                guard let named = try? engine.reciter(id: reciterId) else { return }
                reciter = named
            } else {
                reciter = defaultCommandReciter()
            }
            // A row tap goes on instead of starting over: in the queue, else from its recent card.
            if ayah == nil, let reciter,
               continueRow(surahId: surahId, reciter: reciter, rewayatId: rewayatId, player: player)
            {
                return
            }
            playSurahTrack(
                surahId: surahId,
                reciter: reciter,
                rewayatId: rewayatId,
                ayah: ayah,
                usesDefaultReciter: reciterId?.isEmpty != false,
                player: player
            )

        case let .playReciter(reciterId):
            playReciterDefaultSurah(reciterId: reciterId, player: player)

        case let .playPlaylist(playlistId, itemId):
            playWidgetPlaylist(playlistId: playlistId, itemId: itemId, player: player)

        case let .startBedtime(surahId, reciterId, sleepMinutes, ambient):
            let chosen = reciterId.flatMap { try? engine.reciter(id: $0) }
            playSurahTrack(
                surahId: surahId,
                reciter: chosen ?? defaultCommandReciter(),
                rewayatId: nil,
                ayah: nil,
                usesDefaultReciter: chosen == nil,
                player: player
            )
            if sleepMinutes > 0 {
                player.setSleepTimer(minutes: Int(sleepMinutes))
            }
            if let ambient, let track = AmbientSoundTrack(rawValue: ambient.rawValue) {
                // As the in-app picker does: enabling the track alone keeps its lower mix level.
                player.ambientMixer.selectSingleTrack(track)
            }

        case let .playAdhkar(superId, dhikrId):
            let store = AdhkarPlaybackCoordinator.shared
            restoreSavedSessionIfIdle(player)
            store.bindGlobalPlayer(player, engine: engine)
            store.playFromWidget(listId: superId, dhikrId: dhikrId, engine: engine, player: player)

        case let .setAdhkarPlayback(playing):
            let store = AdhkarPlaybackCoordinator.shared
            restoreSavedSessionIfIdle(player)
            store.bindGlobalPlayer(player, engine: engine)
            // Without a session there is nothing to resume, as in RN; loading counts as playing.
            if let session = store.session, (session.status != .paused) != playing {
                store.toggle(engine: engine, player: player)
            }
        }
    }

    // MARK: - Playback Execution Helpers (Thin Delegation to Rust + BayaanAudioPlayer)

    /// Without a window nothing else restores the saved Quran session, and the root view cannot do
    /// it later once adhkar audio is loaded.
    private func restoreSavedSessionIfIdle(_ player: BayaanAudioPlayer) {
        guard player.playbackState.currentTrack == nil, player.playbackState.activeSource == nil else { return }
        player.restorePersistedSessionIfNeeded()
    }

    /// A surah that is still to come in the Main queue is played there, which keeps the queue; one
    /// on a Continue Listening card goes on with the rest of its rewayah (`upNextIndexOf`,
    /// `findRecent` and `resumeRecent` in RN). Only a card gives a position. `false` when neither.
    private func continueRow(
        surahId: UInt16,
        reciter: CatalogReciter,
        rewayatId: String?,
        player: BayaanAudioPlayer
    ) -> Bool {
        restoreSavedSessionIfIdle(player)
        // Older surahs of a reciter have no card.
        let card = HomeRecents.collapse(allListeningHistory()).first {
            !$0.isUserUpload && $0.reciterId == reciter.id && $0.surahNumber == surahId
                && ($0.rewayatId ?? "") == (rewayatId ?? "")
        }
        let positionMs = card.map { cardPositionMs($0, player: player) } ?? 0

        if let queue = try? engine.audioQueueSnapshot(source: .main),
           let index = queue.tracks.indices.dropFirst(Int(queue.currentIndex) + 1).first(where: {
               let track = queue.tracks[$0]
               return !track.id.hasPrefix("upload-") && track.surah == surahId
                   && track.reciterId == reciter.id && (track.rewayahId ?? "") == (rewayatId ?? "")
           })
        {
            player.loadQueue(
                source: .main,
                tracks: queue.tracks,
                startIndex: UInt32(index),
                autoPlay: true,
                startPositionMs: positionMs,
                allowAutoResume: false
            )
            return true
        }

        guard let card else { return false }
        // A card whose rewayah is gone plays nothing rather than another recitation, as in RN.
        HomeRecents.resume(
            surahId: surahId,
            reciter: reciter,
            rewayatId: card.rewayatId,
            startPositionMs: positionMs,
            engine: engine,
            player: player,
            language: engine.currentLanguage()
        )
        return true
    }

    /// The live position when the card's recitation is the current track, else the saved one.
    private func cardPositionMs(_ card: ListeningHistoryRecord, player: BayaanAudioPlayer) -> UInt64 {
        if let current = player.playbackState.currentTrack,
           current.source == .main,
           !current.id.hasPrefix("upload-"),
           current.surah == card.surahNumber,
           current.reciterId == card.reciterId,
           (current.rewayahId ?? "") == (card.rewayatId ?? ""),
           player.playbackState.status != .ended
        {
            return player.timeClock.positionMs
        }
        return HomeRecents.resumePositionMs(positionMs: card.positionMs, durationMs: card.durationMs)
    }

    /// The widgets list a card however many later rows other reciters have, so no newest-rows limit.
    private func allListeningHistory() -> [ListeningHistoryRecord] {
        (try? engine.listListeningHistory(limit: .max)) ?? []
    }

    /// The catalog surahs heard from a reciter, newest first.
    private func listeningHistory(reciterId: String?) -> [ListeningHistoryRecord] {
        guard let reciterId else { return [] }
        return allListeningHistory().filter { $0.reciterId == reciterId && !$0.isUserUpload && $0.surahNumber != nil }
    }

    /// The reciter of a command that names none: the user's default, else the built-in one.
    private func defaultCommandReciter() -> CatalogReciter? {
        let savedId = (try? engine.getAppSettings())?.defaultReciterId?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let savedId, !savedId.isEmpty, let saved = try? engine.reciter(id: savedId) {
            return saved
        }
        return try? engine.reciter(id: BayaanAudioPlayer.defaultReciterId)
    }

    /// `rewayatForSurah` in `handleWidgetCommand.ts`: the fullest rewayah that has the surah, as a
    /// reciter's first one can hold a few surahs in another reading (Mishary's has 6). A command
    /// with an ayah carries a Hafs verse number, so it prefers a Hafs one. The default reciter lists
    /// Hafs first (`withHafsFirst` in `reciterStore.ts`), which decides between equally full ones.
    static func rewayahForCommand(
        _ reciter: CatalogReciter,
        surah: UInt16,
        rewayatId: String?,
        hasAyah: Bool,
        hafsFirst: Bool = false
    ) -> CatalogRewayatStream? {
        if let rewayatId, let exact = reciter.rewayat.first(where: { $0.id == rewayatId }) {
            return exact
        }
        var rewayat = reciter.rewayat
        if hafsFirst, let index = rewayat.firstIndex(where: { $0.slug == "hafs" }) {
            rewayat.insert(rewayat.remove(at: index), at: 0)
        }
        let withSurah = rewayat.filter { $0.surahList.contains(surah) }
        let hafs = hasAyah ? withSurah.filter { $0.slug == "hafs" } : []
        return fullestRewayah(hafs.isEmpty ? withSurah : hafs) ?? rewayat.first
    }

    /// The first of the largest; `max(by:)` would return the last.
    private static func fullestRewayah(_ rewayat: [CatalogRewayatStream]) -> CatalogRewayatStream? {
        guard var best = rewayat.first else { return nil }
        for candidate in rewayat.dropFirst() where candidate.surahTotal > best.surahTotal {
            best = candidate
        }
        return best
    }

    /// Plays one surah from `ayah`, else from its start. A `nil` reciter means the catalog is not
    /// available.
    private func playSurahTrack(
        surahId: UInt16,
        reciter: CatalogReciter?,
        rewayatId: String?,
        ayah: UInt16?,
        usesDefaultReciter: Bool = false,
        player: BayaanAudioPlayer
    ) {
        let clampedSurah = max(UInt16(1), min(UInt16(114), surahId))
        guard let surah = try? engine.surah(number: clampedSurah) else { return }

        let rewayah = reciter.flatMap {
            Self.rewayahForCommand(
                $0,
                surah: clampedSurah,
                rewayatId: rewayatId,
                hasAyah: ayah != nil,
                hafsFirst: usesDefaultReciter
            )
        }
        player.playSurah(
            surah,
            reciterId: reciter?.id ?? BayaanAudioPlayer.defaultReciterId,
            reciterName: reciter.map {
                M5Formatting.reciterDisplayName($0, engine: engine, language: engine.currentLanguage())
            } ?? BayaanAudioPlayer.defaultReciterName,
            rewayahId: rewayah?.id ?? BayaanAudioPlayer.defaultRewayahId,
            audioBaseUrl: rewayah?.serverUrl ?? BayaanAudioPlayer.defaultAudioServer,
            rewayahSubtitle: rewayah?.displayName,
            seekToAyah: ayah
        )
    }

    /// Plays the reciter's last surah, else Al-Fatihah, from the start.
    private func playReciterDefaultSurah(reciterId: String, player: BayaanAudioPlayer) {
        guard let reciter = try? engine.reciter(id: reciterId) else { return }
        var surahId = listeningHistory(reciterId: reciter.id).first?.surahNumber ?? 1
        // Some reciters have no recording of Al-Fatihah.
        if !reciter.rewayat.contains(where: { $0.surahList.contains(surahId) }) {
            surahId = Self.fullestRewayah(reciter.rewayat)?.surahList.first ?? surahId
        }
        playSurahTrack(surahId: surahId, reciter: reciter, rewayatId: nil, ayah: nil, player: player)
    }

    private func playWidgetPlaylist(playlistId: String, itemId: String?, player: BayaanAudioPlayer) {
        let playlists = (try? engine.listPlaylists()) ?? []
        guard let playlist = playlists.first(where: { $0.id == playlistId }) else { return }
        // The database lists newest first; the widget shows ascending, with ties in database order.
        let items = ((try? engine.listPlaylistTracks(playlistId: playlist.id)) ?? [])
            .enumerated()
            .sorted { ($0.element.orderIndex, $0.offset) < ($1.element.orderIndex, $1.offset) }
            .map(\.element)
        guard !items.isEmpty else { return }
        let hasUploads = items.contains { $0.userRecitationId?.isEmpty == false }
        let uploads = hasUploads ? ((try? engine.listUserUploads()) ?? []) : []

        var tracks: [AudioTrack] = []
        tracks.reserveCapacity(items.count)

        var startIndex = 0
        for item in items {
            guard let track = makePlaylistTrack(item, uploads: uploads) else { continue }
            if let itemId, item.id == itemId {
                startIndex = tracks.count
            }
            tracks.append(track)
        }
        guard !tracks.isEmpty else { return }

        // Rotate queue so tapped `itemId` plays immediately while preserving playlist wrap-around.
        if startIndex > 0, startIndex < tracks.count {
            let head = Array(tracks[startIndex...])
            let tail = Array(tracks[..<startIndex])
            tracks = head + tail
        }
        // RN plays the first track from its start, not from a saved position.
        player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true, allowAutoResume: false)
    }

    /// `trackForItem` in `contentCommands.ts`: `nil` when the item's upload or reciter is gone, so
    /// the item is skipped and never played by someone else.
    private func makePlaylistTrack(_ item: PlaylistTrackRecord, uploads: [UserUploadRecord]) -> AudioTrack? {
        if let uploadId = item.userRecitationId, !uploadId.isEmpty {
            guard let upload = uploads.first(where: { $0.id == uploadId }) else { return nil }
            return UploadTrackBuilder(engine: engine).track(for: upload)
        }
        return makeCatalogTrack(surahId: item.surahNumber, reciterId: item.reciterId, rewayatId: item.rewayatId)
    }

    private func makeCatalogTrack(surahId: UInt16, reciterId: String, rewayatId: String?) -> AudioTrack? {
        guard let surah = try? engine.surah(number: surahId),
              let reciter = try? engine.reciter(id: reciterId),
              let rewayah = reciter.rewayat.first(where: { $0.id == rewayatId })
              ?? reciter.rewayat.first(where: { $0.surahList.contains(surahId) })
              ?? reciter.rewayat.first
        else { return nil }
        let serverUrl = rewayah.serverUrl
        let urlString = (try? engine.buildSurahAudioUrlFromServer(
            serverUrl: serverUrl,
            rewayatId: rewayah.id,
            surah: surah.id
        )) ?? "\(serverUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/\(String(format: "%03d", surah.id)).mp3"

        return AudioTrack(
            id: "\(reciter.id)-\(rewayah.id)-\(surah.id)",
            source: .main,
            title: M5Formatting.surahDisplayName(surah, language: engine.currentLanguage()),
            subtitle: rewayah.displayName,
            artist: M5Formatting.reciterDisplayName(reciter, engine: engine, language: engine.currentLanguage()),
            url: urlString,
            durationMs: UInt64(surah.versesCount) * 8_000,
            surah: surah.id,
            ayah: 1,
            localPath: nil,
            reciterId: reciter.id,
            rewayahId: rewayah.id
        )
    }
}
