import BayaanCoreModels
import Foundation

extension BayaanAudioPlayer {
    // MARK: - Speed, Repeat, Seek ±15s (`PENDING_SEEK_MS`), Persisted Love (`UserDb`)

    public func setPlaybackRate(_ rate: Float) {
        let clamped = BayaanPlaybackConstants.clampedRate(rate)
        // The reader and the main player each have their own speed.
        if readerOwnsPlayback {
            _ = try? mushafSetRate(clamped)
        } else {
            persistedPlaybackRate = clamped
            persistPlaybackSpeedToEngine(clamped)
            dispatch(.setRate(rate: clamped))
        }
    }

    /// The reader's verses have a range of their own; Repeat does nothing for them.
    var offersQueueRepeat: Bool { !readerOwnsPlayback }

    public func cycleRepeatMode() {
        if playbackState.activeSource == nil {
            let next: RepeatMode = switch persistedRepeatMode {
            case .off: .all
            case .all: .one
            case .one, .ayahRange: .off
            }
            persistedRepeatMode = next
            persistRepeatModeToEngine(next)
            let current = playbackState
            setPlaybackState(current, immediateClock: false)
            syncMiniPlayerMetadata(from: current)
            return
        }
        if let transition = try? engine.audioCycleRepeatMode() {
            applyOwnedUnifiedTransition(transition)
            let updatedMode = playbackState.repeatMode
            if updatedMode != .ayahRange, isMainPlayerActive {
                persistedRepeatMode = updatedMode
                persistRepeatModeToEngine(updatedMode)
            }
            if !suppressLockScreenForSilentRestore && playbackState.activeSource == .main {
                persistMainSessionSnapshot()
            }
        } else {
            let next: RepeatMode = switch playbackState.repeatMode {
            case .off: .all
            case .all: .one
            case .one, .ayahRange: .off
            }
            dispatch(.setRepeatMode(mode: next))
        }
    }

    /// Seeks the Quran player's own track. The seek command itself goes to whatever owns playback, so it would
    /// move the reader's audio.
    func seekOwnTrack(toMs positionMs: UInt64) {
        guard !readerOwnsPlayback else { return }
        dispatch(.seekTo(positionMs: positionMs))
    }

    /// Relative seek with `PENDING_SEEK_MS = 3000` rapid-tap accumulation (`seekBy.ts:9-76`)
    /// so consecutive quick ±15s taps add up (+30s, +45s) while an `AVPlayer.seek` is in flight,
    /// resetting automatically on track change.
    public func seekBy(seconds: Double) {
        guard !readerOwnsPlayback else { return }
        let nowMs = clockMsProvider()
        let trackId = playbackState.currentTrack?.id
        let livePosMs = activeSourcePositionMs
        let basePosMs: UInt64
        if let target = pendingSeekTargetMs,
           pendingSeekTrackId == trackId,
           nowMs >= pendingSeekAtMs,
           nowMs - pendingSeekAtMs < BayaanPlaybackConstants.pendingSeekWindowMs {
            basePosMs = target
        } else {
            basePosMs = livePosMs
        }
        let deltaMs = Int64((seconds * 1000.0).rounded())
        let unclamped = Int64(basePosMs) + deltaMs
        let dur = effectiveDurationMs
        let clamped: UInt64
        if unclamped <= 0 {
            clamped = 0
        } else if dur > 0 {
            clamped = min(dur, UInt64(unclamped))
        } else {
            clamped = UInt64(unclamped)
        }
        dispatch(.seekTo(positionMs: clamped))
        // Set after the seek, which forgets the target of any earlier one.
        pendingSeekTargetMs = clamped
        pendingSeekAtMs = nowMs
        pendingSeekTrackId = trackId
    }

    /// The seek has landed, so the player's clock is right again (`seekBy.ts`).
    func settlePendingSeek(atMs ms: UInt64) {
        if let target = pendingSeekTargetMs, ms >= target, ms - target < 1_000 {
            pendingSeekTargetMs = nil
        }
    }

    public func skipForward15() {
        seekBy(seconds: BayaanPlaybackConstants.skipIntervalSeconds)
    }

    public func skipBackward15() {
        seekBy(seconds: -BayaanPlaybackConstants.skipIntervalSeconds)
    }

    public func refreshLovedTracksFromEngine() {
        persistedLovedSurahs = (try? engine.listFavoriteSurahs()) ?? []
        // Any track may have been loved or unloved elsewhere, so nothing remembered from before counts.
        var loved: Set<String> = []
        if let current = playbackState.currentTrack, isPersistedLoved(track: current) {
            loved.insert(current.id)
        }
        if lovedTrackIDs != loved {
            lovedTrackIDs = loved
        }
    }

    public var isCurrentTrackLoved: Bool {
        currentTrackSummary.map(isTrackLoved) ?? false
    }

    private func uploadRecitationId(for track: AudioTrack) -> String? {
        guard track.id.hasPrefix("upload-") else { return nil }
        let suffix = String(track.id.dropFirst("upload-".count))
        return suffix.isEmpty ? nil : suffix
    }

