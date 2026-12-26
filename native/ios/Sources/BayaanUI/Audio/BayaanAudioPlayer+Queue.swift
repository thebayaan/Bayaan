import BayaanCoreModels
import Foundation
import SwiftUI

extension BayaanAudioPlayer {
    // MARK: - Rust-Owned Queue Management (Play Next, Add, Reorder, Remove, Jump, Shuffle, Clear)

    /// Whose queue `queueTracks` holds. A verse session of the reader has none, so Main's stays on show.
    var shownQueueSource: AudioSourceKind {
        playbackState.activeSource == .mushaf && !mushafState.active ? .mushaf : .main
    }

    public func refreshQueueSnapshot(source: AudioSourceKind? = nil) {
        let target = source ?? playbackState.activeSource ?? .main
        guard target == .main || target == .mushaf else { return }
        // Its empty queue would hide Main's, which would then be saved without its tracks.
        guard target == .main || !mushafState.active else { return }
        if let snap = try? engine.audioQueueSnapshot(source: target) {
            queueTracks = snap.tracks
            isShuffled = snap.shuffled
        }
    }

    func refreshQueueSnapshotIfNeeded(for channel: AudioChannelKind) {
        switch channel {
        case .main: refreshQueueSnapshot(source: .main)
        case .mushaf: refreshQueueSnapshot(source: .mushaf)
        default: break
        }
    }

    public func playNext(_ track: AudioTrack, source: AudioSourceKind = .main) {
        let (tracks, cuedAtMs) = cueingFirst([track], source: source)
        if let transition = try? engine.audioQueuePlayNext(source: source, track: tracks[0]) {
            finishAdding(transition, source: source, cuedAtMs: cuedAtMs)
        }
    }

    /// The first track of an empty queue becomes the one to play, paused. It waits where it was left, as after a
    /// tap on it: at 0 the next save would forget that place.
    private func cueingFirst(_ tracks: [AudioTrack], source: AudioSourceKind) -> (tracks: [AudioTrack], cuedAtMs: UInt64) {
        guard source == .main, let first = tracks.first,
              let queue = try? engine.audioQueueSnapshot(source: .main), queue.tracks.isEmpty
        else { return (tracks, 0) }
        let start = mainStart(of: first, requestedMs: 0, allowAutoResume: true)
        return ([start.track] + tracks.dropFirst(), start.positionMs)
    }

    /// Moves Main to its waiting place as soon as it is the active source.
    func takeWaitingCue() {
        guard let cue = waitingCue, playbackState.activeSource == .main else { return }
        waitingCue = nil
        pendingInitialStartPositionMs = 0
        guard playbackState.currentTrack?.id == cue.trackId, playbackState.status != .playing else { return }
        // Rust starts every load at 0; a later resume reloads the track at Rust's position.
        if let placed = try? engine.audioUnifiedSyncPositionMs(source: .main, positionMs: cue.positionMs) {
            setPlaybackState(placed.playbackState, immediateClock: false)
        }
        // It takes no position from a source whose recording another one displaced, only a seek.
        if playbackState.positionMs != cue.positionMs {
            dispatch(.seekTo(positionMs: cue.positionMs))
        }
        livePositionMs = cue.positionMs
        timeClock.update(positionMs: cue.positionMs, durationMs: effectiveDurationMs, immediate: true)
    }

    private func finishAdding(_ transition: UnifiedAudioTransition, source: AudioSourceKind, cuedAtMs: UInt64) {
        let isLoadedNow = transition.playbackState.activeSource == source
        if cuedAtMs > 0, isLoadedNow { pendingInitialStartPositionMs = cuedAtMs }
        applyOwnedUnifiedTransition(transition)
        refreshQueueSnapshot(source: source)
        if cuedAtMs > 0, let first = queueTracks.first {
            waitingCue = (first.id, cuedAtMs)
            takeWaitingCue()
        }
        if source == .main {
            syncPersistedRateAndRepeatIntoActiveMainIfNeeded()
            syncCuedMainTrack()
            if cuedAtMs > 0, isLoadedNow {
                persistMainSessionSnapshot(overridePositionMs: cuedAtMs)
            } else {
                persistMainQueue(cuedAtMs: cuedAtMs)
            }
        }
    }

    public func addToQueue(_ tracks: [AudioTrack], source: AudioSourceKind = .main) {
        guard !tracks.isEmpty else { return }
        let (tracks, cuedAtMs) = cueingFirst(tracks, source: source)
        if let transition = try? engine.audioQueueAdd(source: source, tracks: tracks) {
            finishAdding(transition, source: source, cuedAtMs: cuedAtMs)
        }
    }

