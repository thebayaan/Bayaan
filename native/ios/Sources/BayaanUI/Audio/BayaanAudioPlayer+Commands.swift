import BayaanCoreModels
import Foundation

extension BayaanAudioPlayer {
    // MARK: - Core Dispatch & Remote Command Routing

    func handleRemoteCommand(_ command: PlayerCommand) {
        // CarPlay iOS parity (`LockScreenService.skipMushafVerseIfHeld`): route Next/Prev directly
        // to Mushaf verse stepping whenever Mushaf holds the lock screen in car mode.
        if carMode, command == .skipNext || command == .skipPrevious {
            if skipMushafVerseIfHeld(forward: command == .skipNext) {
                return
            }
        }
        dispatch(command)
    }

    public func dispatch(_ command: PlayerCommand) {
        // Before Play loads the surah at 0.
        takeWaitingCue()
        listeningAnalytics.willDispatch(command, on: self)
        switch command {
        case .seekTo, .stop:
            pendingRepeatStudioInitialSeekSurah = nil
            pendingStartVerse = nil
        case let .setRate(rate) where !readerOwnsPlayback:
            let clamped = BayaanPlaybackConstants.clampedRate(rate)
            persistedPlaybackRate = clamped
            persistPlaybackSpeedToEngine(clamped)
        case let .setRepeatMode(mode):
            // Only Main has a saved repeat mode; Mushaf and adhkar repeat on their own.
            if mode != .ayahRange, playbackState.activeSource == nil || isMainPlayerActive {
                persistedRepeatMode = mode
                persistRepeatModeToEngine(mode)
            }
        case .play, .togglePlayPause, .skipNext, .skipPrevious:
            silentRestoreAwaitingPlay = false
        default:
            break
        }
        let wasMainBeforeStop: Bool = {
            if case .stop = command {
                return playbackState.activeSource == .main
            }
            return false
        }()
        // Flush live listening position BEFORE pausing, stopping, or switching tracks so
        // resuming later ALWAYS picks up cleanly where the user left off.
        switch command {
        case .pause, .stop, .skipNext, .skipPrevious, .togglePlayPause:
            persistCurrentTrackProgress(force: true)
        case let .seekTo(positionMs):
            persistCurrentTrackProgress(force: true, overridePositionMs: positionMs)
        default:
            break
        }
        if let unified = try? engine.audioUnifiedDispatchM4(command: command) {
            applyOwnedUnifiedTransition(unified)
            switch command {
            case .skipNext, .skipPrevious, .stop:
                refreshQueueSnapshotIfNeeded(for: unified.activeChannel)
            default:
                break
            }
        } else if let unified = try? engine.audioUnifiedDispatch(command: command) {
            applyOwnedUnifiedTransition(unified)
        } else {
            let transition = engine.audioDispatch(command: command)
            apply(transition)
        }
        takeWaitingCue()
        // When idle (`activeSource == nil`), Rust ignores `.setRate` / `.setRepeatMode`; re-project
        // so UI & observers immediately see the newly persisted preference even before a queue loads.
        if playbackState.activeSource == nil {
            switch command {
            case .setRate, .setRepeatMode:
                let current = playbackState
                setPlaybackState(current, immediateClock: false)
                syncMiniPlayerMetadata(from: current)
            default:
                break
            }
        }
        if wasMainBeforeStop {
            clearPersistedMainSession()
        } else {
            switch command {
            case .skipNext, .skipPrevious, .setRate, .setRepeatMode, .play, .pause, .togglePlayPause:
                if !suppressLockScreenForSilentRestore && playbackState.activeSource == .main {
                    persistMainSessionSnapshot()
                }
            default:
                break
            }
        }
    }

