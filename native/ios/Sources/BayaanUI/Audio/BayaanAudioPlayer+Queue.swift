import BayaanCoreModels
import Foundation
import SwiftUI

extension BayaanAudioPlayer {
    // MARK: - Rust-Owned Queue Management (Play Next, Add, Reorder, Remove, Jump, Shuffle, Clear)

    public func refreshQueueSnapshot(source: AudioSourceKind? = nil) {
        let target = source ?? playbackState.activeSource ?? .main
        guard target == .main || target == .mushaf else { return }
        if let snap = try? engine.audioQueueSnapshot(source: target) {
            queueTracks = snap.tracks
            isShuffled = snap.shuffled
        }
    }

    func refreshQueueSnapshotIfNeeded(for channel: AudioChannelKind) {
        switch channel {
        case .main: refreshQueueSnapshot(source: .main)
        case .mushaf where !mushafState.active: refreshQueueSnapshot(source: .mushaf)
        default: break
        }
    }

    public func playNext(_ track: AudioTrack, source: AudioSourceKind = .main) {
        if let transition = try? engine.audioQueuePlayNext(source: source, track: track) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: source)
            if source == .main {
                syncPersistedRateAndRepeatIntoActiveMainIfNeeded()
                syncCuedMainTrack()
                persistMainSessionSnapshot()
            }
        }
    }

    public func addToQueue(_ tracks: [AudioTrack], source: AudioSourceKind = .main) {
        guard !tracks.isEmpty else { return }
        if let transition = try? engine.audioQueueAdd(source: source, tracks: tracks) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: source)
            if source == .main {
                syncPersistedRateAndRepeatIntoActiveMainIfNeeded()
                syncCuedMainTrack()
                persistMainSessionSnapshot()
            }
        }
    }

    public func moveQueueTracks(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard !queueTracks.isEmpty else { return }
        let targetSource = (playbackState.activeSource == .mushaf) ? AudioSourceKind.mushaf : AudioSourceKind.main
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
                    persistMainSessionSnapshot()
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
            persistMainSessionSnapshot()
        }
    }

    public func removeQueueTrack(at index: Int) {
        guard queueTracks.indices.contains(index) else { return }
        let targetSource = (playbackState.activeSource == .mushaf) ? AudioSourceKind.mushaf : AudioSourceKind.main
        if let transition = try? engine.audioQueueRemove(source: targetSource, index: UInt32(index)) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: targetSource)
            if targetSource == .main {
                syncCuedMainTrack()
                if queueTracks.isEmpty || playbackState.currentTrack == nil {
                    clearPersistedMainSession()
                } else {
                    persistMainSessionSnapshot()
                }
            }
            return
        }
        dispatch(.stop)
    }

    public func jumpToQueueIndex(_ index: Int, autoPlay: Bool = true) {
        guard queueTracks.indices.contains(index) else { return }
        let targetSource = (playbackState.activeSource == .mushaf) ? AudioSourceKind.mushaf : AudioSourceKind.main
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
        let targetSource = (playbackState.activeSource == .mushaf) ? AudioSourceKind.mushaf : AudioSourceKind.main
        if let transition = try? engine.audioQueueClearUpNext(source: targetSource) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: targetSource)
            if targetSource == .main {
                persistMainSessionSnapshot()
            }
        }
    }

    public func shuffleQueue(source: AudioSourceKind = .main, seed: UInt64? = nil) {
        let resolvedSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        if let transition = try? engine.audioQueueShuffle(source: source, seed: resolvedSeed) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: source)
            if source == .main {
                persistMainSessionSnapshot()
            }
        }
    }

    public func unshuffleQueue(source: AudioSourceKind = .main) {
        if let transition = try? engine.audioQueueUnshuffle(source: source) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: source)
            if source == .main {
                persistMainSessionSnapshot()
            }
        }
    }

    public func shuffleUpNext(source: AudioSourceKind = .main, seed: UInt64? = nil) {
        let resolvedSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        if let transition = try? engine.audioQueueShuffleUpNext(source: source, seed: resolvedSeed) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshot(source: source)
            if source == .main {
                persistMainSessionSnapshot()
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