    public func moveQueueTracks(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard !queueTracks.isEmpty else { return }
        let targetSource = shownQueueSource
        if source.count == 1, let from = source.first {
            let destIndex = destination > from ? (destination - 1) : destination
            let clampedDest = min(max(0, destIndex), queueTracks.count - 1)
            if let transition = try? engine.audioQueueReorder(
                source: targetSource,
                fromIndex: UInt32(from),
                toIndex: UInt32(clampedDest)
            ) {
                applyOwnedUnifiedTransition(transition)
                refreshQueueSnapshot(source: targetSource)
                if targetSource == .main {
                    persistMainQueue()
                }
                return
            }
        }

        // Multi-index fallback preserving current track
        let currentTrackId = playbackState.currentTrack?.id
        var updated = queueTracks
        updated.move(fromOffsets: source, toOffset: destination)
        queueTracks = updated
        let newIndex = currentTrackId.flatMap { id in updated.firstIndex(where: { $0.id == id }) } ?? 0
        loadQueueUnified(
            source: targetSource,
            tracks: updated,
            startIndex: UInt32(newIndex),
            autoPlay: isActivelyPlaying
        )
        refreshQueueSnapshot(source: targetSource)
        if targetSource == .main {
            persistMainQueue()
        }
    }

    public func removeQueueTrack(at index: Int) {
        guard queueTracks.indices.contains(index) else { return }
        let targetSource = shownQueueSource
        if let transition = try? engine.audioQueueRemove(source: targetSource, index: UInt32(index)) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: targetSource)
            if targetSource == .main {
                syncCuedMainTrack()
                // A verse session has no current track, and says nothing about Main's queue.
                if queueTracks.isEmpty || (playbackState.currentTrack == nil && !readerOwnsPlayback) {
                    clearPersistedMainSession()
                } else {
                    persistMainQueue()
                }
            }
            return
        }
        dispatch(.stop)
    }

    public func jumpToQueueIndex(_ index: Int, autoPlay: Bool = true) {
        guard queueTracks.indices.contains(index) else { return }
        let targetSource = shownQueueSource
        // A pick starts at its beginning, so nothing waits any more.
        if targetSource == .main { waitingCue = nil }
        if let transition = try? engine.audioQueueJumpTo(
            source: targetSource,
            index: UInt32(index),
            autoPlay: autoPlay
        ) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: targetSource)
            if targetSource == .main {
                syncCuedMainTrack()
                persistMainSessionSnapshot()
            }
            if let track = transition.playbackState.currentTrack,
               let surah = track.surah,
               let rw = track.rewayahId,
               !rw.isEmpty {
                let key = LoadedTimestampsKey(surah: surah, rewayahId: rw, reciterId: track.reciterId)
                if lastRequestedTimestampsKey != key {
                    let rwName = track.reciterId.flatMap { timingRewayahName(reciterId: $0, rewayahId: rw) }
                    loadLiveTimestamps(rewayahId: rw, surah: surah, seekToAyah: nil, reciterRewayahName: rwName)
                }
            }
        } else {
            loadQueue(source: targetSource, tracks: queueTracks, startIndex: UInt32(index), autoPlay: autoPlay)
        }
    }

    public func clearQueue(source: AudioSourceKind = .main) {
        if source == .main { waitingCue = nil }
        if let transition = try? engine.audioQueueClear(source: source) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: source)
        }
        if source == .main {
            syncCuedMainTrack()
            clearPersistedMainSession()
        }
    }

    public func clearUpNext() {
        let targetSource = shownQueueSource
        if let transition = try? engine.audioQueueClearUpNext(source: targetSource) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: targetSource)
            if targetSource == .main {
                persistMainQueue()
            }
        }
    }

    public func shuffleQueue(source: AudioSourceKind = .main, seed: UInt64? = nil) {
        let resolvedSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        if let transition = try? engine.audioQueueShuffle(source: source, seed: resolvedSeed) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: source)
            if source == .main {
                persistMainQueue()
            }
        }
    }

    public func unshuffleQueue(source: AudioSourceKind = .main) {
        if let transition = try? engine.audioQueueUnshuffle(source: source) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: source)
            if source == .main {
                persistMainQueue()
            }
        }
    }

    public func shuffleUpNext(source: AudioSourceKind = .main, seed: UInt64? = nil) {
        let resolvedSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        if let transition = try? engine.audioQueueShuffleUpNext(source: source, seed: resolvedSeed) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: source)
            if source == .main {
                persistMainQueue()
            }
        }
    }

    public func toggleShuffle(source: AudioSourceKind = .main, seed: UInt64? = nil) {
        if isShuffled {
            unshuffleQueue(source: source)
        } else {
            shuffleQueue(source: source, seed: seed)
        }
    }
}