    func syncPersistedRateAndRepeatIntoActiveMainIfNeeded() {
        guard playbackState.activeSource == .main else { return }
        if abs(playbackState.playbackRate - persistedPlaybackRate) > 0.01 {
            if let unified = try? engine.audioUnifiedDispatchM4(command: .setRate(rate: persistedPlaybackRate)) {
                applyOwnedUnifiedTransition(unified)
            } else if let unified = try? engine.audioUnifiedDispatch(command: .setRate(rate: persistedPlaybackRate)) {
                applyOwnedUnifiedTransition(unified)
            } else {
                apply(engine.audioDispatch(command: .setRate(rate: persistedPlaybackRate)))
            }
        }
        // Off is pushed too: Rust keeps the channel's mode through Clear Cache and a change made while idle.
        if !repeatStudio.isActive,
           persistedRepeatMode != .ayahRange,
           playbackState.repeatMode != .ayahRange || persistedRepeatMode != .off,
           playbackState.repeatMode != persistedRepeatMode
        {
            if let unified = try? engine.audioUnifiedDispatchM4(command: .setRepeatMode(mode: persistedRepeatMode)) {
                applyOwnedUnifiedTransition(unified)
            } else if let unified = try? engine.audioUnifiedDispatch(command: .setRepeatMode(mode: persistedRepeatMode)) {
                applyOwnedUnifiedTransition(unified)
            } else {
                apply(engine.audioDispatch(command: .setRepeatMode(mode: persistedRepeatMode)))
            }
        }
    }

    /// Playback starts at `startPositionMs`, 0 unless the caller resumes something (RN `updateQueue`).
    /// `allowAutoResume` looks the saved position up, for a resume that does not know it.
    public func loadQueue(
        source: AudioSourceKind,
        tracks: [AudioTrack],
        startIndex: UInt32 = 0,
        autoPlay: Bool = true,
        startPositionMs: UInt64 = 0,
        allowAutoResume: Bool = false,
        recordListeningPlay: Bool = true
    ) {
        let previousActiveSource = playbackState.activeSource
        if source == .main {
            waitingCue = nil
            // Save the outgoing track's progress before replacing the main queue.
            if recordListeningPlay {
                persistCurrentTrackProgress(force: true)
            }
            queueTracks = tracks
            silentRestoreAwaitingPlay = false
        }

        var tracks = tracks
        var targetTrack: AudioTrack? = tracks.indices.contains(Int(startIndex))
            ? tracks[Int(startIndex)]
            : nil
        var resolvedStartPositionMs = startPositionMs
        if source == .main, let track = targetTrack {
            let start = mainStart(of: track, requestedMs: startPositionMs, allowAutoResume: allowAutoResume)
            resolvedStartPositionMs = start.positionMs
            if start.track != track {
                targetTrack = start.track
                tracks[Int(startIndex)] = start.track
                queueTracks = tracks
            }
        }

        if source != .ambient {
            let shouldStageTimingForSource = source != .mushaf
                || autoPlay
                || previousActiveSource != .main
            if shouldStageTimingForSource {
                activeTrackDurationMs = targetTrack?.durationMs ?? 0
                pendingInitialStartPositionMs = resolvedStartPositionMs
            }
        }
        loadQueueUnified(
            source: source,
            tracks: tracks,
            startIndex: startIndex,
            autoPlay: autoPlay
        )
        if resolvedStartPositionMs > 0 {
            // Rust starts every load at 0; a later resume reloads the track at Rust's position.
            _ = try? engine.audioUnifiedSyncPositionMs(source: source, positionMs: resolvedStartPositionMs)
            if playbackState.activeSource == source {
                livePositionMs = resolvedStartPositionMs
                timeClock.update(positionMs: resolvedStartPositionMs, durationMs: effectiveDurationMs, immediate: true)
            }
            pendingInitialStartPositionMs = 0
        }
        if source == .main {
            if !suppressLockScreenForSilentRestore {
                syncPersistedRateAndRepeatIntoActiveMainIfNeeded()
            }
            refreshQueueSnapshot(source: .main)
            if recordListeningPlay, let targetTrack {
                persistTrackProgressRecord(
                    track: targetTrack,
                    positionMs: resolvedStartPositionMs,
                    // Catalogue tracks carry a guess (verses x 8 s); 0 keeps the saved duration.
                    durationMs: targetTrack.id.hasPrefix("upload-") ? targetTrack.durationMs ?? 0 : 0,
                    incrementPlays: true
                )
            }
            if !suppressLockScreenForSilentRestore {
                persistMainSessionSnapshot(overridePositionMs: resolvedStartPositionMs)
            }
        } else if source == .mushaf && playbackState.activeSource == .mushaf {
            refreshQueueSnapshot(source: .mushaf)
        }
    }

