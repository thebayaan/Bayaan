import BayaanCoreModels
import Foundation

#if os(iOS)
import UIKit
#endif

#if os(iOS)
/// Thread-safe iOS background-task guard ensuring async SQLite listening-history & session flushes
/// complete reliably before iOS suspends the process (`D6-10`).
private final class ListeningFlushBackgroundTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var taskId: UIBackgroundTaskIdentifier = .invalid

    @MainActor
    func begin() {
        let id = UIApplication.shared.beginBackgroundTask(withName: "com.bayaan.flushListeningProgress") { [weak self] in
            Task { @MainActor in
                self?.end()
            }
        }
        lock.lock()
        taskId = id
        lock.unlock()
    }

    @MainActor
    func end() {
        lock.lock()
        let id = taskId
        taskId = .invalid
        lock.unlock()
        if id != .invalid {
            UIApplication.shared.endBackgroundTask(id)
        }
    }
}
#endif

extension BayaanAudioPlayer {
    /// Parses persisted `"follow-along-store"` supporting both RN Zustand JSON
    /// (`{"state":{"followAlongEnabled":false}}`) and simple boolean string values.
    public static func parseFollowAlongPreference(_ raw: String?) -> Bool? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        switch trimmed.lowercased() {
        case "1", "true", "yes": return true
        case "0", "false", "no": return false
        default: break
        }
        if let data = trimmed.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            let state = (json["state"] as? [String: Any]) ?? json
            if let flag = state["followAlongEnabled"] as? Bool {
                return flag
            }
            if let num = state["followAlongEnabled"] as? NSNumber {
                return num.boolValue
            }
        }
        return nil
    }

    func hydratePlayerPreferencesFromEngine() {
        isHydratingPreferences = true
        defer { isHydratingPreferences = false }

        if let settings = try? engine.getAppSettings() {
            let speed = settings.playbackSpeed
            if speed.isFinite && speed >= 0.5 && speed <= 2.0 {
                persistedPlaybackRate = speed
            }
        }
        if let rawRepeat = (try? engine.getPreference(key: Self.repeatModePrefKey)) ?? nil {
            if let parsedRepeat = RepeatMode(rawValue: rawRepeat.trimmingCharacters(in: .whitespacesAndNewlines)),
               parsedRepeat != .ayahRange
            {
                persistedRepeatMode = parsedRepeat
            }
        } else if let rnSettings = rnPlayerState()?["settings"] as? [String: Any] {
            switch rnSettings["repeatMode"] as? String {
            case "queue": persistedRepeatMode = .all
            case "track": persistedRepeatMode = .one
            default: break
            }
        }
        if let rawFollowAlong = (try? engine.getPreference(key: Self.followAlongPrefKey)) ?? nil,
           let parsedFollowAlong = Self.parseFollowAlongPreference(rawFollowAlong)
        {
            followAlongEnabled = parsedFollowAlong
        }
    }

    func persistPlaybackSpeedToEngine(_ rate: Float) {
        guard !isReadOnlyPreview, !isHydratingPreferences else { return }
        let clamped = BayaanPlaybackConstants.clampedRate(rate)
        _ = try? engine.updateAppSettings(AppSettingsPatchModel(playbackSpeed: clamped))
        updatePersistedSession(rate: clamped)
    }

    func persistRepeatModeToEngine(_ mode: RepeatMode) {
        guard !isReadOnlyPreview, !isHydratingPreferences, mode != .ayahRange else { return }
        let nowMs = clockMsProvider()
        try? engine.setPreference(key: Self.repeatModePrefKey, value: mode.rawValue, updatedAtMs: nowMs)
        updatePersistedSession(repeatMode: mode)
    }

    /// Main saves no snapshot while another source plays or nothing does, and the next launch must not
    /// bring back a speed or repeat mode that was changed meanwhile.
    private func updatePersistedSession(rate: Float? = nil, repeatMode: RepeatMode? = nil) {
        guard let session = savedMainSession() else { return }
        savePersistedSession(PersistedMainPlayerSession(
            tracks: session.tracks,
            currentIndex: session.currentIndex,
            positionMs: session.positionMs,
            durationMs: session.durationMs,
            playbackRate: rate ?? session.playbackRate,
            repeatModeRaw: repeatMode?.rawValue ?? session.repeatModeRaw,
            updatedAtMs: clockMsProvider()
        ))
    }

    func persistFollowAlongEnabled(_ enabled: Bool) {
        guard !isReadOnlyPreview, !isHydratingPreferences else { return }
        let payload: [String: Any] = [
            "state": ["followAlongEnabled": enabled],
            "version": 1,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8)
        else { return }
        let nowMs = clockMsProvider()
        try? engine.setPreference(key: Self.followAlongPrefKey, value: json, updatedAtMs: nowMs)
    }

    func persistSleepTimerPreference(_ record: PersistedSleepTimer) {
        guard !isReadOnlyPreview, !isHydratingPreferences else { return }
        guard let data = try? JSONEncoder().encode(record),
              let json = String(data: data, encoding: .utf8)
        else { return }
        let nowMs = clockMsProvider()
        try? engine.setPreference(key: Self.sleepTimerPrefKey, value: json, updatedAtMs: nowMs)
    }

    func clearSleepTimerPreference() {
        guard !isReadOnlyPreview else { return }
        _ = try? engine.deletePreference(key: Self.sleepTimerPrefKey)
    }

    func restorePersistedSleepTimerIfNeeded() {
        guard !isReadOnlyPreview else { return }
        guard let raw = (try? engine.getPreference(key: Self.sleepTimerPrefKey)) ?? nil,
              !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let persisted = try? JSONDecoder().decode(PersistedSleepTimer.self, from: data)
        else { return }

        if persisted.mode == "endOfSurah" {
            setSleepTimerEndOfSurah()
            return
        }
        guard persisted.mode == "countdown", let deadlineMs = persisted.deadlineEpochMs else {
            clearSleepTimerPreference()
            return
        }
        let nowMs = clockMsProvider()
        guard deadlineMs > nowMs else {
            clearSleepTimerPreference()
            return
        }

        let remainingMs = UInt64(deadlineMs - nowMs)
        let roundedUpMinutes = max(1, min(240, Int(ceil(Double(remainingMs) / 60_000.0))))
        let fullBucketMs = UInt64(roundedUpMinutes) * 60_000
        sleepTimerDeadline = Date(timeIntervalSince1970: Double(deadlineMs) / 1000.0)
        sleepTimerLastSyncedMs = nowMs

        if let transition = try? engine.audioSetSleepTimerM4(mode: .minutes(UInt32(roundedUpMinutes))) {
            applyOwnedUnifiedTransition(transition)
            if fullBucketMs > remainingMs {
                let trimMs = fullBucketMs - remainingMs
                if let trimmed = try? engine.audioOnSleepTimerTick(elapsedMs: trimMs) {
                    syncPublishedState(from: trimmed)
                }
            }
        } else {
            let remSec = Int((remainingMs + 999) / 1000)
            sleepTimerMode = .countdown(minutes: roundedUpMinutes)
            sleepTimerRemainingSeconds = remSec
            isSleepTimerActive = remSec > 0
            if remSec >= 60 {
                sleepTimerDisplayMinutes = max(1, Int(ceil(Double(remSec) / 60.0)))
                sleepTimerSubMinuteSeconds = nil
            } else {
                sleepTimerDisplayMinutes = nil
                sleepTimerSubMinuteSeconds = remSec
            }
        }
        startSleepTimerPollingTask()
    }

    /// `Storage -> Clear Cache`: resets the Quran player as `playerStore.cleanup` does (queue, saved
    /// session and positions, sleep timer, speed, repeat). Adhkar and Mushaf audio go on.
    public func resetPlayerCacheState() {
        guard !isReadOnlyPreview else { return }

        // The reader's repeat range is its own.
        if repeatStudio.isActive && !readerOwnsPlayback {
            stopVerseRepeatStudio()
        }
        cancelSleepTimer()

        persistedPlaybackRate = 1.0
        persistPlaybackSpeedToEngine(1.0)

        persistedRepeatMode = .off
        _ = try? engine.deletePreference(key: Self.repeatModePrefKey)

        if isMainPlayerActive {
            dispatch(.stop)
        }
        clearQueue(source: .main)

        // Ensure all previously queued async history/session writes finish before clearing keys.
        historyPersistQueue.sync {}

        lastFullSession = nil
        for key in [sessionPersistenceKey, placePersistenceKey] {
            sessionPersistenceDefaults.removeObject(forKey: key)
            _ = try? engine.deletePreference(key: key)
        }
        // Otherwise the next launch would restore the queue and repeat mode of the RN app.
        _ = try? engine.deletePreference(key: "player-store")

        savedPositionsByKey.removeAll()
        finishedPositionsByKey.removeAll()
        hasHydratedSavedPositions = false
        lastHistoryPersistMs = 0
        lastHistoryPersistTrackId = nil
        lastHistoryPersistWallMs = 0
        hasRestoredPersistedSession = false
        // Otherwise the clock belongs to the adhkar or the reader that is loaded.
        if playbackState.activeSource == nil {
            activeTrackDurationMs = 0
            setPlaybackState(engine.audioState(), immediateClock: true)
        }
        syncMiniPlayerMetadata(from: playbackState)
    }

    // MARK: - Listening Position Save & Resume (`recentlyPlayedStore.ts` Parity)

    private static func historyKeys(for track: AudioTrack) -> (primaryId: String, secondaryKey: String?) {
        if track.id.hasPrefix("upload-") {
            return (track.id, nil)
        }
        let recId = track.reciterId ?? ""
        let rewId = track.rewayahId ?? ""
        if let surah = track.surah, !recId.isEmpty {
            let primary = rewId.isEmpty ? "\(recId):\(surah)" : "\(recId)-\(rewId)-\(surah)"
            return (primary, "\(recId):\(surah)")
        }
        return (track.id, nil)
    }

    private static func isHeardToEnd(positionMs: UInt64, durationMs: UInt64) -> Bool {
        positionMs > 0 && positionMs <= durationMs && durationMs - positionMs <= 3_000
    }

    /// Whether `positionMs` is the end of `track` as it was saved.
    func isSavedEnd(_ positionMs: UInt64, of track: AudioTrack) -> Bool {
        guard positionMs > 0 else { return false }
        ensureSavedPositionsHydrated()
        guard let end = finishedPositionsByKey[Self.historyKeys(for: track).primaryId] else { return false }
        return Self.isHeardToEnd(positionMs: positionMs, durationMs: end)
    }

    private func ensureSavedPositionsHydrated() {
        guard !hasHydratedSavedPositions else { return }
        hasHydratedSavedPositions = true
        guard let entries = try? engine.listListeningHistory(limit: 200) else { return }
        for entry in entries where entry.positionMs > 0 {
            // Heard to the end: there is no place to go on from.
            if Self.isHeardToEnd(positionMs: entry.positionMs, durationMs: entry.durationMs) {
                if finishedPositionsByKey[entry.id] == nil {
                    finishedPositionsByKey[entry.id] = entry.positionMs
                }
                continue
            }
            if savedPositionsByKey[entry.id] == nil {
                savedPositionsByKey[entry.id] = entry.positionMs
            }
            // An upload's position belongs to its own file, not to the catalogue recording it is tagged as.
            if !entry.isUserUpload, let surah = entry.surahNumber, !entry.reciterId.isEmpty {
                let secondary = "\(entry.reciterId):\(surah)"
                if savedPositionsByKey[secondary] == nil {
                    savedPositionsByKey[secondary] = entry.positionMs
                }
                if let rew = entry.rewayatId, !rew.isEmpty {
                    let compound = "\(entry.reciterId)-\(rew)-\(surah)"
                    if savedPositionsByKey[compound] == nil {
                        savedPositionsByKey[compound] = entry.positionMs
                    }
                }
            }
        }
    }

    public func savedPositionMs(for track: AudioTrack) -> UInt64 {
        ensureSavedPositionsHydrated()
        let keys = Self.historyKeys(for: track)
        if let exact = savedPositionsByKey[keys.primaryId], exact > 0 {
            return exact
        }
        if let exactTrack = savedPositionsByKey[track.id], exactTrack > 0 {
            return exactTrack
        }
        // A rewayah does not resume at the position of another one.
        if (track.rewayahId ?? "").isEmpty,
           let secondary = keys.secondaryKey, let fallback = savedPositionsByKey[secondary], fallback > 0
        {
            return fallback
        }
        return 0
    }

    public func flushListeningProgress(synchronous: Bool = false) {
        guard !isReadOnlyPreview else { return }
        #if os(iOS)
        let bgBox: ListeningFlushBackgroundTaskBox? = synchronous ? nil : ListeningFlushBackgroundTaskBox()
        bgBox?.begin()
        #endif
        persistCurrentTrackProgress(force: true)
        if playbackState.activeSource == .main, playbackState.currentTrack != nil {
            persistMainSessionSnapshot()
        }
        if synchronous {
            historyPersistQueue.sync {}
        } else {
            #if os(iOS)
            if let bgBox {
                historyPersistQueue.async {
                    Task { @MainActor in
                        bgBox.end()
                    }
                }
            }
            #endif
        }
    }

    /// Restores the last paused Quran `.main` queue, current track, exact position, duration,
    /// playback rate, and repeat mode on cold launch (`develop-ref/services/player/store/playerStore.ts` 1:1).
    /// Silently populates the MiniPlayer & FullPlayer WITHOUT starting playback, activating
    /// `AVAudioSession`, or overwriting another app's Lock Screen until the user taps Play.
    @discardableResult
    public func restorePersistedSessionIfNeeded() -> Bool {
        guard !isReadOnlyPreview else { return false }
        guard !hasRestoredPersistedSession else { return false }
        hasRestoredPersistedSession = true
        guard playbackState.currentTrack == nil, playbackState.activeSource == nil else {
            return false
        }
        // An empty preference means that the player was closed; only a missing one can be the first launch
        // after the RN app.
        let savedPreference: String? = sessionPersistenceDefaults === UserDefaults.standard
            ? ((try? engine.getPreference(key: sessionPersistenceKey)) ?? nil)
            : nil
        let savedSession: PersistedMainPlayerSession?
        if let data = sessionPersistenceDefaults.data(forKey: sessionPersistenceKey)
            ?? savedPreference.map({ Data($0.utf8) })
        {
            savedSession = (try? JSONDecoder().decode(PersistedMainPlayerSession.self, from: data)).map(atSavedPlace)
        } else {
            savedSession = sessionFromRNPlayer()
        }
        guard let session = savedSession else {
            return false
        }

        let validTracks = session.tracks.filter { track in
            track.source == .main
                && !track.url.isEmpty
                && !track.url.contains("supabase.co")
        }
        guard !validTracks.isEmpty else {
            clearPersistedMainSession()
            return false
        }

        let safeIdx = min(Int(session.currentIndex), validTracks.count - 1)
        // The track may only carry an estimate, and Rust clamps seeks to the duration of the track.
        let savedTrack = validTracks[safeIdx]
        let knownDuration = session.durationMs > 0 ? session.durationMs : (savedTrack.durationMs ?? 0)
        let targetTrack = Self.track(savedTrack, durationMs: knownDuration > 0 ? knownDuration : nil)
        var restoredTracks = validTracks
        restoredTracks[safeIdx] = targetTrack
        let nearEnd = knownDuration > 10_000 && session.positionMs + 3_000 >= knownDuration
        let restoredPosMs: UInt64 = nearEnd ? 0 : session.positionMs
        let sessionRate = BayaanPlaybackConstants.clampedRate(session.playbackRate)
        let restoredRate = abs(persistedPlaybackRate - 1.0) > 0.01 ? persistedPlaybackRate : sessionRate
        let restoredRepeat: RepeatMode = {
            if persistedRepeatMode != .off && persistedRepeatMode != .ayahRange {
                return persistedRepeatMode
            }
            if let fromSession = RepeatMode(rawValue: session.repeatModeRaw), fromSession != .ayahRange {
                return fromSession
            }
            return .off
        }()

        suppressLockScreenForSilentRestore = true
        defer { suppressLockScreenForSilentRestore = false }

        loadQueue(
            source: .main,
            tracks: restoredTracks,
            startIndex: UInt32(safeIdx),
            autoPlay: false,
            startPositionMs: restoredPosMs,
            recordListeningPlay: false
        )

        if abs(restoredRate - 1.0) > 0.01 {
            dispatch(.setRate(rate: restoredRate))
        }
        if restoredRepeat != .off {
            dispatch(.setRepeatMode(mode: restoredRepeat))
        }

        silentRestoreAwaitingPlay = true
        livePositionMs = restoredPosMs
        timeClock.update(positionMs: restoredPosMs, durationMs: effectiveDurationMs, immediate: true)

        if let rewId = targetTrack.rewayahId, !rewId.isEmpty, let surah = targetTrack.surah {
            let rwName = targetTrack.reciterId.flatMap {
                timingRewayahName(reciterId: $0, rewayahId: rewId)
            }
            loadLiveTimestamps(rewayahId: rewId, surah: surah, reciterRewayahName: rwName)
        }
        return true
    }

    /// `player-store` as the RN app saved it; the migration copies it into the user database.
    private func rnPlayerState() -> [String: Any]? {
        guard let raw = (try? engine.getPreference(key: "player-store")) ?? nil,
              let root = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any]
        else { return nil }
        return root["state"] as? [String: Any] ?? root
    }

    /// What the RN app would restore (`restoreSession.ts`): its saved queue, else the recitation on the newest
    /// recent card. Every url is chosen afresh, because local paths point into the old app container.
    private func sessionFromRNPlayer() -> PersistedMainPlayerSession? {
        guard let state = rnPlayerState() else { return nil }
        let queue = state["queue"] as? [String: Any]
        let playback = state["playback"] as? [String: Any]
        let uploads = (try? engine.listUserUploads()) ?? []
        let recent = (try? engine.listListeningHistory(limit: 1))?.first

        func milliseconds(_ key: String) -> UInt64 {
            guard let seconds = (playback?[key] as? NSNumber)?.doubleValue,
                  seconds > 0, seconds < 1_000_000
            else { return 0 }
            return UInt64(seconds * 1_000)
        }
        func session(_ tracks: [AudioTrack], at index: Int, positionMs: UInt64, durationMs: UInt64) -> PersistedMainPlayerSession {
            PersistedMainPlayerSession(
                tracks: tracks,
                currentIndex: UInt32(index),
                positionMs: positionMs,
                durationMs: durationMs,
                playbackRate: (playback?["rate"] as? NSNumber)?.floatValue ?? 1.0,
                repeatModeRaw: persistedRepeatMode.rawValue,
                updatedAtMs: clockMsProvider()
            )
        }

        let savedIndex = (queue?["currentIndex"] as? NSNumber)?.intValue ?? 0
        var tracks: [AudioTrack] = []
        var currentIndex: Int?
        for (offset, saved) in (queue?["tracks"] as? [[String: Any]] ?? []).enumerated() {
            guard let track = trackFromRNPlayer(saved, uploads: uploads) else { continue }
            if offset == savedIndex { currentIndex = tracks.count }
            tracks.append(track)
        }
        if let currentIndex {
            let current = tracks[currentIndex]
            let positionMs = milliseconds("position")
            // Some RN builds saved 0:00 for a track whose recent card kept the real place (`savedPlace`).
            if positionMs == 0, let recent, !recent.isUserUpload,
               recent.reciterId == current.reciterId,
               recent.surahNumber == current.surah,
               recent.rewayatId == current.rewayahId,
               recent.positionMs < recent.durationMs
            {
                return session(
                    tracks,
                    at: currentIndex,
                    positionMs: recent.positionMs,
                    durationMs: recent.durationMs
                )
            }
            return session(tracks, at: currentIndex, positionMs: positionMs, durationMs: milliseconds("duration"))
        }

        guard let recent else { return nil }
        if recent.isUserUpload {
            guard let upload = uploads.first(where: { $0.id == recent.userRecitationId }),
                  let track = trackFromRNUpload(upload)
            else { return nil }
            return session([track], at: 0, positionMs: recent.positionMs, durationMs: recent.durationMs)
        }
        guard let surahNumber = recent.surahNumber,
              let reciter = try? engine.reciter(id: recent.reciterId),
              let stream = reciter.rewayat.first(where: { $0.id == recent.rewayatId })
        else { return nil }
        let recorded = stream.surahList.isEmpty ? Array(UInt16(1)...114) : stream.surahList
        let start = recorded.firstIndex(of: surahNumber)
        let ordered = start.map { Array(recorded[$0...] + recorded[..<$0]) } ?? [surahNumber]
        let rest = ordered.compactMap { number in
            (try? engine.surah(number: number)).map { catalogueTrack($0, reciter: reciter, stream: stream) }
        }
        guard !rest.isEmpty else { return nil }
        return session(rest, at: 0, positionMs: recent.positionMs, durationMs: recent.durationMs)
    }

    private func trackFromRNPlayer(_ saved: [String: Any], uploads: [UserUploadRecord]) -> AudioTrack? {
        if saved["isUserUpload"] as? Bool == true {
            let id = saved["userRecitationId"] as? String
            return uploads.first { $0.id == id }.flatMap { trackFromRNUpload($0) }
        }
        guard let reciterId = saved["reciterId"] as? String, !reciterId.isEmpty,
              let surahNumber = (saved["surahId"] as? String).flatMap({ UInt16($0) }),
              let surah = try? engine.surah(number: surahNumber)
        else { return nil }
        let reciter = try? engine.reciter(id: reciterId)
        let rewayatId = (saved["rewayatId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let stream = reciter?.rewayat.first { stream in
            guard let rewayatId else {
                return stream.surahList.isEmpty || stream.surahList.contains(surahNumber)
            }
            return stream.id == rewayatId
        }
        if let reciter, let stream {
            return catalogueTrack(surah, reciter: reciter, stream: stream)
        }
        // The catalogue no longer has this recording: keep what the queue has.
        guard let url = saved["url"] as? String, url.hasPrefix("https://") else { return nil }
        return AudioTrack(
            id: "\(reciterId)-\(rewayatId ?? "default")-\(surahNumber)",
            source: .main,
            title: localizedSurahTitle(surah),
            subtitle: surah.nameArabic,
            artist: saved["reciterName"] as? String ?? "",
            url: url,
            surah: surahNumber,
            ayah: 1,
            reciterId: reciterId,
            rewayahId: rewayatId
        )
    }

    private func trackFromRNUpload(_ upload: UserUploadRecord) -> AudioTrack? {
        guard let fileURL = BayaanAudioURLResolver.resolveUploadedRecitationURL(
            localPath: upload.localPath,
            documentsDirectory: documentsDirectory
        ) else { return nil }
        let reciter = upload.reciterId.flatMap { try? engine.reciter(id: $0) }
        return uploadTrack(
            upload,
            fileURL: fileURL,
            reciterName: reciter.map { localizedReciterDisplayName($0) },
            surahMeta: upload.surahNumber.flatMap { try? engine.surah(number: $0) }
        )
    }

    private func catalogueTrack(
        _ surah: SurahMeta,
        reciter: CatalogReciter,
        stream: CatalogRewayatStream
    ) -> AudioTrack {
        surahTrack(
            surah,
            reciterId: reciter.id,
            reciterName: localizedReciterDisplayName(reciter),
            rewayahId: stream.id,
            audioBaseUrl: stream.serverUrl,
            rewayahLabel: stream.displayName
        )
    }

    func persistMainSessionSnapshot(overridePositionMs: UInt64? = nil) {
        guard !isReadOnlyPreview else { return }
        guard playbackState.activeSource == .main,
              let track = playbackState.currentTrack,
              track.source == .main
        else { return }

        let tracksToSave = queueTracks.isEmpty ? [track] : queueTracks
        let safeIdx: UInt32 = {
            if tracksToSave.indices.contains(Int(playbackState.queueIndex)) {
                return playbackState.queueIndex
            }
            if let found = tracksToSave.firstIndex(where: { $0.id == track.id }) {
                return UInt32(found)
            }
            return 0
        }()

        let rawPos: UInt64 = {
            if let overridePositionMs { return overridePositionMs }
            return activeSourcePositionMs
        }()
        let durMs = effectiveDurationMs > 0 ? effectiveDurationMs : (track.durationMs ?? 0)
        let clampedPos: UInt64 = (durMs > 10_000 && rawPos + 3_000 >= durMs) ? 0 : rawPos

        let session = PersistedMainPlayerSession(
            tracks: tracksToSave,
            currentIndex: safeIdx,
            positionMs: clampedPos,
            durationMs: durMs,
            playbackRate: currentPlaybackRate,
            repeatModeRaw: currentRepeatMode.rawValue,
            updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        if !savePlaceOnly(of: session) { savePersistedSession(session) }
    }

    /// The queue is saved on every change, whichever audio is playing (`playerStore.ts` `partialize`).
    /// While Main does not play, only its queue can have changed: the saved place stays.
    func persistMainQueue(cuedAtMs: UInt64 = 0) {
        guard playbackState.activeSource != .main else {
            persistMainSessionSnapshot()
            return
        }
        guard !isReadOnlyPreview,
              let queue = try? engine.audioQueueSnapshot(source: .main),
              queue.tracks.indices.contains(Int(queue.currentIndex))
        else { return }
        let current = queue.tracks[Int(queue.currentIndex)]
        let saved = savedMainSession()
        let savedCurrent = saved.flatMap { session in
            session.tracks.indices.contains(Int(session.currentIndex)) ? session.tracks[Int(session.currentIndex)] : nil
        }
        let place = savedCurrent?.id == current.id ? saved : nil
        savePersistedSession(PersistedMainPlayerSession(
            tracks: queue.tracks,
            currentIndex: queue.currentIndex,
            positionMs: place?.positionMs ?? cuedAtMs,
            durationMs: place?.durationMs ?? current.durationMs ?? 0,
            playbackRate: saved?.playbackRate ?? persistedPlaybackRate,
            repeatModeRaw: saved?.repeatModeRaw ?? persistedRepeatMode.rawValue,
            updatedAtMs: clockMsProvider()
        ))
    }

    private var placePersistenceKey: String { sessionPersistenceKey + ".place" }

    /// The whole queue. A place saved for an earlier write no longer fits it, even if the app ends before the
    /// place is removed.
    private func savePersistedSession(_ session: PersistedMainPlayerSession) {
        var session = session
        let writeId = UUID().uuidString
        session.writeId = writeId
        guard let data = try? JSONEncoder().encode(session) else { return }
        store(data, forKey: sessionPersistenceKey, updatedAtMs: session.updatedAtMs)
        sessionPersistenceDefaults.removeObject(forKey: placePersistenceKey)
        lastFullSession = (writeId, session.tracks, session.playbackRate, session.repeatModeRaw)
    }

    /// Saves only the place while the queue, speed and repeat mode are those of the last full write.
    private func savePlaceOnly(of session: PersistedMainPlayerSession) -> Bool {
        let index = Int(session.currentIndex)
        guard let last = lastFullSession,
              last.playbackRate == session.playbackRate,
              last.repeatModeRaw == session.repeatModeRaw,
              last.tracks == session.tracks,
              session.tracks.indices.contains(index),
              // Clear Cache removes the session without asking the player.
              sessionPersistenceDefaults.object(forKey: sessionPersistenceKey) != nil,
              let data = try? JSONEncoder().encode(PersistedMainPlace(
                  writeId: last.writeId,
                  trackId: session.tracks[index].id,
                  currentIndex: session.currentIndex,
                  positionMs: session.positionMs,
                  durationMs: session.durationMs,
                  updatedAtMs: session.updatedAtMs
              ))
        else { return false }
        store(data, forKey: placePersistenceKey, updatedAtMs: session.updatedAtMs)
        return true
    }

    private func store(_ data: Data, forKey key: String, updatedAtMs: Int64) {
        sessionPersistenceDefaults.set(data, forKey: key)
        guard sessionPersistenceDefaults === UserDefaults.standard,
              let jsonString = String(data: data, encoding: .utf8)
        else { return }
        let engineRef = engine
        historyPersistQueue.async {
            try? engineRef.setPreference(key: key, value: jsonString, updatedAtMs: updatedAtMs)
        }
    }

    private func savedMainSession() -> PersistedMainPlayerSession? {
        sessionPersistenceDefaults.data(forKey: sessionPersistenceKey)
            .flatMap { try? JSONDecoder().decode(PersistedMainPlayerSession.self, from: $0) }
            .map(atSavedPlace)
    }

    /// `session` at the place saved after it, if that place was saved for this very write.
    private func atSavedPlace(_ session: PersistedMainPlayerSession) -> PersistedMainPlayerSession {
        let data = sessionPersistenceDefaults.data(forKey: placePersistenceKey)
            ?? (sessionPersistenceDefaults === UserDefaults.standard
                ? ((try? engine.getPreference(key: placePersistenceKey)) ?? nil).map { Data($0.utf8) }
                : nil)
        guard let data,
              let place = try? JSONDecoder().decode(PersistedMainPlace.self, from: data),
              place.writeId == session.writeId,
              session.tracks.indices.contains(Int(place.currentIndex)),
              session.tracks[Int(place.currentIndex)].id == place.trackId
        else { return session }
        return PersistedMainPlayerSession(
            tracks: session.tracks,
            currentIndex: place.currentIndex,
            positionMs: place.positionMs,
            durationMs: place.durationMs,
            playbackRate: session.playbackRate,
            repeatModeRaw: session.repeatModeRaw,
            updatedAtMs: place.updatedAtMs,
            writeId: session.writeId
        )
    }

    func removeFromPersistedSession(where isRemoved: (AudioTrack) -> Bool) {
        guard !isReadOnlyPreview,
              let session = savedMainSession(),
              session.tracks.contains(where: isRemoved)
        else { return }
        let kept = session.tracks.filter { !isRemoved($0) }
        guard !kept.isEmpty else {
            clearPersistedMainSession()
            return
        }
        let current = min(Int(session.currentIndex), session.tracks.count - 1)
        let index = min(session.tracks.prefix(current).filter { !isRemoved($0) }.count, kept.count - 1)
        let currentStays = !isRemoved(session.tracks[current])
        savePersistedSession(PersistedMainPlayerSession(
            tracks: kept,
            currentIndex: UInt32(index),
            positionMs: currentStays ? session.positionMs : 0,
            durationMs: currentStays ? session.durationMs : 0,
            playbackRate: session.playbackRate,
            repeatModeRaw: session.repeatModeRaw,
            updatedAtMs: clockMsProvider()
        ))
    }

    func clearPersistedMainSession() {
        guard !isReadOnlyPreview else { return }
        lastFullSession = nil
        sessionPersistenceDefaults.removeObject(forKey: sessionPersistenceKey)
        sessionPersistenceDefaults.removeObject(forKey: placePersistenceKey)
        if sessionPersistenceDefaults === UserDefaults.standard {
            let engineRef = engine
            let key = sessionPersistenceKey
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            historyPersistQueue.async {
                try? engineRef.setPreference(key: key, value: "", updatedAtMs: nowMs)
            }
        }
    }

    /// - Parameter finished: the track played to its end, and is saved as complete.
    func persistCurrentTrackProgress(
        force: Bool,
        finished: Bool = false,
        overridePositionMs: UInt64? = nil
    ) {
        guard !isReadOnlyPreview else { return }
        guard playbackState.activeSource == .main,
              let track = playbackState.currentTrack,
              track.source != .adhkar
        else { return }

        // Nothing more is heard of an ended track, and Rust may have put it back at 0:00.
        if !finished && overridePositionMs == nil && playbackState.status == .ended { return }

        let nowWallMs = Int64(Date().timeIntervalSince1970 * 1000)
        let rawPosMs: UInt64 = {
            if finished { return effectiveDurationMs }
            if let overridePositionMs { return overridePositionMs }
            return activeSourcePositionMs
        }()
        let durMs = effectiveDurationMs

        if !force {
            let movedMs = rawPosMs >= lastHistoryPersistMs
                ? (rawPosMs - lastHistoryPersistMs)
                : (lastHistoryPersistMs - rawPosMs)
            let elapsedWall = nowWallMs - lastHistoryPersistWallMs
            if lastHistoryPersistTrackId == track.id && movedMs < 4_500 && elapsedWall < 5_000 {
                return
            }
        }

        // The final 3 seconds count as the end: the card shows the whole of it (`handleTrackEnd`) and
        // the next play starts over.
        let savedPosMs = durMs > 10_000 && rawPosMs + 3_000 >= durMs ? durMs : rawPosMs

        lastHistoryPersistMs = savedPosMs
        lastHistoryPersistTrackId = track.id
        lastHistoryPersistWallMs = nowWallMs

        updateListenClock(flush: true)
        persistTrackProgressRecord(
            track: track,
            positionMs: savedPosMs,
            durationMs: durMs,
            incrementPlays: false
        )
        persistMainSessionSnapshot(overridePositionMs: finished ? 0 : savedPosMs)
    }

    func persistTrackProgressRecord(
        track: AudioTrack,
        positionMs: UInt64,
        durationMs: UInt64,
        incrementPlays: Bool
    ) {
        guard !isReadOnlyPreview else { return }
        guard track.source != .adhkar else { return }
        ensureSavedPositionsHydrated()

        let keys = Self.historyKeys(for: track)
        let finished = Self.isHeardToEnd(positionMs: positionMs, durationMs: durationMs)
        finishedPositionsByKey[keys.primaryId] = finished ? positionMs : nil
        let resumeMs = finished ? 0 : positionMs
        savedPositionsByKey[keys.primaryId] = resumeMs
        savedPositionsByKey[track.id] = resumeMs
        if let secondary = keys.secondaryKey {
            savedPositionsByKey[secondary] = resumeMs
        }

        let isUpload = track.id.hasPrefix("upload-")
        let uploadId: String? = isUpload ? String(track.id.dropFirst("upload-".count)) : nil
        let reciterId = track.reciterId ?? (isUpload ? "user-upload" : "")
        guard !reciterId.isEmpty || isUpload else { return }

        let record = ListeningHistoryRecord(
            id: keys.primaryId,
            reciterId: reciterId,
            rewayatId: track.rewayahId,
            surahNumber: track.surah,
            positionMs: positionMs,
            durationMs: durationMs,
            isUserUpload: isUpload,
            userRecitationId: uploadId,
            titleOverride: track.title,
            artistOverride: track.artist,
            playCount: 1,
            updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        let eng = engine
        historyPersistQueue.async {
            try? eng.recordListeningHistory(record, incrementPlays: incrementPlays)
        }
    }
}
