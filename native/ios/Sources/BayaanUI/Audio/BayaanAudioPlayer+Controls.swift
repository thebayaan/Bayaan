import BayaanCoreModels
import Foundation

extension BayaanAudioPlayer {
    // MARK: - Speed, Repeat, Seek ±15s (`PENDING_SEEK_MS`), Persisted Love (`UserDb`)

    public func setPlaybackRate(_ rate: Float) {
        let clamped = min(2.0, max(0.5, rate))
        persistedPlaybackRate = clamped
        persistPlaybackSpeedToEngine(clamped)
        if activeChannel == .mushaf && mushafState.active {
            _ = try? mushafSetRate(clamped)
        } else {
            dispatch(.setRate(rate: clamped))
        }
    }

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
            refreshQueueSnapshot(source: playbackState.activeSource ?? .main)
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

    /// Relative seek with `PENDING_SEEK_MS = 3000` rapid-tap accumulation (`seekBy.ts:9-76`)
    /// so consecutive quick ±15s taps add up (+30s, +45s) while an `AVPlayer.seek` is in flight,
    /// resetting automatically on track change.
    public func seekBy(seconds: Double) {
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
        pendingSeekTargetMs = clamped
        pendingSeekAtMs = nowMs
        pendingSeekTrackId = trackId
        dispatch(.seekTo(positionMs: clamped))
    }

    public func skipForward15() {
        seekBy(seconds: BayaanPlaybackConstants.skipIntervalSeconds)
    }

    public func skipBackward15() {
        seekBy(seconds: -BayaanPlaybackConstants.skipIntervalSeconds)
    }

    public func refreshLovedTracksFromEngine() {
        persistedLovedSurahs = (try? engine.listFavoriteSurahs()) ?? []
        if let current = playbackState.currentTrack {
            syncLovedIDForTrack(current)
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
            if !trackUploadId.isEmpty {
                return (fav.userRecitationId ?? "") == trackUploadId
                    && fav.surahNumber == surahNum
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

    public func toggleLoveCurrentTrack() {
        guard let track = playbackState.currentTrack else { return }
        let nowMs = clockMsProvider()
        let uploadId = uploadRecitationId(for: track)
        let surahNum: UInt16 = {
            if let s = track.surah, (1...114).contains(s) {
                return s
            }
            return 0
        }()
        // Adhkar cannot be loved, and a love that cannot be saved must not show (`CarPlaybackBridge.ts` `lovedArgs`).
        if surahNum > 0 || uploadId != nil,
           let isNowLoved = try? engine.toggleLovedRecitation(
               surahNumber: surahNum,
               reciterId: track.reciterId,
               rewayatId: track.rewayahId,
               userRecitationId: uploadId,
               nowMs: nowMs
           )
        {
            persistedLovedSurahs = (try? engine.listFavoriteSurahs()) ?? persistedLovedSurahs
            if isNowLoved {
                lovedTrackIDs.insert(track.id)
            } else {
                lovedTrackIDs.remove(track.id)
            }
        }
    }

    public func toggleLoveTrack(id: String) {
        if let current = playbackState.currentTrack, current.id == id {
            toggleLoveCurrentTrack()
            return
        }
        if let track = queueTracks.first(where: { $0.id == id }) {
            let uploadId = uploadRecitationId(for: track)
            let surahNum: UInt16 = {
                if let s = track.surah, (1...114).contains(s) {
                    return s
                }
                return 0
            }()
            if (surahNum > 0 || uploadId != nil),
               let isNowLoved = try? engine.toggleLovedRecitation(
                   surahNumber: surahNum,
                   reciterId: track.reciterId,
                   rewayatId: track.rewayahId,
                   userRecitationId: uploadId,
                   nowMs: clockMsProvider()
               )
            {
                persistedLovedSurahs = (try? engine.listFavoriteSurahs()) ?? persistedLovedSurahs
                if isNowLoved {
                    lovedTrackIDs.insert(id)
                } else {
                    lovedTrackIDs.remove(id)
                }
                return
            }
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
            if !trackUploadId.isEmpty {
                return (fav.userRecitationId ?? "") == trackUploadId
                    && fav.surahNumber == surahNum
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