    /// Where a track of Main starts, and the track to load there.
    func mainStart(
        of track: AudioTrack,
        requestedMs: UInt64,
        allowAutoResume: Bool
    ) -> (track: AudioTrack, positionMs: UInt64) {
        var positionMs = requestedMs
        if positionMs == 0, allowAutoResume {
            // A finished surah is saved as 0.
            let saved = savedPositionMs(for: track)
            if saved >= 2_000 { positionMs = saved }
        }
        // A card of a finished recitation gives its full length as the place to go on from.
        if isSavedEnd(positionMs, of: track) { positionMs = 0 }
        // A catalogue duration is a guess (verses x 8 s). A start beyond it proves it too short, and it
        // would clamp the position and save the surah as finished.
        if !track.id.hasPrefix("upload-"),
           let estimate = track.durationMs,
           positionMs > 0,
           positionMs + 3_000 >= estimate
        {
            return (Self.track(track, durationMs: nil), positionMs)
        }
        return (track, positionMs)
    }

    static func track(_ track: AudioTrack, durationMs: UInt64?) -> AudioTrack {
        AudioTrack(
            id: track.id,
            source: track.source,
            title: track.title,
            subtitle: track.subtitle,
            artist: track.artist,
            artworkUrl: track.artworkUrl,
            url: track.url,
            durationMs: durationMs,
            surah: track.surah,
            ayah: track.ayah,
            localPath: track.localPath,
            reciterId: track.reciterId,
            rewayahId: track.rewayahId
        )
    }

    /// Takes deleted uploads out of Main's queue (`forgetDeletedUploads.ts`). A current one gives way to the
    /// next track; Mushaf and adhkar audio is left alone.
    public func purgeDeletedUploads(uploadIds: Set<String>, filePaths: Set<String> = []) {
        guard !uploadIds.isEmpty || !filePaths.isEmpty else { return }
        let normalizedPaths = Set(filePaths.map { URL(fileURLWithPath: $0).standardizedFileURL.path })
        let deletedFilenames = Set(filePaths.map { URL(fileURLWithPath: $0).lastPathComponent }.filter { !$0.isEmpty })

        func matchesDeletedUpload(_ track: AudioTrack) -> Bool {
            if uploadIds.contains(where: { track.id == "upload-\($0)" || track.id == $0 }) {
                return true
            }
            let fileUrl = URL(string: track.url).flatMap { $0.isFileURL ? $0 : nil }
            let local = track.localPath.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            return [local, fileUrl].compactMap { $0 }.contains { url in
                normalizedPaths.contains(url.standardizedFileURL.path)
                    // The app container can move; only an upload is known by its file name alone.
                    || (track.id.hasPrefix("upload-") && deletedFilenames.contains(url.lastPathComponent))
            }
        }

        for uploadId in uploadIds {
            savedPositionsByKey["upload-\(uploadId)"] = nil
        }

        if let snapshot = try? engine.audioQueueSnapshot(source: .main) {
            let current = Int(snapshot.currentIndex)
            let matches = snapshot.tracks.indices.filter { matchesDeletedUpload(snapshot.tracks[$0]) }
            // The current track goes last, so that the queue moves on to a track that stays.
            var order = Array(matches.filter { $0 != current }.reversed())
            if matches.contains(current) {
                order.append(current - matches.filter { $0 < current }.count)
            }
            for index in order {
                if let transition = try? engine.audioQueueRemove(source: .main, index: UInt32(index)) {
                    applyOwnedUnifiedTransition(transition)
                }
            }
            if !matches.isEmpty {
                // Otherwise `queueTracks` holds the Mushaf queue.
                if playbackState.activeSource != .mushaf || mushafState.active {
                    refreshQueueSnapshot(source: .main)
                }
                syncCuedMainTrack()
                if matches.count == snapshot.tracks.count {
                    clearPersistedMainSession()
                } else if isMainPlayerActive {
                    persistMainSessionSnapshot()
                }
            }
        }
        // Main saves no snapshot while another source plays.
        if !isMainPlayerActive {
            removeFromPersistedSession(where: matchesDeletedUpload)
        }
    }