    private func isPersistedLoved(track: AudioTrack) -> Bool {
        let uploadId = uploadRecitationId(for: track)
        let surahNum: UInt16 = {
            if let s = track.surah, (1...114).contains(s) {
                return s
            }
            return 0
        }()
        guard surahNum > 0 || uploadId != nil else { return false }

        if (try? engine.isLovedRecitation(
            surahNumber: surahNum,
            reciterId: track.reciterId,
            rewayatId: track.rewayahId,
            userRecitationId: uploadId
        )) == true {
            return true
        }

        let trackReciter = track.reciterId ?? ""
        let trackRewayah = track.rewayahId ?? ""
        let trackUploadId = uploadId ?? ""
        return persistedLovedSurahs.contains { fav in
            // An upload is loved as itself, whatever surah it was tagged with since.
            if !trackUploadId.isEmpty {
                return (fav.userRecitationId ?? "") == trackUploadId
            }
            return fav.surahNumber == surahNum
                && (fav.reciterId ?? "") == trackReciter
                && (fav.rewayatId ?? "") == trackRewayah
                && (fav.userRecitationId ?? "").isEmpty
        }
    }

    func syncLovedIDForTrack(_ track: AudioTrack) {
        let loved = isPersistedLoved(track: track)
        if loved && !lovedTrackIDs.contains(track.id) {
            lovedTrackIDs.insert(track.id)
        } else if !loved && lovedTrackIDs.contains(track.id) {
            lovedTrackIDs.remove(track.id)
        }
    }

    /// The surah a love is saved under, or `nil` when there is nothing to save or remove: adhkar cannot be
    /// loved, nor can an upload without a surah (`useLoved.ts`), though an entry it already has can go.
    private func lovedSurahNumber(for track: AudioTrack) -> UInt16? {
        let surah = track.surah.flatMap { (1...114).contains($0) ? $0 : nil }
        guard let uploadId = uploadRecitationId(for: track) else { return surah }
        if let saved = persistedLovedSurahs.first(where: { $0.userRecitationId == uploadId }) {
            return saved.surahNumber
        }
        if let surah = surah ?? (try? engine.listUserUploads())?.first(where: { $0.id == uploadId })?.surahNumber {
            return surah
        }
        let isSaved = (try? engine.isLovedRecitation(
            surahNumber: 0,
            reciterId: track.reciterId,
            rewayatId: track.rewayahId,
            userRecitationId: uploadId
        )) == true
        return isSaved ? 0 : nil
    }

    /// A love that cannot be saved must not show (`CarPlaybackBridge.ts` `lovedArgs`).
    func toggleLove(_ track: AudioTrack) {
        guard let surahNum = lovedSurahNumber(for: track),
              let isNowLoved = try? engine.toggleLovedRecitation(
                  surahNumber: surahNum,
                  reciterId: track.reciterId,
                  rewayatId: track.rewayahId,
                  userRecitationId: uploadRecitationId(for: track),
                  nowMs: clockMsProvider()
              )
        else { return }
        BayaanAnalytics.track(.favoriteToggled(surahId: Int(surahNum), reciterId: track.reciterId, added: isNowLoved))
        persistedLovedSurahs = (try? engine.listFavoriteSurahs()) ?? persistedLovedSurahs
        if isNowLoved {
            lovedTrackIDs.insert(track.id)
        } else {
            lovedTrackIDs.remove(track.id)
        }
    }

    public func toggleLoveCurrentTrack() {
        guard let track = playbackState.currentTrack else { return }
        toggleLove(track)
    }

    public func toggleLoveTrack(id: String) {
        if let current = playbackState.currentTrack, current.id == id {
            toggleLoveCurrentTrack()
            return
        }
        if let track = queueTracks.first(where: { $0.id == id }) {
            toggleLove(track)
            return
        }
        if lovedTrackIDs.contains(id) {
            lovedTrackIDs.remove(id)
        } else {
            lovedTrackIDs.insert(id)
        }
    }

    public func isTrackLoved(_ id: String) -> Bool {
        if let current = currentTrackSummary, current.id == id {
            return isTrackLoved(current)
        }
        if let queued = queueTracks.first(where: { $0.id == id }) {
            return isTrackLoved(queued)
        }
        return lovedTrackIDs.contains(id)
    }

    private func matchesPersistedLovedInMemory(track: AudioTrack) -> Bool {
        let uploadId = uploadRecitationId(for: track)
        let surahNum: UInt16 = {
            if let s = track.surah, (1...114).contains(s) {
                return s
            }
            return 0
        }()
        guard surahNum > 0 || uploadId != nil else { return false }

        let trackReciter = track.reciterId ?? ""
        let trackRewayah = track.rewayahId ?? ""
        let trackUploadId = uploadId ?? ""
        return persistedLovedSurahs.contains { fav in
            // An upload is loved as itself, whatever surah it was tagged with since.
            if !trackUploadId.isEmpty {
                return (fav.userRecitationId ?? "") == trackUploadId
            }
            return fav.surahNumber == surahNum
                && (fav.reciterId ?? "") == trackReciter
                && (fav.rewayatId ?? "") == trackRewayah
                && (fav.userRecitationId ?? "").isEmpty
        }
    }

    public func isTrackLoved(_ track: AudioTrack) -> Bool {
        lovedTrackIDs.contains(track.id) || matchesPersistedLovedInMemory(track: track)
    }
}
