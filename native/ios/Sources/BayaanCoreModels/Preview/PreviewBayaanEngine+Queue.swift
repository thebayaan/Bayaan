import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func m4AudioQueueSnapshot(source: AudioSourceKind) throws -> AudioQueueSnapshotModel {
        lock.withLock {
            let list = queues[source] ?? []
            let idx = min(indices[source] ?? 0, max(0, list.count - 1))
            return AudioQueueSnapshotModel(
                tracks: list,
                currentIndex: UInt32(idx),
                shuffled: shuffledSources.contains(source),
                repeatMode: repeatMode
            )
        }
    }

    public func m4AudioQueuePlayNext(source: AudioSourceKind, track: AudioTrack) throws -> UnifiedAudioTransition {
        lock.withLock {
            var list = queues[source] ?? []
            if list.isEmpty {
                list = [track]
                indices[source] = 0
            } else {
                let idx = min(indices[source] ?? 0, list.count - 1)
                list.insert(track, at: idx + 1)
            }
            queues[source] = list
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioQueueAdd(source: AudioSourceKind, tracks: [AudioTrack]) throws -> UnifiedAudioTransition {
        lock.withLock {
            var list = queues[source] ?? []
            list.append(contentsOf: tracks)
            queues[source] = list
            if indices[source] == nil && !list.isEmpty {
                indices[source] = 0
            }
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioQueueRemove(source: AudioSourceKind, index: UInt32) throws -> UnifiedAudioTransition {
        lock.withLock {
            var list = queues[source] ?? []
            let idx = Int(index)
            guard list.indices.contains(idx) else { return unifiedSnapshotLocked(effects: []) }
            let cur = indices[source] ?? 0
            list.remove(at: idx)
            queues[source] = list
            if list.isEmpty {
                indices[source] = 0
                if activeSource == source {
                    activeSource = nil
                    status = .idle
                    return unifiedSnapshotLocked(effects: [
                        .coordinator(effect: .stop(source: source)),
                        .coordinator(effect: .clearLockScreen),
                    ])
                }
                return unifiedSnapshotLocked(effects: [])
            }
            if idx < cur {
                indices[source] = cur - 1
            } else if idx == cur {
                indices[source] = min(cur, list.count - 1)
            }
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioQueueReorder(
        source: AudioSourceKind,
        fromIndex: UInt32,
        toIndex: UInt32
    ) throws -> UnifiedAudioTransition {
        lock.withLock {
            var list = queues[source] ?? []
            let from = Int(fromIndex)
            let to = Int(toIndex)
            guard list.indices.contains(from), list.indices.contains(to) else {
                return unifiedSnapshotLocked(effects: [])
            }
            let cur = indices[source] ?? 0
            let moved = list.remove(at: from)
            list.insert(moved, at: to)
            queues[source] = list
            if cur == from {
                indices[source] = to
            } else if from < cur && cur <= to {
                indices[source] = cur - 1
            } else if to <= cur && cur < from {
                indices[source] = cur + 1
            }
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioQueueJumpTo(
        source: AudioSourceKind,
        index: UInt32,
        autoPlay: Bool
    ) throws -> UnifiedAudioTransition {
        let tracks = lock.withLock { queues[source] ?? [] }
        return try audioUnifiedLoadQueue(source: source, tracks: tracks, startIndex: index, autoPlay: autoPlay)
    }

    public func m4AudioQueueClear(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        lock.withLock {
            queues[source] = []
            indices[source] = 0
            shuffledSources.remove(source)
            unshuffledQueues.removeValue(forKey: source)
            if activeSource == source {
                activeSource = nil
                status = .idle
                return unifiedSnapshotLocked(effects: [
                    .coordinator(effect: .stop(source: source)),
                    .coordinator(effect: .clearLockScreen),
                ])
            }
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioQueueClearUpNext(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        lock.withLock {
            guard var list = queues[source], !list.isEmpty else {
                return unifiedSnapshotLocked(effects: [])
            }
            let cur = min(indices[source] ?? 0, list.count - 1)
            if cur + 1 < list.count {
                list.removeSubrange((cur + 1)...)
                queues[source] = list
            }
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioQueueShuffle(source: AudioSourceKind, seed: UInt64) throws -> UnifiedAudioTransition {
        lock.withLock {
            guard var list = queues[source], list.count > 1 else { return unifiedSnapshotLocked(effects: []) }
            if !shuffledSources.contains(source) {
                unshuffledQueues[source] = list
            }
            let cur = min(indices[source] ?? 0, list.count - 1)
            let current = list.remove(at: cur)
            var state = seed == 0 ? 1 : seed
            for i in stride(from: list.count - 1, through: 1, by: -1) {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                let j = Int(state % UInt64(i + 1))
                list.swapAt(i, j)
            }
            list.insert(current, at: 0)
            queues[source] = list
            indices[source] = 0
            shuffledSources.insert(source)
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioQueueUnshuffle(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        lock.withLock {
            guard let original = unshuffledQueues.removeValue(forKey: source) else {
                return unifiedSnapshotLocked(effects: [])
            }
            let curId = (queues[source] ?? []).indices.contains(indices[source] ?? 0)
                ? queues[source]?[indices[source] ?? 0].id
                : nil
            queues[source] = original
            indices[source] = curId.flatMap { id in original.firstIndex(where: { $0.id == id }) } ?? 0
            shuffledSources.remove(source)
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioQueueShuffleUpNext(source: AudioSourceKind, seed: UInt64) throws -> UnifiedAudioTransition {
        lock.withLock {
            guard var list = queues[source], list.count > 2 else { return unifiedSnapshotLocked(effects: []) }
            let cur = min(indices[source] ?? 0, list.count - 1)
            let start = cur + 1
            guard start + 1 < list.count else { return unifiedSnapshotLocked(effects: []) }
            var state = seed == 0 ? 1 : seed
            for i in stride(from: list.count - 1, through: start + 1, by: -1) {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                let span = i - start + 1
                let j = start + Int(state % UInt64(span))
                list.swapAt(i, j)
            }
            queues[source] = list
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioCycleRepeatMode() throws -> UnifiedAudioTransition {
        let next: RepeatMode = lock.withLock {
            switch repeatMode {
            case .off: return .all
            case .all: return .one
            case .one, .ayahRange: return .off
            }
        }
        return try audioUnifiedDispatch(command: .setRepeatMode(mode: next))
    }

    public func m4AudioSetVerseRepeatRange(
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remainingRepeats: UInt32
    ) throws -> UnifiedAudioTransition {
        _ = (source, start, end, remainingRepeats)
        return try audioUnifiedDispatch(command: .setRepeatMode(mode: .ayahRange))
    }

    public func m4AudioRepeatStudioStart(_ request: RepeatStudioRequestModel) throws -> UnifiedAudioTransition {
        _ = request
        return try audioUnifiedDispatch(command: .setRepeatMode(mode: .ayahRange))
    }

    public func m4AudioRepeatStudioSetTimings(
        surah: UInt16,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: [RawAyahTimingModel]
    ) throws -> RepeatStudioSnapshotModel {
        RepeatStudioSnapshotModel(active: false, surah: surah)
    }

    public func m4AudioRepeatStudioStop() throws -> UnifiedAudioTransition {
        try audioUnifiedDispatch(command: .setRepeatMode(mode: .off))
    }

    public func m4AudioRepeatStudioSnapshot() throws -> RepeatStudioSnapshotModel {
        RepeatStudioSnapshotModel()
    }

    public func m4AudioRepeatStudioTick(
        source: AudioSourceKind,
        positionMs: UInt64,
        nowMs: UInt64?,
        enforceSeekSettle: Bool
    ) throws -> UnifiedAudioTransition {
        _ = (nowMs, enforceSeekSettle)
        return try audioUnifiedSyncPositionMs(source: source, positionMs: positionMs)
    }
}
#endif