    func loadQueueUnified(
        source: AudioSourceKind,
        tracks: [AudioTrack],
        startIndex: UInt32,
        autoPlay: Bool
    ) {
        if let unified = try? engine.audioUnifiedLoadQueueM4(
            source: source,
            tracks: tracks,
            startIndex: startIndex,
            autoPlay: autoPlay
        ) {
            applyOwnedUnifiedTransition(unified)
        } else if let unified = try? engine.audioUnifiedLoadQueue(
            source: source,
            tracks: tracks,
            startIndex: startIndex,
            autoPlay: autoPlay
        ) {
            applyOwnedUnifiedTransition(unified)
        } else {
            let transition = engine.audioLoadQueue(
                source: source,
                tracks: tracks,
                startIndex: startIndex,
                autoPlay: autoPlay
            )
            apply(transition)
        }
        if source == .main {
            syncCuedMainTrack()
        }
    }

    public static let defaultReciterId = "b3bca7d8-b004-4511-b46e-f3527f6b1f67"
    public static let defaultReciterName = "Mishary Alafasi"
    public static let defaultRewayahId = "5af2e1f8-8da2-47b1-adb4-ac0f2e33c246"
    public static let defaultAudioServer = "https://server8.mp3quran.net/afs"

    func localizedSurahTitle(_ surah: SurahMeta) -> String {
        if engine.currentLanguage() == .ar, !surah.nameArabic.isEmpty {
            return surah.nameArabic
        }
        return surah.name
    }

    func localizedReciterDisplayName(_ reciter: CatalogReciter) -> String {
        let isArabic = engine.currentLanguage() == .ar
        if let localized = try? engine.reciterDisplayName(reciterId: reciter.id, arabic: isArabic) {
            let trimmed = localized.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        if isArabic, let ar = reciter.nameArabic, !ar.isEmpty {
            return ar
        }
        return reciter.name
    }

    public func playSurah(
        _ surah: SurahMeta,
        reciterId: String? = nil,
        reciterName: String? = nil,
        rewayahId: String? = nil,
        audioBaseUrl: String? = nil,
        rewayahSubtitle: String? = nil,
        seekToAyah: UInt16? = nil,
        startPositionMs: UInt64 = 0
    ) {
        let resolved = resolvePreferredReciter(
            explicitReciterId: reciterId,
            forSurah: surah.id,
            preferTimestamps: false,
            preferMushafReciter: false
        )
        let effectiveReciterId = (reciterId?.isEmpty == false) ? reciterId! : resolved.reciterId
        let effectiveReciterName = (reciterName?.isEmpty == false) ? reciterName! : resolved.reciterName
        let effectiveRewayahId = (rewayahId?.isEmpty == false) ? rewayahId! : resolved.rewayahId
        let effectiveAudioBaseUrl = (audioBaseUrl?.isEmpty == false) ? audioBaseUrl! : resolved.audioBaseUrl

        let resolvedRewayahLabel = rewayahSubtitle ?? resolveCatalogRewayahDisplayName(
            reciterId: effectiveReciterId,
            rewayahId: effectiveRewayahId
        )
        let track = surahTrack(
            surah,
            reciterId: effectiveReciterId,
            reciterName: effectiveReciterName,
            rewayahId: effectiveRewayahId,
            audioBaseUrl: effectiveAudioBaseUrl,
            rewayahLabel: resolvedRewayahLabel
        )
        activeRewayatIdForTimings = effectiveRewayahId
        activeReciterRewayahNameForTimings = resolvedRewayahLabel
        loadQueue(
            source: .main,
            tracks: [track],
            startIndex: 0,
            autoPlay: true,
            startPositionMs: startPositionMs
        )
        loadLiveTimestamps(
            rewayahId: effectiveRewayahId,
            surah: surah.id,
            seekToAyah: seekToAyah,
            reciterRewayahName: resolvedRewayahLabel
        )
    }

    func surahTrack(
        _ surah: SurahMeta,
        reciterId: String,
        reciterName: String,
        rewayahId: String,
        audioBaseUrl: String,
        rewayahLabel: String?
    ) -> AudioTrack {
        let padded = String(format: "%03d", surah.id)
        let cleanBase = audioBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let remoteUrlString = (try? engine.buildSurahAudioUrlFromServer(
            serverUrl: audioBaseUrl,
            rewayatId: rewayahId,
            surah: surah.id
        )) ?? "\(cleanBase)/\(padded).mp3"
        let offlineURL = downloadedSurahURL(surah: surah.id, reciterId: reciterId, rewayatId: rewayahId)
        let catalogReciter = try? engine.reciter(id: reciterId)
        return AudioTrack(
            id: "\(reciterId)-\(rewayahId)-\(surah.id)",
            source: .main,
            title: localizedSurahTitle(surah),
            subtitle: rewayahLabel ?? surah.nameArabic,
            artist: reciterName,
            artworkUrl: catalogReciter?.imageUrl,
            url: remoteUrlString,
            durationMs: UInt64(surah.versesCount) * 8_000,
            surah: surah.id,
            ayah: 1,
            localPath: offlineURL?.path,
            reciterId: reciterId,
            rewayahId: rewayahId
        )
    }

    /// Plays `surah` strictly honoring the user's "Reciter choice" & "Default reciter" settings
    /// (`develop-ref/utils/surahPlaybackChoice.ts` 1:1):
    /// - `askEveryTime == true` -> always presents `.selectReciter(surahNumber:)`
    /// - `defaultReciterSelection == .useDefault` -> plays with user's configured default reciter
    /// - `defaultReciterSelection == .randomReciter` -> plays with a random reciter carrying `surah`
    /// - `defaultReciterSelection == .browseAll` -> presents the browse-for-this-surah screen
    /// - otherwise -> presents `.selectReciter(surahNumber:)`
    public func playSurahRespectingReciterChoice(
        _ surah: SurahMeta,
        sheetCoordinator: BayaanSheetCoordinator?,
        onNeedReciterPicker: (() -> Void)? = nil
    ) {
        let askPref = (try? engine.getPreference(key: "settings.askEveryTime")) ?? nil
        let askEveryTime = askPref != "0"
        let selectionRaw = (try? engine.getPreference(key: "settings.defaultReciterSelection")) ?? nil

        func openPicker(showChoiceMenu: Bool) {
            if let sheetCoordinator {
                sheetCoordinator.present(
                    .selectReciter(
                        surahNumber: surah.id,
                        showChoiceMenu: showChoiceMenu,
                        browseForSurah: !showChoiceMenu
                    )
                )
            } else if let onNeedReciterPicker {
                onNeedReciterPicker()
            } else {
                // Fallback strictly to configured default reciter when no sheet host exists
                if !playSurahWithDefaultReciter(surah) {
                    playSurah(surah)
                }
            }
        }

        if askEveryTime {
            openPicker(showChoiceMenu: true)
            return
        }

        switch selectionRaw {
        case "browseAll", "searchFavorites":
            openPicker(showChoiceMenu: false)
        case "useDefault":
            if !playSurahWithDefaultReciter(surah) {
                // A default reciter without this surah is explained above the list of those who have it.
                openPicker(showChoiceMenu: !postNoticeIfDefaultReciterLacks(surah))
            }
        case "randomReciter":
            if !playSurahWithRandomReciter(surah) {
                openPicker(showChoiceMenu: true)
            }
        default:
            openPicker(showChoiceMenu: true)
        }
    }

    @discardableResult
    public func playSurahWithRandomReciter(_ surah: SurahMeta) -> Bool {
        let isArabic = engine.currentLanguage() == .ar
        guard let allReciters = try? engine.listRecitersSortedByName(arabic: isArabic) else {
            return false
        }
        var picks: [(reciterId: String, reciterName: String, rewayahId: String, serverUrl: String, displayName: String)] = []
        for rec in allReciters {
            guard let stream = rec.rewayat.first(where: { $0.surahList.contains(surah.id) || $0.surahTotal >= 114 })
                    ?? rec.rewayat.first(where: { $0.surahList.isEmpty }) else {
                continue
            }
            picks.append((rec.id, localizedReciterDisplayName(rec), stream.id, stream.serverUrl, stream.displayName))
        }
        guard let pick = picks.randomElement() else {
            return false
        }
        playSurah(
            surah,
            reciterId: pick.reciterId,
            reciterName: pick.reciterName,
            rewayahId: pick.rewayahId,
            audioBaseUrl: pick.serverUrl,
            rewayahSubtitle: pick.displayName
        )
        return true
    }

    @discardableResult
    public func playSurahWithDefaultReciter(_ surah: SurahMeta) -> Bool {
        // Strictly require a stream that covers `surah.id` (never fall back to an arbitrary
        // stream that lacks this surah and would 404 — return `false` so callers open the picker).
        guard let reciter = defaultCatalogReciter,
              let stream = preferredStream(for: reciter, surah: surah.id)
        else {
            return false
        }
        playSurah(
            surah,
            reciterId: reciter.id,
            reciterName: localizedReciterDisplayName(reciter),
            rewayahId: stream.id,
            audioBaseUrl: stream.serverUrl,
            rewayahSubtitle: stream.displayName
        )
        return true
    }

    /// Plays an offline downloaded surah MP3 (`Documents/{padded3}_{reciterId}[_{rewayatId}].mp3`).
    @discardableResult
    public func playOfflineSurah(
        _ surah: SurahMeta,
        reciterId: String,
        reciterName: String,
        rewayatId: String? = nil,
        rewayahSubtitle: String? = nil
    ) -> Bool {
        guard let fileURL = downloadedSurahURL(surah: surah.id, reciterId: reciterId, rewayatId: rewayatId) else {
            return false
        }
        let catalogReciter = try? engine.reciter(id: reciterId)
        let catalogRewayahName = rewayatId.flatMap { resolveCatalogRewayahDisplayName(reciterId: reciterId, rewayahId: $0) }
        let resolvedRewayahLabel = rewayahSubtitle ?? catalogRewayahName
        let track = AudioTrack(
            id: "offline-\(reciterId)-\(rewayatId ?? "default")-\(surah.id)",
            source: .main,
            title: localizedSurahTitle(surah),
            subtitle: resolvedRewayahLabel ?? surah.nameArabic,
            artist: reciterName,
            artworkUrl: catalogReciter?.imageUrl,
            url: fileURL.absoluteString,
            durationMs: UInt64(surah.versesCount) * 8_000,
            surah: surah.id,
            ayah: 1,
            localPath: fileURL.path,
            reciterId: reciterId,
            rewayahId: rewayatId
        )
        activeRewayatIdForTimings = rewayatId
        activeReciterRewayahNameForTimings = resolvedRewayahLabel
        loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true)
        if let rewayatId {
            loadLiveTimestamps(
                rewayahId: rewayatId,
                surah: surah.id,
                seekToAyah: nil,
                reciterRewayahName: resolvedRewayahLabel
            )
        }
        return true
    }

    /// Plays a user-uploaded local recitation (`Documents/user-recitations/<localPath>`).
    @discardableResult
    public func playUploadedRecitation(
        _ upload: UserUploadRecord,
        reciterName: String? = nil,
        surahMeta: SurahMeta? = nil,
        startPositionMs: UInt64 = 0
    ) -> Bool {
        guard let fileURL = BayaanAudioURLResolver.resolveUploadedRecitationURL(
            localPath: upload.localPath,
            documentsDirectory: documentsDirectory
        ) else {
            return false
        }
        let track = uploadTrack(upload, fileURL: fileURL, reciterName: reciterName, surahMeta: surahMeta)
        activeRewayatIdForTimings = track.rewayahId
        activeReciterRewayahNameForTimings = upload.rewayah
        loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true, startPositionMs: startPositionMs)
        return true
    }

    func uploadTrack(
        _ upload: UserUploadRecord,
        fileURL: URL,
        reciterName: String?,
        surahMeta: SurahMeta?
    ) -> AudioTrack {
        let language = engine.currentLanguage()
        let surah = surahMeta ?? upload.surahNumber.flatMap { try? engine.surah(number: $0) }
        // As on its row (`UserCollectionStore.displayTitle`).
        let title: String = if upload.uploadType == .surah, let surah {
            M5Formatting.surahDisplayName(surah, language: language)
        } else {
            UserCollectionStore.uploadTitle(upload.title, originalFilename: upload.originalFilename)
        }
        let artist: String = if let reciterName, !reciterName.isEmpty {
            reciterName
        } else {
            BayaanLocalizedText.t(
                engine,
                "home:home.myRecitations",
                language: language,
                en: "My Recitations",
                ar: "تلاواتي"
            )
        }
        let subtitle = upload.rewayah ?? upload.style ?? BayaanLocalizedText.t(
            engine,
            "home:home.upload",
            language: language,
            en: "Upload",
            ar: "ملف مرفوع"
        )
        return AudioTrack(
            id: "upload-\(upload.id)",
            source: .main,
            title: title,
            subtitle: subtitle,
            artist: artist,
            url: fileURL.absoluteString,
            durationMs: upload.durationMs,
            surah: upload.surahNumber,
            ayah: upload.startVerse,
            localPath: fileURL.path,
            reciterId: upload.reciterId,
            // Without a matching stream the name stays, so the player can still show the rewayah.
            rewayahId: uploadStreamId(upload) ?? upload.rewayah
        )
    }

    /// Uploads store their rewayah by name, but follow-along timings are keyed by the reciter's stream id.
    private func uploadStreamId(_ upload: UserUploadRecord) -> String? {
        guard let reciterId = upload.reciterId, let reciter = try? engine.reciter(id: reciterId) else { return nil }
        let style = upload.style ?? ""
        let streams = reciter.rewayat.filter {
            style.isEmpty || $0.rawStyle.caseInsensitiveCompare(style) == .orderedSame
        }
        let match = streams.first { $0.rawName == upload.rewayah }
            ?? streams.first { $0.slug == upload.rewayah }
        return match?.id
    }

    /// Plays a multi-track playlist queue on `Main`.
    public func playPlaylist(
        tracks: [AudioTrack],
        startIndex: UInt32 = 0,
        autoPlay: Bool = true
    ) {
        guard !tracks.isEmpty else { return }
        loadQueue(source: .main, tracks: tracks, startIndex: startIndex, autoPlay: autoPlay)
    }

    /// The reader's own speed, which it also starts with.
    private var savedMushafRate: Float {
        MushafReaderPlaybackRules.savedRate(
            preference: (try? engine.getPreference(key: MushafReaderStore.playbackRatePrefKey)) ?? nil,
            migratedStore: (try? engine.getPreference(key: SavedRepeatCounts.upgradedStoreKey)) ?? nil
        )
    }

    /// The rewayah to play for `reciter` when none is asked for: the one the user last chose for them
    /// (`pickRewayatId`), else Hafs (`withHafsFirst`), else the first in the catalogue.
    /// - Returns: `nil` when none of them has `surah` (and its timings, when `needsTimings`).
    func preferredStream(
        for reciter: CatalogReciter,
        surah: UInt16?,
        needsTimings: Bool = false
    ) -> CatalogRewayatStream? {
        let candidates = reciter.rewayat.filter { stream in
            if needsTimings {
                guard stream.hasTimestamps else { return false }
                if let surah, !stream.timestampsSurahList.isEmpty, !stream.timestampsSurahList.contains(surah) {
                    return false
                }
            }
            guard let surah else { return true }
            return stream.surahList.isEmpty || stream.surahTotal >= 114 || stream.surahList.contains(surah)
        }
        let lastChosenId = (try? engine.getPreference(key: "reciterPreferences:\(reciter.id)")) ?? nil
        return candidates.first { $0.id == lastChosenId }
            ?? candidates.first { $0.slug == "hafs" }
            ?? candidates.first
    }

    /// Resolves the user's preferred reciter & audio stream in priority order:
    /// 1. `explicitReciterId` (if supplied),
    /// 2. Mushaf reciter and recording (`ui.mushafPlayerReciterId`, `ui.mushafPlayerRewayatId`), only with
    ///    `preferMushafReciter`,
    /// 3. App Default Reciter (`app_settings.default_reciter_id`),
    /// 4. Built-in Mishary.
    public func resolvePreferredReciter(
        explicitReciterId: String? = nil,
        forSurah surah: UInt16? = nil,
        preferTimestamps: Bool = false,
        preferMushafReciter: Bool = true
    ) -> (reciterId: String, reciterName: String, rewayahId: String, audioBaseUrl: String) {
        let savedSettings = try? engine.getAppSettings()
        let savedMushafId = (try? engine.getPreference(key: MushafReaderStore.reciterPrefKey))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let savedDefaultId = savedSettings?.defaultReciterId?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let preferredRewayahId = savedSettings?.defaultRewayatId?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let orderedPrefs: [String?] = preferMushafReciter
            ? [savedMushafId, savedDefaultId, Self.defaultReciterId]
            : [savedDefaultId, Self.defaultReciterId]
        let explicitId = explicitReciterId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidates: [String] = ([explicitId] + orderedPrefs)
            .compactMap { val in
                guard let val, !val.isEmpty else { return nil }
                return val
            }

        let coversSurah: (CatalogRewayatStream) -> Bool = { stream in
            guard let surah else { return true }
            return stream.surahList.contains(surah) || stream.surahTotal >= 114 || stream.surahList.isEmpty
        }

        for candidateId in candidates {
            if let rec = try? engine.reciter(id: candidateId) {
                let stream: CatalogRewayatStream? = {
                    // The Mushaf's choice is a recording, not only a reciter; it plays even without timings.
                    if preferMushafReciter, explicitId?.isEmpty != false, candidateId == savedMushafId,
                       let chosen = (try? engine.getPreference(key: MushafReaderStore.rewayatPrefKey)) ?? nil,
                       let exact = rec.rewayat.first(where: { $0.id == chosen && coversSurah($0) }) {
                        return exact
                    }
                    if let preferredRewayahId, !preferredRewayahId.isEmpty,
                       let exact = rec.rewayat.first(where: { $0.id == preferredRewayahId && coversSurah($0) }) {
                        return exact
                    }
                    if preferTimestamps, let timed = preferredStream(for: rec, surah: surah, needsTimings: true) {
                        return timed
                    }
                    // The caller's reciter stays: its id goes with whatever stream is returned here. Any other
                    // one without the surah gives way to the next.
                    return preferredStream(for: rec, surah: surah)
                        ?? (candidateId == explicitId ? rec.rewayat.first : nil)
                }()
                if let stream, !stream.serverUrl.isEmpty {
                    let isArabic = engine.currentLanguage() == .ar
                    let resolvedName: String = {
                        if let localized = try? engine.reciterDisplayName(reciterId: rec.id, arabic: isArabic) {
                            let trimmed = localized.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty { return trimmed }
                        }
                        if isArabic, let ar = rec.nameArabic, !ar.isEmpty { return ar }
                        return rec.name
                    }()
                    return (rec.id, resolvedName, stream.id, stream.serverUrl)
                }
            }
        }

        return (
            BayaanAudioPlayer.defaultReciterId,
            BayaanAudioPlayer.defaultReciterName,
            BayaanAudioPlayer.defaultRewayahId,
            BayaanAudioPlayer.defaultAudioServer
        )
    }

    public func playVerse(
        _ verseKey: VerseKey,
        surahName: String,
        reciterId: String? = nil,
        reciterName: String? = nil,
        rewayahId: String? = nil,
        audioBaseUrl: String? = nil
    ) {
        let resolved = resolvePreferredReciter(
            explicitReciterId: reciterId,
            forSurah: verseKey.surah,
            preferTimestamps: true
        )
        let effectiveReciterId = (reciterId?.isEmpty == false) ? reciterId! : resolved.reciterId
        let effectiveReciterName = (reciterName?.isEmpty == false) ? reciterName! : resolved.reciterName
        let effectiveRewayahId = (rewayahId?.isEmpty == false) ? rewayahId! : resolved.rewayahId
        let effectiveAudioBaseUrl = (audioBaseUrl?.isEmpty == false) ? audioBaseUrl! : resolved.audioBaseUrl

        // A queue on the Mushaf channel would not end a reader session, which then takes this audio's positions.
        if mushafState.active {
            _ = try? mushafStop()
        }
        if repeatStudio.isActive {
            stopVerseRepeatStudio()
        }
        _ = try? startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: effectiveRewayahId,
            reciterName: effectiveReciterName,
            serverUrl: effectiveAudioBaseUrl,
            surah: verseKey.surah,
            startAyah: verseKey.ayah,
            rangeStartSurah: verseKey.surah,
            rangeStartAyah: verseKey.ayah,
            rangeEndSurah: verseKey.surah,
            rangeEndAyah: QuranCatalog.verseCount(forSurah: verseKey.surah),
            rate: savedMushafRate,
            reciterRewayahName: timingRewayahName(reciterId: effectiveReciterId, rewayahId: effectiveRewayahId),
            mushafRewayah: displayedMushafRewayah,
            reciterId: effectiveReciterId
        ), fromReader: false)
    }
}
